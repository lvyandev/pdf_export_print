import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../ir/print_block.dart';
import '../ir/print_cell.dart';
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
    this.isolateBatchDocThreshold = 20,
    this.allowFallbackWithoutFont = false,
  });

  final String emptyStateText;

  /// 当文档总表行数达到该阈值且处于 Native 平台（无外部 `pw.Font` 实例）时，
  /// 自动将 `pw.Document` 排版与 `save()` 切入后台 Isolate 执行，避免大表阻塞 UI 帧率。
  /// 传 `<= 0` 可显式禁用后台 Isolate。
  final int isolateRowThreshold;

  /// 批量打印 [buildBatch] 触发后台 Isolate 卸荷的单据份数阈值（传 `<= 0` 可禁用）。
  final int isolateBatchDocThreshold;

  /// 当主字体加载失败（`regular == null`）时是否允许退化为 `package:pdf` 默认 Latin-1 Helvetica 字体。
  /// 默认 `false`（抛出清晰诊断异常，防止静默退化导致中文全部乱码）；无资产纯 ASCII 测试场景可显式设为 `true`。
  final bool allowFallbackWithoutFont;

  /// 仅供测试断言 Logo 适配解码次数是否被批次缓存去重。
  @visibleForTesting
  static int debugLogoAdaptDecodeCount = 0;

  /// 将单份 [PrintDocument] 编译为真矢量 PDF 字节（以 `%PDF-` 开头）。
  Future<Uint8List> build(
    PrintDocument document, {
    PdfImageLoader? imageLoader,
  }) async {
    final bool ownsLoader = imageLoader == null;
    final PdfImageLoader loader = imageLoader ?? PdfImageLoader();
    try {
      await _ensureFontsForTheme(document.theme);
      _assertPrimaryFontReady(document.theme);

      final Map<String, Uint8List?> adaptedLogoCache = <String, Uint8List?>{};
      final ({PrintDocument document, Map<String, Uint8List> images}) prepared =
          await _prepareDocumentAssets(
            document,
            loader,
            adaptedLogoCache: adaptedLogoCache,
          );
      final PrintDocument preparedDoc = prepared.document;
      final Map<String, Uint8List> resolvedImages = prepared.images;

      if (_shouldUseIsolate(preparedDoc)) {
        final PrintDocument sendableDoc = preparedDoc.copyWith(
          metadata: const <String, Object?>{},
        );
        final Uint8List? regularBytes = PdfFontRegistry.cachedRegularBytes;
        final Uint8List? boldBytes = PdfFontRegistry.cachedBoldBytes;
        final List<Uint8List> fallbackBytes =
            PdfFontRegistry.cachedFallbackBytes;
        final String emptyText = emptyStateText;
        final bool allowMissingFont = allowFallbackWithoutFont;
        try {
          return await runPdfBuildTask<Uint8List>(
            () => _buildDocumentInBackground(
              document: sendableDoc,
              resolvedImages: resolvedImages,
              regularFontBytes: regularBytes,
              boldFontBytes: boldBytes,
              fallbackFontBytes: fallbackBytes,
              emptyStateText: emptyText,
              allowFallbackWithoutFont: allowMissingFont,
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

      final Map<String, pw.ImageProvider> imageProviderCache =
          <String, pw.ImageProvider>{};
      final pw.Document pdf = pw.Document(
        title: preparedDoc.title,
        creator: 'pdf_export_print 1.5.1',
      );
      _appendDocumentPages(
        pdf,
        preparedDoc,
        resolvedImages,
        imageProviderCache: imageProviderCache,
      );
      return await pdf.save();
    } finally {
      if (ownsLoader) {
        loader.dispose();
      }
    }
  }

  bool _canSendThemeToIsolate(PrintThemeData theme) {
    if (theme.hasFullCustomFonts ||
        theme.regularFont != null ||
        theme.boldFont != null ||
        theme.titleFont != null ||
        theme.fontFallback.isNotEmpty) {
      return false;
    }
    if (PdfFontRegistry.fontFallback.length !=
        PdfFontRegistry.cachedFallbackBytes.length) {
      return false;
    }
    // 确保注册表已持有可跨 Isolate 发送的原始字体字节
    if (!allowFallbackWithoutFont &&
        PdfFontRegistry.cachedRegularBytes == null &&
        PdfFontRegistry.cachedBoldBytes == null) {
      return false;
    }
    return true;
  }

  bool _shouldUseIsolate(PrintDocument document) {
    if (!pdfIsolateSupported || isolateRowThreshold <= 0) {
      return false;
    }
    if (!_canSendThemeToIsolate(document.theme)) {
      return false;
    }
    return _countDocumentTableRows(document) >= isolateRowThreshold;
  }

  bool _shouldUseIsolateForBatch(
    List<({int index, PrintDocument doc, Map<String, Uint8List> images})>
    candidates,
  ) {
    if (!pdfIsolateSupported) return false;
    final bool byDocCount =
        isolateBatchDocThreshold > 0 &&
        candidates.length >= isolateBatchDocThreshold;
    int totalRows = 0;
    for (final entry in candidates) {
      if (!_canSendThemeToIsolate(entry.doc.theme)) {
        return false;
      }
      totalRows += _countDocumentTableRows(entry.doc);
    }
    final bool byRows =
        isolateRowThreshold > 0 && totalRows >= isolateRowThreshold;
    return byDocCount || byRows;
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
    required List<Uint8List> fallbackFontBytes,
    required String emptyStateText,
    required bool allowFallbackWithoutFont,
  }) async {
    final pw.Font? regular = regularFontBytes != null && regularFontBytes.isNotEmpty
        ? pw.Font.ttf(ByteData.sublistView(regularFontBytes))
        : null;
    final pw.Font? bold = boldFontBytes != null && boldFontBytes.isNotEmpty
        ? pw.Font.ttf(ByteData.sublistView(boldFontBytes))
        : regular;
    final List<pw.Font> fallbacks = <pw.Font>[
      for (final Uint8List bytes in fallbackFontBytes)
        if (bytes.isNotEmpty) pw.Font.ttf(ByteData.sublistView(bytes)),
    ];
    final PdfDocumentEngine workerEngine = PdfDocumentEngine(
      emptyStateText: emptyStateText,
      isolateRowThreshold: 0,
      isolateBatchDocThreshold: 0,
      allowFallbackWithoutFont: allowFallbackWithoutFont,
    );
    final Map<String, pw.ImageProvider> imageProviderCache =
        <String, pw.ImageProvider>{};
    final pw.Document pdf = pw.Document(
      title: document.title,
      creator: 'pdf_export_print 1.5.1',
    );
    workerEngine._appendDocumentPages(
      pdf,
      document,
      resolvedImages,
      regularOverride: regular,
      boldOverride: bold,
      titleFontOverride: bold ?? regular,
      fontFallbackOverride: fallbacks,
      imageProviderCache: imageProviderCache,
    );
    return pdf.save();
  }

  static Future<Uint8List> _buildBatchInBackground({
    required List<({PrintDocument doc, Map<String, Uint8List> images})> items,
    required String batchTitle,
    required Uint8List? regularFontBytes,
    required Uint8List? boldFontBytes,
    required List<Uint8List> fallbackFontBytes,
    required String emptyStateText,
    required bool allowFallbackWithoutFont,
  }) async {
    final pw.Font? regular = regularFontBytes != null && regularFontBytes.isNotEmpty
        ? pw.Font.ttf(ByteData.sublistView(regularFontBytes))
        : null;
    final pw.Font? bold = boldFontBytes != null && boldFontBytes.isNotEmpty
        ? pw.Font.ttf(ByteData.sublistView(boldFontBytes))
        : regular;
    final List<pw.Font> fallbacks = <pw.Font>[
      for (final Uint8List bytes in fallbackFontBytes)
        if (bytes.isNotEmpty) pw.Font.ttf(ByteData.sublistView(bytes)),
    ];
    final PdfDocumentEngine workerEngine = PdfDocumentEngine(
      emptyStateText: emptyStateText,
      isolateRowThreshold: 0,
      isolateBatchDocThreshold: 0,
      allowFallbackWithoutFont: allowFallbackWithoutFont,
    );
    final Map<String, pw.ImageProvider> batchImageProviders =
        <String, pw.ImageProvider>{};
    final pw.Document merged = pw.Document(
      title: batchTitle,
      creator: 'pdf_export_print 1.5.1',
    );
    for (final entry in items) {
      workerEngine._appendDocumentPages(
        merged,
        entry.doc,
        entry.images,
        regularOverride: regular,
        boldOverride: bold,
        titleFontOverride: bold ?? regular,
        fontFallbackOverride: fallbacks,
        imageProviderCache: batchImageProviders,
      );
    }
    return merged.save();
  }

  /// 批量构建多份单据并合并为多页 PDF（严格免疫 IO-05：正常批次乐观单趟直出、异常自动精准降级逐单隔离，明确返回 `complete`/`partial`/`failed`）。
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
    final List<BatchPrintItemFailure> failures = <BatchPrintItemFailure>[];
    final List<
      ({int index, PrintDocument doc, Map<String, Uint8List> images})
    >
    candidates =
        <({int index, PrintDocument doc, Map<String, Uint8List> images})>[];
    // 批次作用域内共享 Logo 纸面适配结果与 pw.ImageProvider（避免 100 份同 Logo 重复编解码和 XObject 膨胀）
    final Map<String, Uint8List?> batchAdaptedLogoCache =
        <String, Uint8List?>{};
    final Map<String, pw.ImageProvider> batchImageProviders =
        <String, pw.ImageProvider>{};

    try {
      // 1. 逐单做结构化校验并预取图片与 Logo 纸面适配
      for (int i = 0; i < documents.length; i++) {
        final PrintDocument doc = documents[i];
        try {
          if (doc.visibleBlocks.isEmpty) {
            throw StateError('文档 "${doc.title}" (${doc.id}) 不包含任何可见打印区块');
          }
          await _ensureFontsForTheme(doc.theme);
          _assertPrimaryFontReady(doc.theme);
          final ({PrintDocument document, Map<String, Uint8List> images})
          prepared = await _prepareDocumentAssets(
            doc,
            loader,
            adaptedLogoCache: batchAdaptedLogoCache,
          );
          candidates.add((
            index: i,
            doc: prepared.document,
            images: prepared.images,
          ));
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

      if (candidates.isEmpty) {
        return BatchPrintResult(
          status: BatchPrintStatus.failed,
          totalCount: documents.length,
          succeededIds: const <String>[],
          failures: List<BatchPrintItemFailure>.unmodifiable(failures),
          pdfBytes: null,
        );
      }

      // 2. 乐观快路径：大批量自动切入后台 Isolate，否则在主线程单趟直出并复用批次 ImageProvider 缓存
      try {
        Uint8List? pdfBytes;
        if (_shouldUseIsolateForBatch(candidates)) {
          final List<({PrintDocument doc, Map<String, Uint8List> images})>
          sendableItems = candidates
              .map(
                (entry) => (
                  doc: entry.doc.copyWith(metadata: const <String, Object?>{}),
                  images: entry.images,
                ),
              )
              .toList(growable: false);
          final Uint8List? regularBytes = PdfFontRegistry.cachedRegularBytes;
          final Uint8List? boldBytes = PdfFontRegistry.cachedBoldBytes;
          final List<Uint8List> fallbackBytes =
              PdfFontRegistry.cachedFallbackBytes;
          final String emptyText = emptyStateText;
          final bool allowMissingFont = allowFallbackWithoutFont;
          try {
            pdfBytes = await runPdfBuildTask<Uint8List>(
              () => _buildBatchInBackground(
                items: sendableItems,
                batchTitle: batchTitle,
                regularFontBytes: regularBytes,
                boldFontBytes: boldBytes,
                fallbackFontBytes: fallbackBytes,
                emptyStateText: emptyText,
                allowFallbackWithoutFont: allowMissingFont,
              ),
            );
          } catch (_) {
            // Isolate 不可发送对象等异常时回退主线程快路径（再由外层捕获触发 IO-05 逐单隔离）
            pdfBytes = null;
          }
        }

        if (pdfBytes == null) {
          if (!pdfIsolateSupported) {
            await Future<void>.delayed(Duration.zero);
          }
          final pw.Document merged = pw.Document(
            title: batchTitle,
            creator: 'pdf_export_print 1.5.1',
          );
          for (final entry in candidates) {
            _appendDocumentPages(
              merged,
              entry.doc,
              entry.images,
              imageProviderCache: batchImageProviders,
            );
          }
          pdfBytes = await merged.save();
        }

        final List<String> succeededIds = candidates
            .map((e) => e.doc.id)
            .toList(growable: false);

        return BatchPrintResult(
          status: failures.isEmpty
              ? BatchPrintStatus.complete
              : BatchPrintStatus.partial,
          totalCount: documents.length,
          succeededIds: List<String>.unmodifiable(succeededIds),
          failures: List<BatchPrintItemFailure>.unmodifiable(failures),
          pdfBytes: pdfBytes,
        );
      } catch (_) {
        // 3. 故障精准隔离降级：逐单 probe.save() 定位并剔除故障单据，确保 IO-05 不变量
        final List<
          ({int index, PrintDocument doc, Map<String, Uint8List> images})
        >
        healthyDocs =
            <({int index, PrintDocument doc, Map<String, Uint8List> images})>[];
        final List<String> succeededIds = <String>[];

        for (final entry in candidates) {
          try {
            final pw.Document probe = pw.Document(title: entry.doc.title);
            _appendDocumentPages(
              probe,
              entry.doc,
              entry.images,
              imageProviderCache: batchImageProviders,
            );
            await probe.save();
            healthyDocs.add(entry);
            succeededIds.add(entry.doc.id);
          } catch (error, stackTrace) {
            failures.add(
              BatchPrintItemFailure(
                documentId: entry.doc.id,
                title: entry.doc.title,
                index: entry.index,
                error: error,
                stackTrace: stackTrace,
              ),
            );
          }
        }

        failures.sort(
          (BatchPrintItemFailure a, BatchPrintItemFailure b) =>
              a.index.compareTo(b.index),
        );

        if (healthyDocs.isEmpty) {
          return BatchPrintResult(
            status: BatchPrintStatus.failed,
            totalCount: documents.length,
            succeededIds: const <String>[],
            failures: List<BatchPrintItemFailure>.unmodifiable(failures),
            pdfBytes: null,
          );
        }

        final pw.Document mergedHealthy = pw.Document(
          title: batchTitle,
          creator: 'pdf_export_print 1.5.1',
        );
        for (final entry in healthyDocs) {
          _appendDocumentPages(
            mergedHealthy,
            entry.doc,
            entry.images,
            imageProviderCache: batchImageProviders,
          );
        }
        final Uint8List pdfBytes = await mergedHealthy.save();

        return BatchPrintResult(
          status: failures.isEmpty
              ? BatchPrintStatus.complete
              : BatchPrintStatus.partial,
          totalCount: documents.length,
          succeededIds: List<String>.unmodifiable(succeededIds),
          failures: List<BatchPrintItemFailure>.unmodifiable(failures),
          pdfBytes: pdfBytes,
        );
      }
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

  void _assertPrimaryFontReady(
    PrintThemeData theme, {
    pw.Font? regularOverride,
  }) {
    if (allowFallbackWithoutFont) return;
    final pw.Font? regular =
        regularOverride ?? theme.regularFont ?? PdfFontRegistry.regularFont;
    if (regular == null) {
      final Object? cause = PdfFontRegistry.lastLoadError;
      throw StateError(
        'PDF 主中文字体加载失败（regularFont == null），已拒绝静默退化为不支持 Unicode 的 Latin-1 Helvetica 字体。'
        '请确认：1) Flutter Binding 已初始化（单元测试需调用 TestWidgetsFlutterBinding.ensureInitialized()）；'
        '2) 随包离线字体资产 assets/fonts/AlibabaPuHuiTi-3-55-Regular.ttf 已完整打包；'
        '3) 或通过 PdfFontRegistry.registerFont / PrintThemeData(regularFont: ...) 提供自定义字体。'
        '${cause != null ? ' 底层诊断: $cause' : ''}',
      );
    }
  }

  Future<Uint8List?> _adaptLogoCached(
    Uint8List rawBytes, {
    Map<String, Uint8List?>? cache,
  }) async {
    if (cache == null) {
      return adaptWhiteTransparentLogoForPaper(rawBytes);
    }
    final String key = PdfImageLoader.computeBytesFingerprint(rawBytes);
    if (cache.containsKey(key)) {
      return cache[key];
    }
    final Uint8List? adapted = await adaptWhiteTransparentLogoForPaper(
      rawBytes,
    );
    cache[key] = adapted;
    return adapted;
  }

  Future<({PrintDocument document, Map<String, Uint8List> images})>
  _prepareDocumentAssets(
    PrintDocument document,
    PdfImageLoader loader, {
    Map<String, Uint8List?>? adaptedLogoCache,
  }) async {
    final Set<String> urls = <String>{};
    for (final PrintBlock block in document.visibleBlocks) {
      PrintRenderContext.collectImageUrls(block, urls);
    }
    final Map<String, Uint8List> map = urls.isEmpty
        ? <String, Uint8List>{}
        : Map<String, Uint8List>.of(await loader.prefetch(urls));

    // 对抬头透明白底 PNG Logo（URL 与内存字节两种来源）自动适配深墨色，全端一致不隐身
    bool blocksUpdated = false;
    final List<PrintBlock> updatedBlocks = List<PrintBlock>.of(document.blocks);
    for (int i = 0; i < updatedBlocks.length; i++) {
      final PrintBlock block = updatedBlocks[i];
      if (!block.visible || block is! PrintHeaderBlock || block.logo == null) {
        continue;
      }
      final PrintImageSource logo = block.logo!;
      if (logo.bytes != null && logo.bytes!.isNotEmpty) {
        final Uint8List? adapted = await _adaptLogoCached(
          logo.bytes!,
          cache: adaptedLogoCache,
        );
        if (adapted != null && adapted.isNotEmpty) {
          updatedBlocks[i] = block.copyWith(
            logo: PrintImageSource(
              url: logo.url,
              bytes: adapted,
              name: logo.name,
              width: logo.width,
              height: logo.height,
              altText: logo.altText,
            ),
          );
          blocksUpdated = true;
        }
        continue;
      }

      final String? logoUrl = logo.url?.trim();
      if (logoUrl != null && logoUrl.isNotEmpty && map.containsKey(logoUrl)) {
        final Uint8List? adapted = await _adaptLogoCached(
          map[logoUrl]!,
          cache: adaptedLogoCache,
        );
        if (adapted != null && adapted.isNotEmpty) {
          map[logoUrl] = adapted;
        }
      }
    }

    return (
      document: blocksUpdated
          ? document.copyWith(blocks: updatedBlocks)
          : document,
      images: map,
    );
  }

  /// 纯 Dart（基于 `package:pdf` 的 [PdfRasterBase]，零 `dart:ui` 依赖，Web CanvasKit/Wasm/Native/Isolate 全端一致）
  /// 检测透明背景的纯白/极浅色 PNG 徽标并将其非透明像素转为纸面清晰深墨色（#1E293B），
  /// 保留完整抗锯齿 Alpha 通道；普通彩色/深色 Logo 原样返回 `null`。
  @visibleForTesting
  static Future<Uint8List?> adaptWhiteTransparentLogoForPaper(
    Uint8List bytes,
  ) async {
    // 1. 检查 PNG 魔数（89 50 4E 47）与 IHDR 尺寸防炸弹检查（防御 64 位乘法溢出及超大尺寸）
    if (bytes.length < 24 ||
        bytes[0] != 0x89 ||
        bytes[1] != 0x50 ||
        bytes[2] != 0x4E ||
        bytes[3] != 0x47 ||
        bytes[12] != 0x49 ||
        bytes[13] != 0x48 ||
        bytes[14] != 0x44 ||
        bytes[15] != 0x52) {
      return null;
    }
    final ByteData ihdr = ByteData.sublistView(bytes, 16, 24);
    final int ihdrWidth = ihdr.getUint32(0, Endian.big);
    final int ihdrHeight = ihdr.getUint32(4, Endian.big);
    if (ihdrWidth <= 0 ||
        ihdrHeight <= 0 ||
        ihdrWidth > 4096 ||
        ihdrHeight > 4096 ||
        ihdrWidth > (2048 * 2048) ~/ ihdrHeight) {
      return null;
    }

    try {
      debugLogoAdaptDecodeCount++;
      // 2. 纯 Dart 解码 RGBA 像素（4 字节/像素）
      final PdfRasterBase raster = PdfRasterBase.fromPng(bytes);
      final int width = raster.width;
      final int height = raster.height;
      if (width <= 0 ||
          height <= 0 ||
          width > 4096 ||
          height > 4096 ||
          width > (2048 * 2048) ~/ height) {
        return null;
      }
      final int totalPixels = width * height;
      if (raster.pixels.length < totalPixels * 4) {
        return null;
      }

      final Uint8List pixels = raster.pixels;
      int transparentCount = 0;
      int opaqueCount = 0;
      double lumSum = 0;
      final int byteLen = totalPixels * 4;
      for (int i = 0; i < byteLen; i += 4) {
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

      // 3. 保留原始 Alpha 通道，将非透明像素 RGB 重染为深墨色 #1E293B
      final Uint8List recolored = Uint8List.fromList(
        Uint8List.sublistView(pixels, 0, byteLen),
      );
      for (int i = 0; i < byteLen; i += 4) {
        if (recolored[i + 3] > 0) {
          recolored[i] = 0x1E;
          recolored[i + 1] = 0x29;
          recolored[i + 2] = 0x3B;
        }
      }

      return await PdfRasterBase(width, height, true, recolored).toPng();
    } catch (_) {
      return null;
    }
  }

  void _appendDocumentPages(
    pw.Document pdf,
    PrintDocument document,
    Map<String, Uint8List> resolvedImages, {
    pw.Font? regularOverride,
    pw.Font? boldOverride,
    pw.Font? titleFontOverride,
    List<pw.Font>? fontFallbackOverride,
    Map<String, pw.ImageProvider>? imageProviderCache,
  }) {
    final PrintThemeData theme = document.theme;
    _assertPrimaryFontReady(theme, regularOverride: regularOverride);

    final pw.Font? regular =
        regularOverride ?? theme.regularFont ?? PdfFontRegistry.regularFont;
    final pw.Font? bold =
        boldOverride ?? theme.boldFont ?? PdfFontRegistry.boldFont ?? regular;
    final pw.Font? titleFont =
        titleFontOverride ?? theme.titleFont ?? bold ?? regular;
    final List<pw.Font> effectiveFallback = <pw.Font>[
      if (fontFallbackOverride != null) ...fontFallbackOverride else ...<pw.Font>[
        ...theme.fontFallback,
        ...PdfFontRegistry.fontFallback,
      ],
    ];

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
      fontFallback: effectiveFallback,
      resolvedImages: resolvedImages,
      imageProviderCache: imageProviderCache,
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
            fontFallback: effectiveFallback,
          )
        : null;

    final PrintWatermarkConfig? watermark = document.chrome.watermark;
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
          // 在 MultiPage.build(pageCtx) 内渲染以复用已加载字体的真实排版上下文做测高与超高单行切分。
          final List<pw.Widget> bodyWidgets = PrintBlockRenderers.renderBlocks(
            document.visibleBlocks,
            ctx,
            allowPageSplit: true,
            measureContext: pageCtx,
          );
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
    int totalChars = 0;
    void scan(List<PrintBlock> list, int depth) {
      if (depth >= PrintBlockRenderers.maxNestingDepth) return;
      for (final PrintBlock block in list) {
        if (!block.visible) continue;
        if (block is PrintTableBlock) {
          final int bandFactor =
              block.overflowMode == PrintTableOverflowMode.splitBands
                  ? math.max(1, (block.columns.length / 8).ceil())
                  : 1;
          totalRows += block.rows.length * bandFactor;
          for (final PrintTableRow row in block.rows) {
            for (final PrintCellValue cell in row.cells.values) {
              totalChars += cell.plainText.length;
            }
          }
        } else if (block is PrintApprovalBlock) {
          totalRows += block.records.length;
          for (final PrintApprovalRecord rec in block.records) {
            totalChars +=
                rec.nodeName.length +
                rec.approver.length +
                (rec.opinion?.length ?? 0);
          }
        } else if (block is PrintGridBlock) {
          totalRows += block.items.length;
          for (final PrintGridItem item in block.items) {
            totalChars += item.label.length + item.value.plainText.length;
          }
        } else if (block is PrintFooterBlock) {
          for (final PrintFooterItem item in block.items) {
            totalChars += item.label.length + item.value.plainText.length;
          }
          totalChars += block.declarationText?.length ?? 0;
        } else if (block is PrintParagraphBlock) {
          for (final PrintRichSpan span in block.spans) {
            totalChars += span.text.length;
          }
        } else if (block is PrintSpanGridBlock) {
          totalRows += block.rows.length;
          for (final PrintSpanGridRow row in block.rows) {
            for (final PrintSpanGridCell cell in row.cells) {
              totalChars += cell.value.plainText.length;
              if (cell.nestedBlocks != null && cell.nestedBlocks!.isNotEmpty) {
                scan(cell.nestedBlocks!, depth + 1);
              }
            }
          }
        } else if (block is PrintRichHtmlBlock) {
          scan(block.blocks, depth + 1);
        }
      }
    }

    scan(blocks, 0);
    final int rowPages = (totalRows / 8).ceil();
    final int charPages = (totalChars / 450).ceil();
    final int estimated = math.max(rowPages, charPages) + 30;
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
