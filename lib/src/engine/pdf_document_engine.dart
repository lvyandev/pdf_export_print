import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../ir/print_block.dart';
import '../ir/print_document.dart';
import '../ir/print_page_chrome.dart';
import '../ir/print_page_setup.dart';
import '../theme/font_registry.dart';
import '../theme/print_theme.dart';
import 'block_renderers.dart';
import 'pdf_image_loader.dart';
import 'pdf_isolate_runner.dart';
import 'render_context.dart';

/// 声明式企业矢量 PDF 排版引擎。
///
/// 核心能力：
/// - 100% 本地离线中文字体（全量自定义字体时自动跳过内置资源加载）；
/// - 并发预取全部图片/Logo/手写签名；
/// - `pw.MultiPage` 真每页页眉/页脚/真页码（`{page}/{pages}`）+ 铺底斜向平铺水印；
/// - 批量多单据构建 [buildBatch] 严格隔离单条异常并返回结构化 [BatchPrintResult]（免疫 IO-05）。
class PdfDocumentEngine {
  const PdfDocumentEngine({
    this.emptyStateText = '无可打印内容',
    this.isolateRowThreshold = 120,
  });

  final String emptyStateText;

  /// 当文档总表行数达到该阈值且处于 Native 平台（无外部 `pw.Font` 实例）时，
  /// 自动将 `pw.Document` 排版与 `save()` 切入后台 Isolate 执行，避免大表阻塞 UI 帧率。
  /// 传 `<= 0` 可显式禁用后台 Isolate。
  final int isolateRowThreshold;

  /// 将单份 [PrintDocument] 编译为真矢量 PDF 字节（以 `%PDF-` 开头）。
  Future<Uint8List> build(
    PrintDocument document, {
    PdfImageLoader? imageLoader,
  }) async {
    final bool ownsLoader = imageLoader == null;
    final PdfImageLoader loader = imageLoader ?? PdfImageLoader();
    try {
      await _ensureFontsForTheme(document.theme);
      final Map<String, Uint8List> resolvedImages = await _prefetchDocumentImages(
        document,
        loader,
      );

      if (_shouldUseIsolate(document)) {
        final PrintDocument sendableDoc = document.copyWith(
          metadata: const <String, Object?>{},
        );
        final Uint8List? regularBytes = PdfFontRegistry.cachedRegularBytes;
        final Uint8List? boldBytes = PdfFontRegistry.cachedBoldBytes;
        final String emptyText = emptyStateText;
        try {
          return await runPdfBuildTask<Uint8List>(
            () => _buildDocumentInBackground(
              document: sendableDoc,
              resolvedImages: resolvedImages,
              regularFontBytes: regularBytes,
              boldFontBytes: boldBytes,
              emptyStateText: emptyText,
            ),
          );
        } catch (_) {
          // 若文档携带非可发送对象或后台 Isolate 异常，安全回退至主线程构建
        }
      }

      if (!pdfIsolateSupported) {
        // Web/Wasm 端在重型 PDF 生成前先让出一帧，保证加载指示器顺利绘制
        await Future<void>.delayed(Duration.zero);
      }

      final pw.Document pdf = pw.Document(
        title: document.title,
        creator: 'pdf_export_print 1.3.1',
      );
      _appendDocumentPages(pdf, document, resolvedImages);
      return await pdf.save();
    } finally {
      if (ownsLoader) {
        loader.dispose();
      }
    }
  }

  bool _shouldUseIsolate(PrintDocument document) {
    if (!pdfIsolateSupported || isolateRowThreshold <= 0) {
      return false;
    }
    if (document.theme.hasFullCustomFonts ||
        document.theme.regularFont != null ||
        document.theme.boldFont != null ||
        document.theme.titleFont != null) {
      return false;
    }
    return _countDocumentTableRows(document) >= isolateRowThreshold;
  }

  static int _countDocumentTableRows(PrintDocument document) {
    int total = 0;
    for (final PrintBlock block in document.visibleBlocks) {
      if (block is PrintTableBlock) {
        total += block.rows.length;
      } else if (block is PrintApprovalBlock) {
        total += block.records.length;
      }
    }
    return total;
  }

  static Future<Uint8List> _buildDocumentInBackground({
    required PrintDocument document,
    required Map<String, Uint8List> resolvedImages,
    required Uint8List? regularFontBytes,
    required Uint8List? boldFontBytes,
    required String emptyStateText,
  }) async {
    final pw.Font? regular = regularFontBytes != null && regularFontBytes.isNotEmpty
        ? pw.Font.ttf(ByteData.sublistView(regularFontBytes))
        : null;
    final pw.Font? bold = boldFontBytes != null && boldFontBytes.isNotEmpty
        ? pw.Font.ttf(ByteData.sublistView(boldFontBytes))
        : regular;
    final PdfDocumentEngine workerEngine = PdfDocumentEngine(
      emptyStateText: emptyStateText,
      isolateRowThreshold: 0,
    );
    final pw.Document pdf = pw.Document(
      title: document.title,
      creator: 'pdf_export_print 1.3.0',
    );
    workerEngine._appendDocumentPages(
      pdf,
      document,
      resolvedImages,
      regularOverride: regular,
      boldOverride: bold,
      titleFontOverride: bold ?? regular,
    );
    return pdf.save();
  }

  /// 批量构建多份单据并合并为多页 PDF（严格免疫 IO-05：逐单隔离异常，明确返回 `complete`/`partial`/`failed`）。
  Future<BatchPrintResult> buildBatch(
    List<PrintDocument> documents, {
    PdfImageLoader? imageLoader,
    String batchTitle = '批量打印文档',
  }) async {
    if (documents.isEmpty) {
      return const BatchPrintResult(
        status: BatchPrintStatus.failed,
        totalCount: 0,
        succeededIds: <String>[],
        failures: <BatchPrintItemFailure>[],
        pdfBytes: null,
      );
    }

    final bool ownsLoader = imageLoader == null;
    final PdfImageLoader loader = imageLoader ?? PdfImageLoader();
    final List<String> succeededIds = <String>[];
    final List<BatchPrintItemFailure> failures = <BatchPrintItemFailure>[];
    final List<({PrintDocument doc, Map<String, Uint8List> images})> validDocs =
        <({PrintDocument doc, Map<String, Uint8List> images})>[];

    try {
      // 逐单隔离校验与预试渲染，确保任意单条异常不会污染或静默吞掉整批状态
      for (int i = 0; i < documents.length; i++) {
        final PrintDocument doc = documents[i];
        try {
          if (doc.visibleBlocks.isEmpty) {
            throw StateError('文档 "${doc.title}" (${doc.id}) 不包含任何可见打印区块');
          }
          await _ensureFontsForTheme(doc.theme);
          final Map<String, Uint8List> images = await _prefetchDocumentImages(
            doc,
            loader,
          );

          // 独立试构建验证本单不会触发排版/分页异常
          final pw.Document probe = pw.Document(title: doc.title);
          _appendDocumentPages(probe, doc, images);
          await probe.save();

          validDocs.add((doc: doc, images: images));
          succeededIds.add(doc.id);
        } catch (error, stackTrace) {
          failures.add(
            BatchPrintItemFailure(
              documentId: doc.id,
              title: doc.title,
              index: i,
              error: error,
              stackTrace: stackTrace,
            ),
          );
        }
      }

      if (validDocs.isEmpty) {
        return BatchPrintResult(
          status: BatchPrintStatus.failed,
          totalCount: documents.length,
          succeededIds: const <String>[],
          failures: List<BatchPrintItemFailure>.unmodifiable(failures),
          pdfBytes: null,
        );
      }

      final pw.Document merged = pw.Document(
        title: batchTitle,
        creator: 'pdf_export_print 1.3.1',
      );
      for (final entry in validDocs) {
        _appendDocumentPages(merged, entry.doc, entry.images);
      }
      final Uint8List pdfBytes = await merged.save();

      return BatchPrintResult(
        status: failures.isEmpty
            ? BatchPrintStatus.complete
            : BatchPrintStatus.partial,
        totalCount: documents.length,
        succeededIds: List<String>.unmodifiable(succeededIds),
        failures: List<BatchPrintItemFailure>.unmodifiable(failures),
        pdfBytes: pdfBytes,
      );
    } finally {
      if (ownsLoader) {
        loader.dispose();
      }
    }
  }

  Future<void> _ensureFontsForTheme(PrintThemeData theme) async {
    await PdfFontRegistry.ensureLoaded(
      hasFullCustomFonts: theme.hasFullCustomFonts,
    );
  }

  Future<Map<String, Uint8List>> _prefetchDocumentImages(
    PrintDocument document,
    PdfImageLoader loader,
  ) async {
    final Set<String> urls = <String>{};
    for (final PrintBlock block in document.visibleBlocks) {
      PrintRenderContext.collectImageUrls(block, urls);
    }
    if (urls.isNotEmpty) {
      await loader.prefetch(urls);
    }
    final Map<String, Uint8List> map = <String, Uint8List>{};
    for (final String url in urls) {
      final Uint8List? bytes = loader.getCached(url);
      if (bytes != null && bytes.isNotEmpty) {
        map[url] = bytes;
      }
    }
    // 对抬头透明白底 PNG Logo（如深色侧边栏反白徽标）自动适配深色墨迹，防止在白纸 PDF 上隐身
    for (final PrintBlock block in document.visibleBlocks) {
      if (block is PrintHeaderBlock && block.logo != null) {
        final String? logoUrl = block.logo!.url?.trim();
        if (logoUrl != null && logoUrl.isNotEmpty && map.containsKey(logoUrl)) {
          final Uint8List? adapted = await _adaptWhiteTransparentLogoForPaper(
            map[logoUrl]!,
          );
          if (adapted != null && adapted.isNotEmpty) {
            map[logoUrl] = adapted;
          }
        }
      }
    }
    return map;
  }

  /// 检测透明背景的纯白/极浅色 PNG 徽标并将其非透明像素转为纸面清晰深墨色（#1E293B），
  /// 保留完整抗锯齿 Alpha 通道；普通彩色/深色 Logo 原样返回零改动。
  static Future<Uint8List?> _adaptWhiteTransparentLogoForPaper(
    Uint8List bytes,
  ) async {
    // 仅处理 PNG（魔数 89 50 4E 47）
    if (bytes.length < 8 ||
        bytes[0] != 0x89 ||
        bytes[1] != 0x50 ||
        bytes[2] != 0x4E ||
        bytes[3] != 0x47) {
      return null;
    }
    ui.Codec? codec;
    ui.Image? image;
    ui.Image? recoloredImage;
    try {
      codec = await ui.instantiateImageCodec(bytes);
      final ui.FrameInfo frame = await codec.getNextFrame();
      image = frame.image;
      final int width = image.width;
      final int height = image.height;
      if (width <= 0 || height <= 0 || width * height > 2048 * 2048) {
        return null;
      }
      final ByteData? rgbaData = await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      if (rgbaData == null) {
        return null;
      }
      final Uint8List pixels = rgbaData.buffer.asUint8List(
        rgbaData.offsetInBytes,
        rgbaData.lengthInBytes,
      );
      final int totalPixels = width * height;
      int transparentCount = 0;
      int opaqueCount = 0;
      double lumSum = 0;
      for (int i = 0; i < pixels.length; i += 4) {
        final int a = pixels[i + 3];
        if (a < 20) {
          transparentCount++;
        } else {
          opaqueCount++;
          lumSum += 0.299 * pixels[i] +
              0.587 * pixels[i + 1] +
              0.114 * pixels[i + 2];
        }
      }
      if (opaqueCount == 0) {
        return null;
      }
      final double transparentRatio = transparentCount / totalPixels;
      final double avgLum = lumSum / opaqueCount;
      if (transparentRatio < 0.18 || avgLum < 235.0) {
        return null;
      }
      final Uint8List recolored = Uint8List.fromList(pixels);
      for (int i = 0; i < recolored.length; i += 4) {
        if (recolored[i + 3] > 0) {
          recolored[i] = 0x1E;
          recolored[i + 1] = 0x29;
          recolored[i + 2] = 0x3B;
        }
      }
      final Completer<ui.Image> completer = Completer<ui.Image>();
      ui.decodeImageFromPixels(
        recolored,
        width,
        height,
        ui.PixelFormat.rgba8888,
        completer.complete,
      );
      recoloredImage = await completer.future;
      final ByteData? pngOut = await recoloredImage.toByteData(
        format: ui.ImageByteFormat.png,
      );
      if (pngOut == null) {
        return null;
      }
      return pngOut.buffer.asUint8List(
        pngOut.offsetInBytes,
        pngOut.lengthInBytes,
      );
    } catch (_) {
      return null;
    } finally {
      recoloredImage?.dispose();
      image?.dispose();
      codec?.dispose();
    }
  }

  void _appendDocumentPages(
    pw.Document pdf,
    PrintDocument document,
    Map<String, Uint8List> resolvedImages, {
    pw.Font? regularOverride,
    pw.Font? boldOverride,
    pw.Font? titleFontOverride,
  }) {
    final PrintThemeData theme = document.theme;
    final pw.Font? regular =
        regularOverride ?? theme.regularFont ?? PdfFontRegistry.regularFont;
    final pw.Font? bold =
        boldOverride ?? theme.boldFont ?? PdfFontRegistry.boldFont ?? regular;
    final pw.Font? titleFont =
        titleFontOverride ?? theme.titleFont ?? bold ?? regular;

    // 若顶层含 PrintRichHtmlBlock 且携带 pageSetupOverride，则尊重模板页面参数
    PrintPageSetup effectiveSetup = document.pageSetup;
    for (final PrintBlock block in document.visibleBlocks) {
      if (block is PrintRichHtmlBlock && block.pageSetupOverride != null) {
        effectiveSetup = block.pageSetupOverride!;
        break;
      }
    }

    final PrintRenderContext ctx = PrintRenderContext(
      theme: theme,
      pageSetup: effectiveSetup,
      regularFont: regular,
      boldFont: bold,
      titleFont: titleFont,
      resolvedImages: resolvedImages,
    );

    final Map<String, String> chromeVars = <String, String>{
      'title': document.title,
      ...document.chrome.variables,
    };

    final PdfPageFormat pageFormat = effectiveSetup.toPdfPageFormat();
    final pw.ThemeData? pdfTheme = regular != null
        ? pw.ThemeData.withFont(
            base: regular,
            bold: bold ?? regular,
            italic: regular,
            boldItalic: bold ?? regular,
          )
        : null;

    final PrintWatermarkConfig? watermark = document.chrome.watermark;
    final List<pw.Widget> bodyWidgets = PrintBlockRenderers.renderBlocks(
      document.visibleBlocks,
      ctx,
      allowPageSplit: true,
    );

    final int estimatedPages = _estimateRequiredMaxPages(
      document.visibleBlocks,
      effectiveSetup,
    );

    pdf.addPage(
      pw.MultiPage(
        maxPages: estimatedPages,
        pageTheme: pw.PageTheme(
          pageFormat: pageFormat,
          theme: pdfTheme,
          buildBackground: (watermark != null && watermark.isActive)
              ? (pw.Context pageCtx) => _buildWatermarkLayer(
                  pageFormat: pageFormat,
                  config: watermark,
                  variables: chromeVars,
                  ctx: ctx,
                )
              : null,
        ),
        header: _buildPageHeaderCallback(
          document: document,
          chromeVars: chromeVars,
          ctx: ctx,
        ),
        footer: _shouldRenderFooter(document.chrome)
            ? (pw.Context pageCtx) => _buildEffectiveFooter(
                chrome: document.chrome,
                pageNumber: pageCtx.pageNumber,
                pagesCount: pageCtx.pagesCount,
                variables: chromeVars,
                ctx: ctx,
              )
            : null,
        build: (pw.Context pageCtx) {
          if (bodyWidgets.isEmpty) {
            return <pw.Widget>[
              pw.Center(
                child: pw.Padding(
                  padding: const pw.EdgeInsets.symmetric(vertical: 40),
                  child: pw.Text(
                    emptyStateText,
                    style: ctx.textStyle(color: theme.mutedTextColor),
                  ),
                ),
              ),
            ];
          }
          return bodyWidgets;
        },
      ),
    );
  }

  int _estimateRequiredMaxPages(
    List<PrintBlock> blocks,
    PrintPageSetup setup,
  ) {
    int totalRows = 0;
    for (final PrintBlock block in blocks) {
      if (block is PrintTableBlock) {
        final int bandFactor =
            block.overflowMode == PrintTableOverflowMode.splitBands
                ? math.max(1, (block.columns.length / 8).ceil())
                : 1;
        totalRows += block.rows.length * bandFactor;
      } else if (block is PrintApprovalBlock) {
        totalRows += block.records.length;
      }
    }
    final int estimated = (totalRows / 8).ceil() + 30;
    return math.max(setup.maxPages, estimated).clamp(20, 2000);
  }

  pw.BuildCallback? _buildPageHeaderCallback({
    required PrintDocument document,
    required Map<String, String> chromeVars,
    required PrintRenderContext ctx,
  }) {
    if (document.chrome.header != null && !document.chrome.header!.isEmpty) {
      return (pw.Context pageCtx) => _buildChromeSlot(
        slot: document.chrome.header!,
        pageNumber: pageCtx.pageNumber,
        pagesCount: pageCtx.pagesCount,
        variables: chromeVars,
        ctx: ctx,
        isHeader: true,
      );
    }
    if (document.chrome.showContinuationHeader &&
        document.title.trim().isNotEmpty) {
      final PrintHeaderFooterSlot continuationSlot = PrintHeaderFooterSlot(
        left: document.title.trim(),
        right: (document.subtitle != null && document.subtitle!.trim().isNotEmpty)
            ? document.subtitle!.trim()
            : null,
        showDivider: true,
      );
      return (pw.Context pageCtx) {
        if (pageCtx.pageNumber <= 1 || pageCtx.pagesCount <= 1) {
          return pw.SizedBox();
        }
        return _buildChromeSlot(
          slot: continuationSlot,
          pageNumber: pageCtx.pageNumber,
          pagesCount: pageCtx.pagesCount,
          variables: chromeVars,
          ctx: ctx,
          isHeader: true,
        );
      };
    }
    return null;
  }

  bool _shouldRenderFooter(PrintPageChrome chrome) {
    return chrome.showPageNumbers ||
        (chrome.footer != null && !chrome.footer!.isEmpty);
  }

  pw.Widget _buildEffectiveFooter({
    required PrintPageChrome chrome,
    required int pageNumber,
    required int pagesCount,
    required Map<String, String> variables,
    required PrintRenderContext ctx,
  }) {
    PrintHeaderFooterSlot slot =
        chrome.footer ?? const PrintHeaderFooterSlot(showDivider: true);
    if (chrome.showPageNumbers) {
      final String pageText = PrintHeaderFooterSlot.resolveTemplate(
        chrome.pageNumberTemplate,
        pageNumber: pageNumber,
        pagesCount: pagesCount,
        variables: variables,
      );
      slot = switch (chrome.pageNumberAlignment) {
        PrintTextAlignment.left => slot.copyWith(
          left: (slot.left == null || slot.left!.isEmpty) ? pageText : slot.left,
        ),
        PrintTextAlignment.center => slot.copyWith(
          center:
              (slot.center == null || slot.center!.isEmpty)
                  ? pageText
                  : slot.center,
        ),
        PrintTextAlignment.right => slot.copyWith(
          right:
              (slot.right == null || slot.right!.isEmpty)
                  ? pageText
                  : slot.right,
        ),
      };
    }

    return _buildChromeSlot(
      slot: slot,
      pageNumber: pageNumber,
      pagesCount: pagesCount,
      variables: variables,
      ctx: ctx,
      isHeader: false,
    );
  }

  pw.Widget _buildChromeSlot({
    required PrintHeaderFooterSlot slot,
    required int pageNumber,
    required int pagesCount,
    required Map<String, String> variables,
    required PrintRenderContext ctx,
    required bool isHeader,
  }) {
    String? resolve(String? raw) {
      if (raw == null || raw.trim().isEmpty) return null;
      return PrintHeaderFooterSlot.resolveTemplate(
        raw,
        pageNumber: pageNumber,
        pagesCount: pagesCount,
        variables: variables,
      );
    }

    final String? left = resolve(slot.left);
    final String? center = resolve(slot.center);
    final String? right = resolve(slot.right);
    final PdfColor color =
        PrintThemeData.parseCssColor(slot.colorHex) ?? ctx.theme.mutedTextColor;
    final pw.TextStyle style = ctx.textStyle(
      fontSize: slot.fontSize ?? ctx.theme.footerFontSize - 0.5,
      color: color,
    );

    // 中间槽位为空时释放 1/3 占位，让左右文案单行舒适展示（避免 `打印时间：2026-12-30 09:10` 换行）
    final pw.Widget row = center == null
        ? pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.center,
            children: <pw.Widget>[
              pw.Expanded(
                child: left != null
                    ? pw.Text(left, style: style, textAlign: pw.TextAlign.left)
                    : pw.SizedBox(),
              ),
              if (left != null && right != null) pw.SizedBox(width: 12),
              if (right != null)
                pw.Text(right, style: style, textAlign: pw.TextAlign.right),
            ],
          )
        : pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.center,
            children: <pw.Widget>[
              pw.Expanded(
                child: left != null
                    ? pw.Text(left, style: style, textAlign: pw.TextAlign.left)
                    : pw.SizedBox(),
              ),
              pw.Expanded(
                child: pw.Text(
                  center,
                  style: style,
                  textAlign: pw.TextAlign.center,
                ),
              ),
              pw.Expanded(
                child: right != null
                    ? pw.Text(
                        right,
                        style: style,
                        textAlign: pw.TextAlign.right,
                      )
                    : pw.SizedBox(),
              ),
            ],
          );

    return pw.Container(
      margin: isHeader
          ? const pw.EdgeInsets.only(bottom: 8)
          : const pw.EdgeInsets.only(top: 8),
      padding: isHeader
          ? const pw.EdgeInsets.only(bottom: 4)
          : const pw.EdgeInsets.only(top: 4),
      decoration: slot.showDivider
          ? pw.BoxDecoration(
              border: isHeader
                  ? pw.Border(
                      bottom: pw.BorderSide(
                        color: ctx.theme.dividerColor,
                        width: 0.5,
                      ),
                    )
                  : pw.Border(
                      top: pw.BorderSide(
                        color: ctx.theme.dividerColor,
                        width: 0.5,
                      ),
                    ),
            )
          : null,
      child: row,
    );
  }

  pw.Widget _buildWatermarkLayer({
    required PdfPageFormat pageFormat,
    required PrintWatermarkConfig config,
    required Map<String, String> variables,
    required PrintRenderContext ctx,
  }) {
    final List<String> lines = config.resolveLines(variables);
    if (lines.isEmpty) return pw.SizedBox();

    final PdfColor baseColor =
        PrintThemeData.parseCssColor(config.colorHex) ??
        const PdfColor.fromInt(0xFF64748B);
    final double radians = config.angleDegrees * math.pi / 180.0;

    final pw.Widget stampContent = pw.Column(
      mainAxisSize: pw.MainAxisSize.min,
      children: <pw.Widget>[
        pw.Text(
          lines.first,
          style: ctx.textStyle(
            fontSize: config.fontSize,
            bold: true,
            color: baseColor,
          ),
        ),
        if (lines.length > 1)
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 2),
            child: pw.Text(
              lines[1],
              style: ctx.textStyle(
                fontSize: (config.fontSize * 0.62).clamp(7.0, 24.0),
                color: baseColor,
              ),
            ),
          ),
      ],
    );

    final pw.Widget stamp = pw.Opacity(
      opacity: config.opacity.clamp(0.02, 0.6),
      child: pw.Transform.rotateBox(
        angle: radians,
        child: stampContent,
      ),
    );

    if (!config.tiled) {
      return pw.FullPage(
        ignoreMargins: true,
        child: pw.Center(child: stamp),
      );
    }

    final double stepX = config.horizontalGap.clamp(90.0, 360.0);
    final double stepY = config.verticalGap.clamp(80.0, 320.0);
    final int cols = math.max(2, (pageFormat.width / stepX).ceil());
    final int rows = math.max(3, (pageFormat.height / stepY).ceil());
    final double cellW = pageFormat.width / cols;
    final double cellH = pageFormat.height / rows;

    final List<pw.Widget> positionedStamps = <pw.Widget>[];
    for (int r = 0; r < rows; r++) {
      final double stagger = r.isOdd ? cellW * 0.18 : 0.0;
      for (int c = 0; c < cols; c++) {
        final double left = (c * cellW + stagger + 16.0).clamp(
          12.0,
          math.max(12.0, pageFormat.width - 110.0),
        );
        final double top = (r * cellH + 20.0).clamp(
          12.0,
          math.max(12.0, pageFormat.height - 64.0),
        );
        positionedStamps.add(
          pw.Positioned(
            left: left,
            top: top,
            child: stamp,
          ),
        );
      }
    }

    return pw.FullPage(
      ignoreMargins: true,
      child: pw.Stack(children: positionedStamps),
    );
  }
}
