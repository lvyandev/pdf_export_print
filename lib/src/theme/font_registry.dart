import 'dart:developer' as dev;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart';
import 'package:pdf/widgets.dart' as pw;

/// 按字重按需加载本地中文字体数据的回调签名。
///
/// [weight] 规范化为 `400`（Regular）或 `700`（Bold）；返回 `null` 表示该字重跳过或回退。
typedef PdfFontLoader = Future<ByteData?> Function(int weight);

/// 100% 本地离线中文字体注册与加载中心。
///
/// 仅从随包资产 `assets/fonts/AlibabaPuHuiTi-*.ttf` 或业务注入的本地加载器读取字体，
/// 严禁任何远程字体下载；同时支持：
/// - 全量自定义字体时跳过内置资产加载；
/// - 单飞并发加载保护；
/// - [releaseFonts] 世代号 `_generation` 防在途加载竞态写回。
class PdfFontRegistry {
  PdfFontRegistry._();

  static const String _packagePrefix = 'packages/pdf_export_print/';
  static const Map<int, String> _assetRelativePaths = <int, String>{
    400: 'assets/fonts/AlibabaPuHuiTi-3-55-Regular.ttf',
    700: 'assets/fonts/AlibabaPuHuiTi-3-85-Bold.ttf',
  };

  static final Map<int, pw.Font> _fonts = <int, pw.Font>{};
  static final Map<int, Uint8List> _fontBytes = <int, Uint8List>{};
  static final List<pw.Font> _fallbackFonts = <pw.Font>[];
  static final List<Uint8List> _fallbackFontBytes = <Uint8List>[];
  static bool _initialized = false;
  static Future<void>? _initFuture;
  static PdfFontLoader? _customLoader;
  static Object? _lastLoadError;
  static int _generation = 0;

  /// 是否已成功注册或加载至少一个中文字体。
  static bool get isInitialized => _initialized;

  /// 最近一次加载内置/自定义字体失败时捕获的诊断错误对象（供错误提示使用）。
  static Object? get lastLoadError => _lastLoadError;

  static int _normalizeWeight(int weight) => weight <= 550 ? 400 : 700;

  /// 手动注册已解析的本地字体（400=Regular，700=Bold）。
  static void registerFont(int weight, pw.Font font) {
    _fonts[_normalizeWeight(weight)] = font;
    _initialized = true;
    _lastLoadError = null;
  }

  /// 注册单个回退字体（用于补齐生僻字、特殊符号、数学字符等）。
  static void registerFallbackFont(pw.Font font) {
    if (!_fallbackFonts.contains(font)) {
      _fallbackFonts.add(font);
    }
  }

  /// 批量注册回退字体列表（透传至 `pw.ThemeData.withFont(..., fontFallback: ...)`）。
  static void registerFallbackFonts(Iterable<pw.Font> fonts) {
    for (final pw.Font font in fonts) {
      registerFallbackFont(font);
    }
  }

  /// 通过原始 TTF/OTF 字节注册回退字体（支持随字节安全透传至后台 Isolate）。
  static void registerFallbackFontBytes(Uint8List bytes) {
    if (bytes.isEmpty) return;
    final Uint8List copy = Uint8List.fromList(bytes);
    final pw.Font font = pw.Font.ttf(ByteData.sublistView(copy));
    _fallbackFonts.add(font);
    _fallbackFontBytes.add(copy);
  }

  /// 清除已注册的回退字体。
  static void clearFallbackFonts() {
    _fallbackFonts.clear();
    _fallbackFontBytes.clear();
  }

  /// 当前已注册的全局回退字体只读列表。
  static List<pw.Font> get fontFallback =>
      List<pw.Font>.unmodifiable(_fallbackFonts);

  /// 已缓存的回退字体原始字节列表（供后台 Isolate 重建 `pw.Font`）。
  static List<Uint8List> get cachedFallbackBytes =>
      List<Uint8List>.unmodifiable(_fallbackFontBytes);

  /// 注册自定义本地字体加载器（传 `null` 恢复默认内置资产加载）。
  static void registerFontLoader(PdfFontLoader? loader) {
    _customLoader = loader;
  }

  /// 按字重获取已加载字体；若尚未初始化返回 `null`。
  static pw.Font? getFont(int weight) {
    if (!_initialized || _fonts.isEmpty) {
      return null;
    }
    final int normalized = _normalizeWeight(weight);
    return _fonts[normalized] ?? _fonts[400] ?? _fonts[700];
  }

  static pw.Font? get regularFont => getFont(400);
  static pw.Font? get boldFont => getFont(700);

  /// 已缓存的常规字重原始 TTF 字节（只读副本视图，供后台 Isolate 重建 `pw.Font`）。
  static Uint8List? get cachedRegularBytes => _fontBytes[400];

  /// 已缓存的粗体字重原始 TTF 字节（只读副本视图，供后台 Isolate 重建 `pw.Font`）。
  static Uint8List? get cachedBoldBytes => _fontBytes[700];

  /// 确保字体就绪。
  ///
  /// 当调用方已显式提供全部自定义字体（[hasFullCustomFonts] == `true`）时直接跳过内置加载。
  static Future<void> ensureLoaded({bool hasFullCustomFonts = false}) {
    if (hasFullCustomFonts) {
      return Future<void>.value();
    }
    if (_initialized && _fonts.isNotEmpty) {
      return Future<void>.value();
    }
    return _initFuture ??= _doLoad();
  }

  /// 释放已缓存的中文字体对象（保留自定义 loader，且使在途旧加载任务自动失效防竞态）。
  static void releaseFonts() {
    _generation++;
    _fonts.clear();
    _fontBytes.clear();
    _fallbackFonts.clear();
    _fallbackFontBytes.clear();
    _initialized = false;
    _initFuture = null;
    _lastLoadError = null;
  }

  /// 重置全部静态状态（仅供单元测试隔离）。
  @visibleForTesting
  static void resetForTesting() {
    releaseFonts();
    _customLoader = null;
  }

  static Future<void> _doLoad() async {
    final int generation = _generation;
    Object? lastError;
    try {
      for (final MapEntry<int, String> entry in _assetRelativePaths.entries) {
        final int weight = entry.key;
        final String relativePath = entry.value;
        try {
          final ByteData? data = _customLoader != null
              ? await _customLoader!(weight)
              : await _loadBundledFont(relativePath);
          if (generation != _generation) {
            return;
          }
          if (data != null && data.lengthInBytes > 0) {
            final Uint8List rawBytes = Uint8List.fromList(
              data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
            );
            _fontBytes[weight] = rawBytes;
            _fonts[weight] = pw.Font.ttf(ByteData.sublistView(rawBytes));
          }
        } catch (e) {
          if (generation != _generation) {
            return;
          }
          lastError = e;
          dev.log('本地离线字体加载失败: $relativePath - $e', level: 900);
        }
      }

      if (generation != _generation) {
        return;
      }

      _initialized = _fonts.isNotEmpty;
      _lastLoadError = _initialized ? null : (lastError ?? _lastLoadError);
    } finally {
      if (generation == _generation) {
        _initFuture = null;
      }
    }
  }

  static Future<ByteData?> _loadBundledFont(String relativePath) async {
    try {
      return await rootBundle.load('$_packagePrefix$relativePath');
    } catch (firstError) {
      try {
        return await rootBundle.load(relativePath);
      } catch (secondError) {
        _lastLoadError = secondError;
        return null;
      }
    }
  }
}
