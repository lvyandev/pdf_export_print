import 'package:pdf/widgets.dart' as pw;
import 'package:pdf_export_print/src/core/pdf_image_loader.dart';
import 'package:pdf_export_print/src/themes/themes.dart';

/// PDF上下文，提供渲染时的环境信息
class PDFContext {
  /// 可用页面宽度
  final double availableWidth;

  /// 可用页面高度
  final double availableHeight;

  /// 当前页码
  final int currentPage;

  /// 样式主题
  final StyleTheme theme;

  /// 页面边距
  final pw.EdgeInsets margins;

  /// 当前构建作用域共享的图片加载与缓存器（可选）
  final PDFImageLoader? imageLoader;

  PDFContext({
    required this.availableWidth,
    required this.availableHeight,
    required this.currentPage,
    required this.theme,
    required this.margins,
    this.imageLoader,
  });

  /// 创建携带修改字段的新上下文
  PDFContext copyWith({
    double? availableWidth,
    double? availableHeight,
    int? currentPage,
    StyleTheme? theme,
    pw.EdgeInsets? margins,
    PDFImageLoader? imageLoader,
  }) {
    return PDFContext(
      availableWidth: availableWidth ?? this.availableWidth,
      availableHeight: availableHeight ?? this.availableHeight,
      currentPage: currentPage ?? this.currentPage,
      theme: theme ?? this.theme,
      margins: margins ?? this.margins,
      imageLoader: imageLoader ?? this.imageLoader,
    );
  }
}
