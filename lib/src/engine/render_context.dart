import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../ir/print_block.dart';
import '../ir/print_cell.dart';
import '../ir/print_page_chrome.dart';
import '../ir/print_page_setup.dart';
import '../theme/print_theme.dart';
import 'pdf_image_loader.dart';

/// 内部矢量渲染上下文（承载已预取的图片字节、已解析字体、字体回退链与批次图片 Provider 缓存）。
class PrintRenderContext {
  /// 区块树最大安全嵌套深度，超过后停止递归以防 StackOverflowError。
  static const int maxNestingDepth = 32;

  const PrintRenderContext({
    required this.theme,
    required this.pageSetup,
    required this.regularFont,
    required this.boldFont,
    required this.titleFont,
    required this.resolvedImages,
    this.fontFallback = const <pw.Font>[],
    this.imageProviderCache,
  });

  final PrintThemeData theme;
  final PrintPageSetup pageSetup;
  final pw.Font? regularFont;
  final pw.Font? boldFont;
  final pw.Font? titleFont;
  final List<pw.Font> fontFallback;
  final Map<String, Uint8List> resolvedImages;

  /// 文档批次作用域内共享的 [pw.ImageProvider] 去重缓存（消除同 Logo 重复编解码与 XObject 膨胀）。
  final Map<String, pw.ImageProvider>? imageProviderCache;

  double get fontMultiplier => pageSetup.effectiveFontMultiplier;

  /// 单页内媒体组件（图片/签名/条码）允许的最大安全高度（预留页眉/续页页眉/页脚与单元格内边距），
  /// 杜绝超高元素在单页或跨页时触发 `TooManyPagesException` / `PdfTooBigPageException`。
  double get maxMediaHeightPt =>
      (pageSetup.toPdfPageFormat().availableHeight - 84.0).clamp(80.0, 1200.0);

  double scaledFont(double base) => (base * fontMultiplier).clamp(5.5, 48.0);

  pw.TextStyle textStyle({
    double? fontSize,
    bool bold = false,
    bool italic = false,
    bool underline = false,
    bool lineThrough = false,
    PdfColor? color,
    PdfColor? backgroundColor,
    double? lineSpacing,
  }) {
    final List<pw.TextDecoration> decorations = <pw.TextDecoration>[
      if (underline) pw.TextDecoration.underline,
      if (lineThrough) pw.TextDecoration.lineThrough,
    ];
    return pw.TextStyle(
      font: bold ? (boldFont ?? regularFont) : regularFont,
      fontBold: boldFont ?? regularFont,
      fontFallback: fontFallback,
      fontSize: scaledFont(fontSize ?? theme.baseFontSize),
      fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
      fontStyle: italic ? pw.FontStyle.italic : pw.FontStyle.normal,
      color: color ?? theme.textColor,
      background: backgroundColor != null
          ? pw.BoxDecoration(color: backgroundColor)
          : null,
      decoration: decorations.isEmpty
          ? null
          : pw.TextDecoration.combine(decorations),
      lineSpacing: lineSpacing,
    );
  }

  pw.TextStyle titleStyle({double? fontSize, PdfColor? color}) {
    return pw.TextStyle(
      font: titleFont ?? boldFont ?? regularFont,
      fontBold: titleFont ?? boldFont ?? regularFont,
      fontFallback: fontFallback,
      fontSize: scaledFont(fontSize ?? theme.titleFontSize),
      fontWeight: pw.FontWeight.bold,
      color: color ?? theme.titleColor,
    );
  }

  pw.TextAlign toPdfTextAlign(PrintTextAlignment alignment) =>
      switch (alignment) {
        PrintTextAlignment.left => pw.TextAlign.left,
        PrintTextAlignment.center => pw.TextAlign.center,
        PrintTextAlignment.right => pw.TextAlign.right,
      };

  pw.Alignment toPdfAlignment(
    PrintTextAlignment horizontal, [
    PrintVerticalAlignment vertical = PrintVerticalAlignment.middle,
  ]) {
    final double x = switch (horizontal) {
      PrintTextAlignment.left => -1.0,
      PrintTextAlignment.center => 0.0,
      PrintTextAlignment.right => 1.0,
    };
    final double y = switch (vertical) {
      PrintVerticalAlignment.top => -1.0,
      PrintVerticalAlignment.middle => 0.0,
      PrintVerticalAlignment.bottom => 1.0,
    };
    return pw.Alignment(x, y);
  }

  Uint8List? resolveImageBytes(PrintImageSource source) {
    if (source.bytes != null && source.bytes!.isNotEmpty) {
      return source.bytes;
    }
    final String? url = source.url?.trim();
    if (url == null || url.isEmpty) return null;
    return resolvedImages[url];
  }

  /// 将强类型 [PrintCellValue] 渲染为矢量 PDF 组件。
  pw.Widget buildCellWidget(
    PrintCellValue cell, {
    double? fontSize,
    PrintTextAlignment defaultAlignment = PrintTextAlignment.left,
    bool forceBold = false,
    PdfColor? defaultColor,
  }) {
    switch (cell) {
      case PrintTextCell():
        final PdfColor? customColor = PrintThemeData.parseCssColor(cell.colorHex);
        return pw.Text(
          cell.text,
          textAlign: toPdfTextAlign(cell.alignment ?? defaultAlignment),
          style: textStyle(
            fontSize: fontSize,
            bold: forceBold || cell.bold,
            color: customColor ?? defaultColor,
          ),
        );

      case PrintNumberCell():
        final PdfColor? customColor = PrintThemeData.parseCssColor(cell.colorHex);
        return pw.Text(
          cell.resolveDisplayText(),
          textAlign: toPdfTextAlign(cell.alignment),
          style: textStyle(
            fontSize: fontSize,
            bold: forceBold || cell.bold,
            color: customColor ?? defaultColor,
          ),
        );

      case PrintRichSpanCell():
        return pw.RichText(
          textAlign: toPdfTextAlign(cell.alignment ?? defaultAlignment),
          text: pw.TextSpan(
            children: cell.spans.map((PrintRichSpan s) {
              return pw.TextSpan(
                text: s.text,
                style: textStyle(
                  fontSize: s.fontSize ?? fontSize,
                  bold: forceBold || s.bold,
                  italic: s.italic,
                  underline: s.underline,
                  lineThrough: s.lineThrough,
                  color: PrintThemeData.parseCssColor(s.colorHex) ?? defaultColor,
                  backgroundColor:
                      PrintThemeData.parseCssColor(s.backgroundColorHex),
                ),
              );
            }).toList(),
          ),
        );

      case PrintImageCell():
        final double maxSafeH = maxMediaHeightPt;
        final List<pw.Widget> imageWidgets = <pw.Widget>[];
        for (final PrintImageSource source in cell.images) {
          final Uint8List? bytes = resolveImageBytes(source);
          if (bytes != null && bytes.isNotEmpty) {
            final double? targetW = source.width ?? cell.maxWidth;
            final double targetH =
                (source.height ?? cell.maxHeight).clamp(1.0, maxSafeH);
            imageWidgets.add(
              pw.ConstrainedBox(
                constraints: pw.BoxConstraints(
                  maxWidth: targetW ?? double.infinity,
                  maxHeight: targetH,
                ),
                child: PdfImageLoader.buildImageWidget(
                  source.url ?? source.name ?? '',
                  bytes,
                  fit: pw.BoxFit.contain,
                  width: targetW,
                  height: targetH,
                  altText: source.altText ?? cell.placeholderText,
                  placeholderStyle: textStyle(
                    fontSize: fontSize,
                    color: theme.mutedTextColor,
                  ),
                  imageProviderCache: imageProviderCache,
                ),
              ),
            );
          } else {
            imageWidgets.add(
              pw.Text(
                source.altText ?? cell.placeholderText,
                style: textStyle(
                  fontSize: fontSize,
                  color: theme.mutedTextColor,
                ),
              ),
            );
          }
        }
        if (imageWidgets.isEmpty) {
          return pw.SizedBox();
        }
        if (imageWidgets.length == 1) {
          return pw.Align(
            alignment: toPdfAlignment(cell.alignment),
            child: imageWidgets.first,
          );
        }
        return pw.Wrap(
          spacing: cell.spacing,
          runSpacing: cell.spacing,
          children: imageWidgets,
        );

      case PrintSignatureCell():
        final PrintImageSource? img = cell.image;
        final Uint8List? bytes = img != null ? resolveImageBytes(img) : null;
        if (bytes != null && bytes.isNotEmpty) {
          final double targetH = cell.maxHeight.clamp(1.0, maxMediaHeightPt);
          return pw.ConstrainedBox(
            constraints: pw.BoxConstraints(
              maxWidth: cell.maxWidth,
              maxHeight: targetH,
            ),
            child: PdfImageLoader.buildImageWidget(
              img!.url ?? img.name ?? '',
              bytes,
              fit: pw.BoxFit.contain,
              width: cell.maxWidth,
              height: targetH,
              altText: img.altText ?? cell.signerName,
              placeholderStyle: textStyle(
                fontSize: fontSize,
                color: defaultColor ?? theme.mutedTextColor,
              ),
              imageProviderCache: imageProviderCache,
            ),
          );
        }
        return pw.Text(
          cell.signerName ?? '',
          textAlign: toPdfTextAlign(defaultAlignment),
          style: textStyle(fontSize: fontSize, color: defaultColor),
        );

      case PrintBarcodeCell():
        return pw.Align(
          alignment: toPdfAlignment(cell.alignment),
          child: buildBarcodeWidget(cell.spec),
        );

      case PrintAttachmentListCell():
        if (cell.items.isEmpty) return pw.SizedBox();
        return pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          mainAxisSize: pw.MainAxisSize.min,
          children: cell.items.map((PrintAttachmentItem item) {
            final String sizePart =
                item.formattedSize.isEmpty ? '' : ' (${item.formattedSize})';
            return pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 2),
              child: pw.Text(
                '• ${item.name}$sizePart',
                style: textStyle(fontSize: fontSize ?? theme.tableFontSize),
              ),
            );
          }).toList(),
        );
    }
  }

  /// 使用 `package:pdf` 原生矢量 [pw.BarcodeWidget] 绘制二维码或 Code128 条码。
  pw.Widget buildBarcodeWidget(PrintBarcodeSpec spec) {
    final double clampedH = spec.height.clamp(1.0, maxMediaHeightPt);
    final double maxSafeW =
        (pageSetup.toPdfPageFormat().availableWidth - 8.0).clamp(40.0, 1200.0);
    final double clampedW = spec.width.clamp(1.0, maxSafeW);
    final String payload = spec.data.trim();
    if (payload.isEmpty) {
      return pw.SizedBox(width: clampedW, height: clampedH);
    }
    final pw.Barcode barcode = switch (spec.type) {
      PrintBarcodeType.qrCode => pw.Barcode.qrCode(),
      PrintBarcodeType.code128 => pw.Barcode.code128(),
    };
    return pw.BarcodeWidget(
      barcode: barcode,
      data: payload,
      width: clampedW,
      height: clampedH,
      drawText: spec.drawText,
      textStyle: textStyle(fontSize: 7.5),
      color: theme.textColor,
    );
  }

  /// 收集一个区块树中所有需要网络/资源预取的 URL（带深度上限守卫防栈溢出）。
  static void collectImageUrls(
    PrintBlock block,
    Set<String> out, {
    int depth = 0,
  }) {
    if (!block.visible || depth >= maxNestingDepth) return;
    void addSource(PrintImageSource? src) {
      if (src == null) return;
      if (src.bytes != null && src.bytes!.isNotEmpty) return;
      final String? url = src.url?.trim();
      if (url != null && url.isNotEmpty) out.add(url);
    }

    void addCell(PrintCellValue cell) {
      switch (cell) {
        case PrintImageCell():
          for (final PrintImageSource s in cell.images) {
            addSource(s);
          }
        case PrintSignatureCell():
          addSource(cell.image);
        default:
          break;
      }
    }

    switch (block) {
      case PrintHeaderBlock():
        addSource(block.logo);
        for (final PrintGridItem item in block.metaItems) {
          if (item.effectiveVisible) addCell(item.value);
        }
      case PrintGridBlock():
        for (final PrintGridItem item in block.items) {
          if (item.effectiveVisible) addCell(item.value);
        }
      case PrintTableBlock():
        for (final PrintTableRow row in block.rows) {
          for (final PrintCellValue cell in row.cells.values) {
            addCell(cell);
          }
        }
      case PrintApprovalBlock():
        for (final PrintApprovalRecord rec in block.records) {
          addSource(rec.signature);
        }
      case PrintGalleryBlock():
        for (final PrintAttachmentItem att in block.attachments) {
          if (att.isImage) addSource(att.toImageSource());
        }
      case PrintFooterBlock():
        for (final PrintFooterItem item in block.items) {
          if (item.visible) addCell(item.value);
        }
      case PrintSpanGridBlock():
        for (final PrintSpanGridRow row in block.rows) {
          for (final PrintSpanGridCell cell in row.cells) {
            addCell(cell.value);
            if (cell.nestedBlocks != null) {
              for (final PrintBlock nested in cell.nestedBlocks!) {
                collectImageUrls(nested, out, depth: depth + 1);
              }
            }
          }
        }
      case PrintRichHtmlBlock():
        for (final PrintBlock child in block.blocks) {
          collectImageUrls(child, out, depth: depth + 1);
        }
      case PrintSectionBlock():
      case PrintParagraphBlock():
      case PrintDividerBlock():
      case PrintPageBreakBlock():
        break;
    }
  }
}
