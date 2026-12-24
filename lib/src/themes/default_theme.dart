import 'dart:developer' as dev;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'style_theme.dart';

/// 按字重按需加载中文字体数据的回调签名。
///
/// [weight] 规范化为 `400`（Regular）或 `700`（Bold）；返回 `null` 表示该字重跳过或回退。
typedef ChineseFontLoader = Future<ByteData?> Function(int weight);

/// 默认样式主题
class DefaultTheme extends StyleTheme {
  static final Map<int, pw.Font> _chineseFonts = <int, pw.Font>{};
  static bool _fontsInitialized = false;
  static Future<void>? _initFuture;
  static ChineseFontLoader? _customFontLoader;

  /// 是否已成功加载或注册至少一个中文字体。
  static bool get isFontsInitialized => _fontsInitialized;

  @override
  PdfColor get primaryColor => PdfColors.black;

  @override
  PdfColor get titleColor => PdfColors.red;

  @override
  PdfColor get borderColor => PdfColors.black;

  @override
  PdfColor get backgroundColor => PdfColors.white;

  @override
  pw.Font? get defaultFont => getFontByWeight(400);

  @override
  pw.Font? get titleFont => getFontByWeight(700);

  @override
  pw.Font? get boldFont => getFontByWeight(700);

  @override
  double get defaultFontSize => 12;

  @override
  double get titleFontSize => 16;

  @override
  double get borderWidth => 1.0;

  static int _normalizeWeight(int weight) => weight <= 550 ? 400 : 700;

  /// 手动注册已解析的中文字体，避免从随包资源加载。
  static void registerChineseFont(int weight, pw.Font font) {
    _chineseFonts[_normalizeWeight(weight)] = font;
    _fontsInitialized = true;
  }

  /// 注册自定义中文字体异步加载器（传 `null` 恢复默认内置资源加载）。
  static void registerFontLoader(ChineseFontLoader? loader) {
    _customFontLoader = loader;
  }

  /// 重置静态字体缓存状态（仅供单元测试隔离使用）。
  @visibleForTesting
  static void resetForTesting() {
    _chineseFonts.clear();
    _fontsInitialized = false;
    _initFuture = null;
    _customFontLoader = null;
  }

  /// 根据字体粗细获取对应字体（精简版映射）
  static pw.Font? getFontByWeight(int weight) {
    if (!_fontsInitialized) return null;

    // 精简映射逻辑：只有Regular(400)和Bold(700)两个字重
    // weight 100-550 映射到Regular(400)
    // weight 600-900 映射到Bold(700)
    final int mappedWeight = _normalizeWeight(weight);

    return _chineseFonts[mappedWeight] ??
        _chineseFonts[400] ??
        _chineseFonts[700];
  }

  /// 初始化中文字体（支持单飞并发保护；加载失败不锁死状态，允许后续重试）。
  static Future<void> initChineseFont() {
    if (_fontsInitialized && _chineseFonts.isNotEmpty) {
      return Future<void>.value();
    }
    return _initFuture ??= _doInitChineseFont();
  }

  static Future<void> _doInitChineseFont() async {
    try {
      const String packageName = 'pdf_export_print';
      const Map<int, String> fontFiles = <int, String>{
        400: 'packages/$packageName/assets/fonts/AlibabaPuHuiTi-3-55-Regular.ttf',
        700: 'packages/$packageName/assets/fonts/AlibabaPuHuiTi-3-85-Bold.ttf',
      };

      for (final MapEntry<int, String> entry in fontFiles.entries) {
        final int weight = entry.key;
        final String fontPath = entry.value;

        try {
          final ByteData? fontData = _customFontLoader != null
              ? await _customFontLoader!(weight)
              : await rootBundle.load(fontPath);
          if (fontData != null) {
            _chineseFonts[weight] = pw.Font.ttf(fontData);
          }
        } catch (e) {
          dev.log('加载字体失败: $fontPath - $e', level: 900);
          continue;
        }
      }

      if (_chineseFonts.isEmpty) {
        _fontsInitialized = false;
        dev.log(
          '未找到任何中文字体文件，请确保在assets/fonts/目录下添加阿里巴巴普惠体字体文件或通过 registerChineseFont/registerFontLoader 注册',
          level: 900,
        );
      } else {
        _fontsInitialized = true;
        dev.log('成功加载中文字体: ${_chineseFonts.keys.toList()}', level: 800);
      }
    } catch (e) {
      _fontsInitialized = false;
      dev.log('中文字体加载失败: $e', level: 1000);
    } finally {
      _initFuture = null;
    }
  }
}
