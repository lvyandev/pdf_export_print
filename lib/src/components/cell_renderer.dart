import 'dart:developer' as dev;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:pdf_export_print/src/configs/common_table_config.dart';
import 'package:pdf_export_print/src/core/core.dart';
import 'package:pdf_export_print/src/data/data.dart';
import 'package:pdf_export_print/src/themes/themes.dart';

/// 单元格渲染上下文
class CellRenderContext {
  final double availableWidth;
  final double maxHeight;
  final PDFContext pdfContext;
  final CommonTableConfig config;

  CellRenderContext({
    required this.availableWidth,
    required this.maxHeight,
    required this.pdfContext,
    required this.config,
  });
}

/// 单元格渲染器接口
abstract class CellRenderer {
  Future<pw.Widget> render(CellContent content, CellRenderContext context);
}

/// 文本单元格渲染器
class TextCellRenderer implements CellRenderer {
  @override
  Future<pw.Widget> render(
    CellContent content,
    CellRenderContext context,
  ) async {
    final textContent = content as TextContent;

    return pw.Container(
      padding: context.config.cellPadding,
      alignment: context.config.dataAlignment,
      child: pw.Text(
        textContent.text,
        textAlign: pw.TextAlign.center,
        style: pw.TextStyle(
          fontSize:
              context.config.dataFontSize ??
              context.pdfContext.theme.defaultFontSize,
          color:
              context.config.dataColor ?? context.pdfContext.theme.primaryColor,
          font:
              context.pdfContext.theme.defaultFont ??
              DefaultTheme.getFontByWeight(400),
        ),
      ),
    );
  }
}

/// 图片单元格渲染器
class ImageCellRenderer implements CellRenderer {
  @override
  Future<pw.Widget> render(
    CellContent content,
    CellRenderContext context,
  ) async {
    final imageContent = content as ImageContent;
    final bool ownsLoader = context.pdfContext.imageLoader == null;
    final PDFImageLoader loader =
        context.pdfContext.imageLoader ?? PDFImageLoader();

    try {
      // 复用构建期共享缓存与有界并发加载器获取图片字节
      final Uint8List? imageData = await loader.load(imageContent.imageUrl);
      if (imageData == null) {
        return _buildPlaceholder(imageContent, context);
      }

      final double horizontalPadding =
          context.config.cellPadding.left + context.config.cellPadding.right;
      final double verticalPadding =
          context.config.cellPadding.top + context.config.cellPadding.bottom;
      final double effectiveMaxWidth = math.max(
        1.0,
        context.availableWidth - horizontalPadding,
      );
      final double effectiveMaxHeight = imageContent.maxHeight != null
          ? math.max(1.0, imageContent.maxHeight!)
          : math.max(1.0, context.maxHeight - verticalPadding);

      final pw.Widget renderedImage = PDFImageLoader.buildImageWidget(
        imageContent.imageUrl,
        imageData,
        fit: pw.BoxFit.contain,
      );

      // 不在容器外层强设固定 width，避免在较窄多列表格中撑破列宽，
      // 通过 ConstrainedBox 同时约束最大宽高，使图片在单元格内等比缩放。
      return pw.Container(
        padding: context.config.cellPadding,
        alignment: context.config.dataAlignment,
        child: pw.ConstrainedBox(
          constraints: pw.BoxConstraints(
            maxWidth: effectiveMaxWidth,
            maxHeight: effectiveMaxHeight,
          ),
          child: renderedImage,
        ),
      );
    } catch (e) {
      dev.log('图片渲染失败: ${imageContent.imageUrl} - $e', level: 900);
      return _buildPlaceholder(imageContent, context);
    } finally {
      if (ownsLoader) {
        loader.dispose();
      }
    }
  }

  /// 构建占位符
  pw.Widget _buildPlaceholder(ImageContent content, CellRenderContext context) {
    return pw.Container(
      padding: context.config.cellPadding,
      alignment: context.config.dataAlignment,
      child: pw.Text(
        content.displayText,
        style: pw.TextStyle(
          fontSize:
              context.config.dataFontSize ??
              context.pdfContext.theme.defaultFontSize,
          color: PdfColors.grey,
          font:
              context.pdfContext.theme.defaultFont ??
              DefaultTheme.getFontByWeight(400),
        ),
      ),
    );
  }
}

/// 单元格渲染器工厂
class CellRendererFactory {
  static final Map<CellContentType, CellRenderer> _renderers = {
    CellContentType.text: TextCellRenderer(),
    CellContentType.image: ImageCellRenderer(),
  };

  /// 获取渲染器
  static CellRenderer? getRenderer(CellContentType type) {
    return _renderers[type];
  }

  /// 注册自定义渲染器
  static void registerRenderer(CellContentType type, CellRenderer renderer) {
    _renderers[type] = renderer;
  }
}
