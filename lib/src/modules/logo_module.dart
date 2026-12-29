import 'dart:developer' as dev;
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:pdf_export_print/src/configs/configs.dart';
import 'package:pdf_export_print/src/constants/constants.dart';
import 'package:pdf_export_print/src/core/core.dart';
import 'package:pdf_export_print/src/models/models.dart';
import 'package:pdf_export_print/src/themes/themes.dart';

/// Logo模块，用于在PDF页面显示Logo图片（支持光栅图与SVG）
class LogoModule extends PDFModule {
  final LogoConfig _config;
  final ModuleDescriptor _descriptor;

  LogoModule({LogoConfig? config, required ModuleDescriptor descriptor})
    : this._internal(config ?? LogoConfig.defaultConfig(), descriptor);

  LogoModule._internal(this._config, this._descriptor) : super(_config);

  @override
  ModuleDescriptor get descriptor => _descriptor;

  @override
  Future<List<pw.Widget>> render(
    ModuleDescriptor descriptor,
    PDFContext context,
  ) async {
    // 直接使用 ModuleDescriptor 中的数据，或者如果传入的就是 LogoData 则直接使用
    final LogoData logoData;

    if (descriptor is LogoData) {
      logoData = descriptor;
    } else {
      logoData = LogoData.fromDescriptor(descriptor);
    }

    if (logoData.logoUrl.isEmpty) {
      return [];
    }

    final bool ownsLoader = context.imageLoader == null;
    final PDFImageLoader loader = context.imageLoader ?? PDFImageLoader();

    try {
      // 复用构建期共享图片缓存器加载图片
      final Uint8List? imageData = await loader.load(logoData.logoUrl);
      if (imageData == null) {
        return _buildPlaceholderWidgets(logoData, context);
      }

      final pw.Widget renderedImage = PDFImageLoader.buildImageWidget(
        logoData.logoUrl,
        imageData,
        fit: pw.BoxFit.contain,
      );

      // 使用LogoData中的尺寸，如果没有则使用配置中的默认值
      final double width = logoData.width ?? _config.defaultWidth;
      final double height = logoData.height ?? _config.defaultHeight;

      return <pw.Widget>[
        pw.Container(
          width: context.availableWidth,
          alignment: _config.alignment,
          child: pw.SizedBox(
            width: width,
            height: height,
            child: renderedImage,
          ),
        ),
        if (_config.bottomSpacing > 0) pw.SizedBox(height: _config.bottomSpacing),
      ];
    } catch (e) {
      dev.log('Logo加载失败: $e', level: 900);
      return _buildPlaceholderWidgets(logoData, context);
    } finally {
      if (ownsLoader) {
        loader.dispose();
      }
    }
  }

  @override
  bool canRender(ModuleDescriptor descriptor) {
    try {
      final LogoData logoData;
      if (descriptor is LogoData) {
        logoData = descriptor;
      } else {
        logoData = LogoData.fromDescriptor(descriptor);
      }
      return logoData.logoUrl.isNotEmpty;
    } catch (e) {
      return false;
    }
  }

  /// 构建与成功态保持一致对齐、尺寸、字体与底部间距的占位符组件列表
  List<pw.Widget> _buildPlaceholderWidgets(
    LogoData logoData,
    PDFContext context,
  ) {
    final double width = logoData.width ?? _config.defaultWidth;
    final double height = logoData.height ?? _config.defaultHeight;
    final pw.Widget placeholder = pw.Container(
      width: context.availableWidth,
      alignment: _config.alignment,
      child: pw.Container(
        width: width,
        height: height,
        decoration: pw.BoxDecoration(
          border: pw.Border.all(
            color: PdfColors.grey,
            width: LogoConstants.placeholderBorderWidth,
          ),
        ),
        child: pw.Center(
          child: pw.Text(
            'Logo',
            style: pw.TextStyle(
              color: PdfColors.grey,
              fontSize: LogoConstants.placeholderFontSize,
              font:
                  context.theme.defaultFont ?? DefaultTheme.getFontByWeight(400),
            ),
          ),
        ),
      ),
    );

    return <pw.Widget>[
      placeholder,
      if (_config.bottomSpacing > 0) pw.SizedBox(height: _config.bottomSpacing),
    ];
  }
}
