import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:developer' as dev;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../ir/print_cell.dart';

/// 按目标请求 [Uri] 动态提供自定义请求头的回调签名。
typedef PdfImageHeaderProvider =
    FutureOr<Map<String, String>?> Function(Uri uri);

/// 单次或跨次 PDF 构建作用域内的图片加载与缓存器。
///
/// 核心能力与安全守卫：
/// - 复用的作用域 [http.Client]（构建结束时由 [dispose] 统一释放，外部注入的 client 不会误关）；
/// - 按 URL 去重的字节缓存（并发同源合并、带 TTL 与条数上限的失败负缓存、按总字节上限 [maxTotalCacheBytes] LRU 淘汰）；
/// - 单图字节上限保护 [maxImageBytes]（`Content-Length` 与流式分片双重截断防 OOM）；
/// - 鉴权安全防线：[allowedHeaderOrigins] / [headerProvider] / [allowPrivateNetworkHosts] 守卫 +
///   手动跟踪重定向（上限 5 跳，跨域重定向严格剥离 `Authorization`/`Cookie` 等敏感头）；
/// - 响应 `Content-Type` 预检 + 魔数/解码探针 + [buildImageWidget] 异常降级占位，杜绝损坏图/HEIC/HTML 200 响应击垮整份 PDF；
/// - 诊断日志自动脱敏 URL 查询串与凭据；100% Wasm/Web 兼容（零 `dart:io`）。
class PdfImageLoader {
  /// 默认单次请求超时时间。
  static const Duration defaultTimeout = Duration(seconds: 5);

  /// 默认最大并发请求数。
  static const int defaultMaxConcurrency = 5;

  /// 默认单张图片最大允许字节数（10 MB）。
  static const int defaultMaxImageBytes = 10 * 1024 * 1024;

  /// 默认缓存总字节数上限（50 MB）。
  static const int defaultMaxTotalCacheBytes = 50 * 1024 * 1024;

  /// 手动跟踪 HTTP 重定向的最大跳数上限。
  static const int maxRedirects = 5;

  /// 默认失败负缓存存活时间（30 秒）。
  static const Duration defaultNegativeCacheTtl = Duration(seconds: 30);

  /// 默认失败负缓存最大条目上限（500 条）。
  static const int defaultMaxNegativeCacheEntries = 500;

  static const Set<int> _redirectStatusCodes = <int>{301, 302, 303, 307, 308};

  static const Set<String> _sensitiveHeaderNames = <String>{
    'authorization',
    'proxy-authorization',
    'cookie',
    'x-auth-token',
    'x-access-token',
    'x-api-key',
    'x-csrf-token',
    'token',
  };

  final http.Client _client;
  final bool _ownsClient;
  final Duration timeout;
  final int maxConcurrency;

  /// 单张图片允许的最大字节数（超限拒绝加载，防 OOM）。
  final int maxImageBytes;

  /// 缓存字节总上限（超限按 LRU 淘汰最久未使用的成功缓存条目）。
  final int maxTotalCacheBytes;

  /// 透传给网络图片请求的静态自定义请求头（用于鉴权附件等场景）。
  final Map<String, String>? headers;

  /// 允许附带静态 [headers] 的规范化源白名单（形如 `https://api.example.com` 或 `https://host:8443`）。
  /// 为 `null` 时初始源放行，但跨域重定向仍严格剥离敏感头；非空时仅允许匹配源附带静态请求头。
  final Set<String>? allowedHeaderOrigins;

  /// 按目标 [Uri] 动态提供请求头的回调（在每一跳重定向后按真实目标源求值）。
  final PdfImageHeaderProvider? headerProvider;

  /// 是否允许访问私有网络 / 回环 / 链路本地主机（如 `127.0.0.1`、`10.x`、`169.254.x`、`localhost`）。
  /// 默认 `false`（SSRF 防护）；内网私有化部署宿主可显式设为 `true`。
  final bool allowPrivateNetworkHosts;

  /// 失败负缓存存活时间。
  final Duration negativeCacheTtl;

  /// 失败负缓存最大条目数上限。
  final int maxNegativeCacheEntries;

  /// 可选图片预处理回调（如压缩、缩略图生成），在字节大小与格式校验通过后执行。
  final FutureOr<Uint8List> Function(Uint8List bytes)? imagePreprocessor;

  final DateTime Function() _clock;
  final Map<String, Future<Uint8List?>> _inFlight =
      <String, Future<Uint8List?>>{};
  final LinkedHashMap<String, Uint8List> _resolvedCache =
      LinkedHashMap<String, Uint8List>();
  final LinkedHashMap<String, DateTime> _negativeCache =
      LinkedHashMap<String, DateTime>();
  final Queue<Completer<void>> _waitQueue = Queue<Completer<void>>();
  int _totalCacheBytes = 0;
  int _activeRequests = 0;
  bool _disposed = false;

  PdfImageLoader({
    http.Client? client,
    this.timeout = defaultTimeout,
    int maxConcurrency = defaultMaxConcurrency,
    this.maxImageBytes = defaultMaxImageBytes,
    this.maxTotalCacheBytes = defaultMaxTotalCacheBytes,
    Map<String, String>? headers,
    Iterable<String>? allowedHeaderOrigins,
    this.headerProvider,
    this.allowPrivateNetworkHosts = false,
    this.negativeCacheTtl = defaultNegativeCacheTtl,
    this.maxNegativeCacheEntries = defaultMaxNegativeCacheEntries,
    this.imagePreprocessor,
    @visibleForTesting DateTime Function()? clock,
  }) : _client = client ?? http.Client(),
       _ownsClient = client == null,
       maxConcurrency = maxConcurrency.clamp(1, 16),
       headers = (headers == null || headers.isEmpty)
           ? null
           : Map<String, String>.unmodifiable(headers),
       allowedHeaderOrigins = _normalizeAllowedOrigins(allowedHeaderOrigins),
       _clock = clock ?? DateTime.now {
    if (maxImageBytes <= 0) {
      throw ArgumentError.value(maxImageBytes, 'maxImageBytes', '必须大于 0');
    }
    if (maxTotalCacheBytes < 0) {
      throw ArgumentError.value(
        maxTotalCacheBytes,
        'maxTotalCacheBytes',
        '不能小于 0',
      );
    }
    if (maxNegativeCacheEntries < 0) {
      throw ArgumentError.value(
        maxNegativeCacheEntries,
        'maxNegativeCacheEntries',
        '不能小于 0',
      );
    }
  }

  /// 当前已缓存图片总字节数。
  int get cachedBytes => _totalCacheBytes;

  /// 当前已缓存条目数（含未过期失败负缓存）。
  int get cacheEntryCount {
    _evictExpiredNegativeEntries();
    return _resolvedCache.length + _negativeCache.length;
  }

  /// 当前未过期失败负缓存条目数。
  int get negativeCacheEntryCount {
    _evictExpiredNegativeEntries();
    return _negativeCache.length;
  }

  /// 同步读取已缓存字节（用于预取完成后的纯同步布局阶段）。
  Uint8List? getCached(String url) {
    final String normalized = url.trim();
    if (normalized.isEmpty || !_resolvedCache.containsKey(normalized)) {
      return null;
    }
    final Uint8List? value = _resolvedCache.remove(normalized);
    if (value == null) return null;
    _resolvedCache[normalized] = value;
    return value;
  }

  /// 解析单个 [PrintImageSource]（优先内存字节，否则走缓存/网络加载）。
  Future<Uint8List?> loadSource(PrintImageSource source) async {
    if (source.bytes != null && source.bytes!.isNotEmpty) {
      return _validateAndPreprocess(source.name ?? 'memory', source.bytes);
    }
    final String? url = source.url;
    if (url == null || url.trim().isEmpty) return null;
    return load(url);
  }

  /// 加载单个图片资源（同一作用域内按规范化 URL 缓存结果并按 LRU 更新热度）。
  Future<Uint8List?> load(String url) {
    final String normalized = url.trim();
    if (normalized.isEmpty) {
      return Future<Uint8List?>.value(null);
    }

    if (_resolvedCache.containsKey(normalized)) {
      final Uint8List cached = _resolvedCache.remove(normalized)!;
      _resolvedCache[normalized] = cached;
      return Future<Uint8List?>.value(cached);
    }

    if (_isNegativelyCached(normalized)) {
      return Future<Uint8List?>.value(null);
    }

    final Future<Uint8List?>? pending = _inFlight[normalized];
    if (pending != null) {
      return pending;
    }

    final Future<Uint8List?> future = _loadAndCache(normalized);
    _inFlight[normalized] = future;
    return future;
  }

  /// 并发预加载一批图片 URL（自动去重并受 [maxConcurrency] 限制），
  /// 并直接返回本次预取成功的 `url -> bytes` 映射（避免单文档大图超 LRU 容量时静默丢图）。
  Future<Map<String, Uint8List>> prefetch(Iterable<String> urls) async {
    final List<String> uniqueUrls = <String>[];
    final Set<String> seen = <String>{};
    for (final String url in urls) {
      final String normalized = url.trim();
      if (normalized.isNotEmpty && seen.add(normalized)) {
        uniqueUrls.add(normalized);
      }
    }
    if (uniqueUrls.isEmpty) return <String, Uint8List>{};

    final List<Uint8List?> results = await Future.wait<Uint8List?>(
      uniqueUrls.map(load),
    );
    final Map<String, Uint8List> fetched = <String, Uint8List>{};
    for (int i = 0; i < uniqueUrls.length; i++) {
      final Uint8List? bytes = results[i];
      if (bytes != null && bytes.isNotEmpty) {
        fetched[uniqueUrls[i]] = bytes;
      }
    }
    return fetched;
  }

  /// 清空当前已缓存的图片字节数据与失败负缓存。
  void clearCache() {
    _resolvedCache.clear();
    _negativeCache.clear();
    _totalCacheBytes = 0;
  }

  /// 释放内部持有的 [http.Client] 与字节缓存（外部注入的 client 不由此处关闭）。
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    clearCache();
    if (_ownsClient) {
      _client.close();
    }
  }

  /// 对用于诊断日志的 URL 脱敏：剥离查询串、片段与内嵌用户凭据，截断 Data URI。
  static String sanitizeUrlForLog(String url) {
    final String trimmed = url.trim();
    if (trimmed.isEmpty) return '';
    final String lower = trimmed.toLowerCase();
    if (lower.startsWith('data:')) {
      final int comma = trimmed.indexOf(',');
      if (comma != -1) {
        return '${trimmed.substring(0, comma)},<redacted:${trimmed.length - comma - 1}B>';
      }
      return 'data:<redacted>';
    }
    final Uri? uri = Uri.tryParse(trimmed);
    if (uri != null && uri.hasScheme && uri.host.isNotEmpty) {
      return _sanitizeUriForLog(uri);
    }
    final int q = trimmed.indexOf('?');
    final int h = trimmed.indexOf('#');
    int cut = trimmed.length;
    if (q != -1 && q < cut) cut = q;
    if (h != -1 && h < cut) cut = h;
    return cut < trimmed.length
        ? '${trimmed.substring(0, cut)}?<redacted>'
        : trimmed;
  }

  static String _sanitizeUriForLog(Uri uri) {
    final StringBuffer sb = StringBuffer()
      ..write(uri.scheme)
      ..write('://')
      ..write(uri.host);
    if (uri.hasPort && !_isDefaultPort(uri.scheme, uri.port)) {
      sb
        ..write(':')
        ..write(uri.port);
    }
    sb.write(uri.path);
    if (uri.hasQuery) {
      sb.write('?<redacted>');
    }
    return sb.toString();
  }

  /// 计算稳定的跨平台字节内容指纹（Web/Wasm 53-bit 与 Native 64-bit 行为一致），用于去重与缓存键。
  static String computeBytesFingerprint(Uint8List bytes) {
    int h1 = 0x811c9dc5;
    int h2 = 0x9e3779b9;
    final int len = bytes.length;
    for (int i = 0; i < len; i++) {
      final int b = bytes[i];
      h1 = ((h1 ^ b) * 0x01000193) & 0xFFFFFFFF;
      h2 = (((h2 << 5) | (h2 >>> 27)) ^ (b + i)) & 0xFFFFFFFF;
    }
    return '$len:${h1.toRadixString(16)}:${h2.toRadixString(16)}';
  }

  /// 判断图片字节或来源是否为 SVG（使用 [Uint8List.sublistView] 零拷贝截取头部）。
  static bool isSvg(String url, Uint8List bytes) {
    final String trimmed = url.trim();
    final String lower = trimmed.toLowerCase();
    if (lower.startsWith('data:image/svg+xml')) {
      return true;
    }
    final String lowerPath = Uri.tryParse(trimmed)?.path.toLowerCase() ?? lower;
    if (lowerPath.endsWith('.svg')) {
      return true;
    }
    if (bytes.isEmpty) return false;

    final int headLength = bytes.length < 256 ? bytes.length : 256;
    final Uint8List headBytes = Uint8List.sublistView(bytes, 0, headLength);
    final String head = utf8
        .decode(headBytes, allowMalformed: true)
        .trimLeft()
        .toLowerCase();
    return head.startsWith('<svg') ||
        (head.startsWith('<?xml') && head.contains('<svg'));
  }

  /// 校验字节流是否为受 `package:pdf` 支持且可解析的有效图像（拦截 HTML 登录页、JSON、HEIC、截断/损坏图）。
  static bool isSupportedImageBytes(String url, Uint8List bytes) {
    if (bytes.isEmpty) return false;

    // 1. 显式拒绝 ISO BMFF 容器（HEIC / HEIF / AVIF / MP4），package:pdf 不支持
    if (bytes.length >= 12 &&
        bytes[4] == 0x66 &&
        bytes[5] == 0x74 &&
        bytes[6] == 0x79 &&
        bytes[7] == 0x70) {
      return false;
    }

    // 2. SVG 校验：必须是可被 pw.SvgImage 解析的合法 SVG XML（拒绝 HTML 文本/坏 XML）
    if (isSvg(url, bytes)) {
      final String svgStr = utf8.decode(bytes, allowMalformed: true);
      final String trimmedLower = svgStr.trimLeft().toLowerCase();
      if (trimmedLower.startsWith('<!doctype html') ||
          trimmedLower.startsWith('<html')) {
        return false;
      }
      if (!trimmedLower.contains('<svg')) {
        return false;
      }
      try {
        pw.SvgImage(svg: svgStr);
        return true;
      } catch (_) {
        return false;
      }
    }

    // 3. 光栅图魔数快速初筛（PNG / JPEG / GIF / WebP / BMP / TIFF）
    if (!_hasSupportedRasterMagic(bytes)) {
      return false;
    }

    // 4. PNG 完整性检查：要求包含 IHDR 且具备合法宽高与 IEND 结尾标记
    if (_isPngMagic(bytes)) {
      if (bytes.length < 33 ||
          bytes[12] != 0x49 ||
          bytes[13] != 0x48 ||
          bytes[14] != 0x44 ||
          bytes[15] != 0x52) {
        return false;
      }
      final ByteData ihdr = ByteData.sublistView(bytes, 16, 24);
      final int w = ihdr.getUint32(0, Endian.big);
      final int h = ihdr.getUint32(4, Endian.big);
      if (w <= 0 || h <= 0) return false;
      if (!_containsPngIend(bytes)) return false;
    }

    // 5. 构造期解码器头探针（捕获畸形头部、空尺寸或不支持编码）
    try {
      pw.MemoryImage(bytes);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// 根据字节内容构建 SVG 或光栅图片组件；内置 `try/catch` 与绘制期兜底，
  /// 损坏图片自动降级为占位文案/空白框，绝不击垮整份 PDF。
  ///
  /// 传入 [imageProviderCache] 时，按字节指纹复用同一 [pw.ImageProvider] 实例，
  /// 在同一 `pw.Document`（如批量合并百份单据）中共享底层 `PdfImage` XObject 零重复嵌入。
  static pw.Widget buildImageWidget(
    String url,
    Uint8List bytes, {
    pw.BoxFit fit = pw.BoxFit.contain,
    double? width,
    double? height,
    String? altText,
    pw.TextStyle? placeholderStyle,
    Map<String, pw.ImageProvider>? imageProviderCache,
    String? cacheKey,
  }) {
    final pw.Widget fallback = _buildFallbackWidget(
      altText: altText,
      placeholderStyle: placeholderStyle,
      width: width,
      height: height,
    );

    if (bytes.isEmpty) {
      return fallback;
    }

    if (isSvg(url, bytes)) {
      try {
        final String svgStr = utf8.decode(bytes, allowMalformed: true);
        if (!svgStr.toLowerCase().contains('<svg')) {
          return fallback;
        }
        final pw.SvgImage svgWidget = pw.SvgImage(
          svg: svgStr,
          fit: fit,
          width: width,
          height: height,
        );
        return _SafeImageWidget(child: svgWidget, fallback: fallback);
      } catch (e) {
        dev.log(
          'SVG 图片构建失败，已安全降级: ${sanitizeUrlForLog(url)} - $e',
          level: 900,
        );
        return fallback;
      }
    }

    if (!_hasSupportedRasterMagic(bytes)) {
      dev.log(
        '图片字节魔数不支持或已损坏，已安全降级: ${sanitizeUrlForLog(url)}',
        level: 900,
      );
      return fallback;
    }

    try {
      pw.ImageProvider provider;
      if (imageProviderCache != null) {
        final String effectiveKey =
            (cacheKey != null && cacheKey.isNotEmpty)
                ? cacheKey
                : computeBytesFingerprint(bytes);
        provider = imageProviderCache.putIfAbsent(
          effectiveKey,
          () => pw.MemoryImage(bytes),
        );
      } else {
        provider = pw.MemoryImage(bytes);
      }
      final pw.Image imageWidget = pw.Image(
        provider,
        fit: fit,
        width: width,
        height: height,
      );
      return _SafeImageWidget(child: imageWidget, fallback: fallback);
    } catch (e) {
      dev.log(
        '光栅图片构建失败，已安全降级: ${sanitizeUrlForLog(url)} - $e',
        level: 900,
      );
      return fallback;
    }
  }

  static pw.Widget _buildFallbackWidget({
    String? altText,
    pw.TextStyle? placeholderStyle,
    double? width,
    double? height,
  }) {
    final String? label = altText?.trim();
    if (label != null && label.isNotEmpty) {
      return pw.Text(label, style: placeholderStyle);
    }
    return pw.SizedBox(width: width ?? 0, height: height ?? 0);
  }

  static bool _isPngMagic(Uint8List bytes) {
    return bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47 &&
        bytes[4] == 0x0D &&
        bytes[5] == 0x0A &&
        bytes[6] == 0x1A &&
        bytes[7] == 0x0A;
  }

  static bool _containsPngIend(Uint8List bytes) {
    final int start = bytes.length > 64 ? bytes.length - 64 : 0;
    for (int i = bytes.length - 4; i >= start; i--) {
      if (bytes[i] == 0x49 &&
          bytes[i + 1] == 0x45 &&
          bytes[i + 2] == 0x4E &&
          bytes[i + 3] == 0x44) {
        return true;
      }
    }
    return false;
  }

  static bool _hasSupportedRasterMagic(Uint8List bytes) {
    if (bytes.length < 4) return false;
    // PNG: 89 50 4E 47 0D 0A 1A 0A
    if (_isPngMagic(bytes)) return true;
    // JPEG: FF D8 FF
    if (bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF) {
      return true;
    }
    // GIF: GIF87a / GIF89a
    if (bytes.length >= 6 &&
        bytes[0] == 0x47 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x38 &&
        (bytes[4] == 0x37 || bytes[4] == 0x39) &&
        bytes[5] == 0x61) {
      return true;
    }
    // WebP: RIFF....WEBP
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return true;
    }
    // BMP: BM
    if (bytes[0] == 0x42 && bytes[1] == 0x4D && bytes.length >= 14) {
      return true;
    }
    // TIFF: II*\0 or MM\0*
    if ((bytes[0] == 0x49 &&
            bytes[1] == 0x49 &&
            bytes[2] == 0x2A &&
            bytes[3] == 0x00) ||
        (bytes[0] == 0x4D &&
            bytes[1] == 0x4D &&
            bytes[2] == 0x00 &&
            bytes[3] == 0x2A)) {
      return true;
    }
    return false;
  }

  Future<Uint8List?> _loadAndCache(String normalized) async {
    try {
      final Uint8List? rawBytes = await _loadUncached(normalized);
      final Uint8List? processed = await _validateAndPreprocess(
        normalized,
        rawBytes,
      );
      _storeInCache(normalized, processed);
      return processed;
    } finally {
      _inFlight.remove(normalized);
    }
  }

  Future<Uint8List?> _validateAndPreprocess(
    String url,
    Uint8List? rawBytes,
  ) async {
    if (rawBytes == null || rawBytes.isEmpty) return null;
    if (rawBytes.length > maxImageBytes) {
      dev.log(
        '图片超出单图字节上限(${rawBytes.length} > $maxImageBytes): ${sanitizeUrlForLog(url)}',
        level: 900,
      );
      return null;
    }

    if (!isSupportedImageBytes(url, rawBytes)) {
      dev.log(
        '图片魔数或解码探针校验未通过，已拒绝: ${sanitizeUrlForLog(url)}',
        level: 900,
      );
      return null;
    }

    final FutureOr<Uint8List> Function(Uint8List bytes)? preprocessor =
        imagePreprocessor;
    if (preprocessor == null) return rawBytes;

    try {
      final Uint8List processed = await preprocessor(rawBytes);
      if (processed.isEmpty || processed.length > maxImageBytes) {
        return null;
      }
      if (!isSupportedImageBytes(url, processed)) {
        return null;
      }
      return processed;
    } catch (e) {
      dev.log('图片预处理失败: ${sanitizeUrlForLog(url)} - $e', level: 900);
      return null;
    }
  }

  bool _isNegativelyCached(String key) {
    final DateTime? recordedAt = _negativeCache[key];
    if (recordedAt == null) return false;
    if (negativeCacheTtl <= Duration.zero ||
        _clock().difference(recordedAt) >= negativeCacheTtl) {
      _negativeCache.remove(key);
      return false;
    }
    // 命中时刷新 LRU 位置
    _negativeCache.remove(key);
    _negativeCache[key] = recordedAt;
    return true;
  }

  void _evictExpiredNegativeEntries() {
    if (_negativeCache.isEmpty) return;
    final DateTime now = _clock();
    final List<String> expired = <String>[];
    for (final MapEntry<String, DateTime> entry in _negativeCache.entries) {
      if (negativeCacheTtl <= Duration.zero ||
          now.difference(entry.value) >= negativeCacheTtl) {
        expired.add(entry.key);
      }
    }
    for (final String key in expired) {
      _negativeCache.remove(key);
    }
  }

  void _recordNegativeCache(String key) {
    if (_disposed ||
        maxNegativeCacheEntries <= 0 ||
        negativeCacheTtl <= Duration.zero) {
      return;
    }
    _negativeCache.remove(key);
    if (_negativeCache.length >= maxNegativeCacheEntries) {
      _evictExpiredNegativeEntries();
      while (_negativeCache.length >= maxNegativeCacheEntries &&
          _negativeCache.isNotEmpty) {
        _negativeCache.remove(_negativeCache.keys.first);
      }
    }
    _negativeCache[key] = _clock();
  }

  void _storeInCache(String key, Uint8List? value) {
    if (_disposed) return;

    if (_resolvedCache.containsKey(key)) {
      final Uint8List old = _resolvedCache.remove(key)!;
      _totalCacheBytes -= old.length;
    }

    if (value == null) {
      _recordNegativeCache(key);
      return;
    }

    _negativeCache.remove(key);

    if (value.length > maxTotalCacheBytes) {
      return;
    }

    while (_totalCacheBytes + value.length > maxTotalCacheBytes &&
        _resolvedCache.isNotEmpty) {
      final String evictKey = _resolvedCache.keys.first;
      final Uint8List evicted = _resolvedCache.remove(evictKey)!;
      _totalCacheBytes -= evicted.length;
    }

    _resolvedCache[key] = value;
    _totalCacheBytes += value.length;
  }

  Future<Uint8List?> _loadUncached(String url) async {
    final String lower = url.toLowerCase();

    // 1. Data URI
    if (lower.startsWith('data:image/')) {
      try {
        final UriData data = UriData.parse(url);
        final Uint8List bytes = data.contentAsBytes();
        return bytes.isEmpty ? null : bytes;
      } catch (_) {
        final int commaIndex = url.indexOf(',');
        if (commaIndex != -1) {
          final String header = lower.substring(0, commaIndex);
          final String payload = url.substring(commaIndex + 1);
          try {
            final Uint8List bytes = header.contains(';base64')
                ? base64Decode(payload)
                : Uint8List.fromList(utf8.encode(Uri.decodeComponent(payload)));
            return bytes.isEmpty ? null : bytes;
          } catch (e) {
            dev.log('Data URI 图片解码失败: $e', level: 900);
          }
        }
        return null;
      }
    }

    // 2. HTTP / HTTPS 网络图片
    final Uri? uri = Uri.tryParse(url);
    if (uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty) {
      if (!allowPrivateNetworkHosts && isPrivateNetworkHost(uri.host)) {
        dev.log(
          '已拦截私网/回环图片请求（SSRF 守卫）: ${_sanitizeUriForLog(uri)}',
          level: 900,
        );
        return null;
      }
      return _withPermit(() async {
        if (_disposed) return null;
        try {
          return await _fetchHttpBytes(uri);
        } catch (e) {
          dev.log('图片加载失败: ${sanitizeUrlForLog(url)} - $e', level: 900);
        }
        return null;
      });
    }

    // 3. Flutter 打包资源路径
    if (lower.startsWith('assets/') || lower.startsWith('packages/')) {
      try {
        final ByteData data = await rootBundle.load(url);
        if (data.lengthInBytes > 0) {
          return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
        }
      } catch (e) {
        dev.log('本地资源图片加载失败: ${sanitizeUrlForLog(url)} - $e', level: 900);
      }
      return null;
    }

    dev.log('不支持的图片来源格式: ${sanitizeUrlForLog(url)}', level: 900);
    return null;
  }

  Future<Uint8List?> _fetchHttpBytes(Uri initialUri) async {
    final Stopwatch stopwatch = Stopwatch()..start();
    Uri currentUri = initialUri;
    http.StreamedResponse? finalResponse;

    for (int hop = 0; hop <= maxRedirects; hop++) {
      if ((currentUri.scheme != 'http' && currentUri.scheme != 'https') ||
          currentUri.host.isEmpty) {
        dev.log(
          '已拒绝非法重定向协议: ${_sanitizeUriForLog(currentUri)}',
          level: 900,
        );
        return null;
      }
      if (!allowPrivateNetworkHosts && isPrivateNetworkHost(currentUri.host)) {
        dev.log(
          '已拦截私网/回环目标地址（SSRF 守卫）: ${_sanitizeUriForLog(currentUri)}',
          level: 900,
        );
        return null;
      }

      final Duration remainingForSend = timeout - stopwatch.elapsed;
      if (remainingForSend <= Duration.zero) {
        throw TimeoutException('图片请求超时', timeout);
      }

      final http.Request request = http.Request('GET', currentUri)
        ..followRedirects = false;
      final Map<String, String> resolvedHeaders = await _resolveRequestHeaders(
        initialUri: initialUri,
        currentUri: currentUri,
        isRedirectHop: hop > 0,
      );
      if (resolvedHeaders.isNotEmpty) {
        request.headers.addAll(resolvedHeaders);
      }

      final http.StreamedResponse response = await _client
          .send(request)
          .timeout(remainingForSend);

      if (_redirectStatusCodes.contains(response.statusCode)) {
        final String? location = response.headers['location']?.trim();
        await response.stream.listen(null).cancel();
        if (location == null || location.isEmpty) {
          dev.log(
            '重定向响应缺少 Location 头: ${_sanitizeUriForLog(currentUri)}',
            level: 900,
          );
          return null;
        }
        if (hop == maxRedirects) {
          dev.log(
            '图片重定向超过最大跳数上限($maxRedirects): ${_sanitizeUriForLog(currentUri)}',
            level: 900,
          );
          return null;
        }
        try {
          currentUri = currentUri.resolve(location);
        } catch (_) {
          dev.log(
            '图片重定向 Location 无法解析: ${_sanitizeUriForLog(currentUri)}',
            level: 900,
          );
          return null;
        }
        continue;
      }

      finalResponse = response;
      break;
    }

    if (finalResponse == null) return null;

    if (finalResponse.statusCode != 200) {
      await finalResponse.stream.listen(null).cancel();
      dev.log(
        '图片加载失败: ${_sanitizeUriForLog(currentUri)} - HTTP ${finalResponse.statusCode}',
        level: 900,
      );
      return null;
    }

    final String? contentType = finalResponse.headers['content-type'];
    if (!_isAllowedImageContentType(contentType)) {
      await finalResponse.stream.listen(null).cancel();
      dev.log(
        '图片响应 Content-Type 不受支持($contentType): ${_sanitizeUriForLog(currentUri)}',
        level: 900,
      );
      return null;
    }

    final int? contentLength = finalResponse.contentLength;
    if (contentLength != null && contentLength > maxImageBytes) {
      await finalResponse.stream.listen(null).cancel();
      dev.log(
        '图片超出单图字节上限($contentLength > $maxImageBytes): ${_sanitizeUriForLog(currentUri)}',
        level: 900,
      );
      return null;
    }

    final BytesBuilder builder = BytesBuilder(copy: false);
    final Completer<Uint8List?> completer = Completer<Uint8List?>();
    late final StreamSubscription<List<int>> subscription;
    subscription = finalResponse.stream.listen(
      (List<int> chunk) {
        if (builder.length + chunk.length > maxImageBytes) {
          unawaited(subscription.cancel());
          if (!completer.isCompleted) {
            dev.log(
              '图片流超出单图字节上限(> $maxImageBytes): ${_sanitizeUriForLog(currentUri)}',
              level: 900,
            );
            completer.complete(null);
          }
          return;
        }
        builder.add(chunk);
      },
      onError: (Object error, StackTrace stackTrace) {
        if (!completer.isCompleted) {
          completer.completeError(error, stackTrace);
        }
      },
      onDone: () {
        if (!completer.isCompleted) {
          final Uint8List bytes = builder.takeBytes();
          completer.complete(bytes.isEmpty ? null : bytes);
        }
      },
      cancelOnError: true,
    );

    final Duration remaining = timeout - stopwatch.elapsed;
    if (remaining <= Duration.zero) {
      await subscription.cancel();
      throw TimeoutException('图片流读取超时', timeout);
    }

    try {
      return await completer.future.timeout(remaining);
    } catch (_) {
      if (!completer.isCompleted) {
        await subscription.cancel();
      }
      rethrow;
    }
  }

  Future<Map<String, String>> _resolveRequestHeaders({
    required Uri initialUri,
    required Uri currentUri,
    required bool isRedirectHop,
  }) async {
    final Map<String, String> out = <String, String>{};
    final bool sameOrigin = !isRedirectHop || _isSameOrigin(initialUri, currentUri);
    final bool allowedStaticOrigin = _isAllowedHeaderOrigin(currentUri);

    final Map<String, String>? staticHeaders = headers;
    if (staticHeaders != null && staticHeaders.isNotEmpty) {
      if (allowedHeaderOrigins != null) {
        // 显式配置源白名单时，仅允许白名单内目标源携带静态请求头
        if (allowedStaticOrigin) {
          out.addAll(staticHeaders);
        }
      } else if (sameOrigin) {
        out.addAll(staticHeaders);
      } else {
        // 跨域重定向时严格剥离敏感鉴权头
        for (final MapEntry<String, String> entry in staticHeaders.entries) {
          if (!_isSensitiveHeader(entry.key)) {
            out[entry.key] = entry.value;
          }
        }
      }
    }

    final PdfImageHeaderProvider? provider = headerProvider;
    if (provider != null) {
      final Map<String, String>? dynamicHeaders = await provider(currentUri);
      if (dynamicHeaders != null && dynamicHeaders.isNotEmpty) {
        if (allowedHeaderOrigins == null || allowedStaticOrigin) {
          out.addAll(dynamicHeaders);
        } else {
          for (final MapEntry<String, String> entry in dynamicHeaders.entries) {
            if (!_isSensitiveHeader(entry.key)) {
              out[entry.key] = entry.value;
            }
          }
        }
      }
    }

    return out;
  }

  bool _isAllowedHeaderOrigin(Uri uri) {
    final Set<String>? allowed = allowedHeaderOrigins;
    if (allowed == null) return true;
    return allowed.contains(_canonicalOrigin(uri));
  }

  static bool _isSameOrigin(Uri a, Uri b) {
    return _canonicalOrigin(a) == _canonicalOrigin(b);
  }

  static String _canonicalOrigin(Uri uri) {
    final String scheme = uri.scheme.toLowerCase();
    final String host = uri.host.toLowerCase();
    final int port = uri.hasPort
        ? uri.port
        : (scheme == 'https' ? 443 : (scheme == 'http' ? 80 : 0));
    if (_isDefaultPort(scheme, port) || port == 0) {
      return '$scheme://$host';
    }
    return '$scheme://$host:$port';
  }

  static bool _isDefaultPort(String scheme, int port) {
    final String lower = scheme.toLowerCase();
    return (lower == 'https' && port == 443) || (lower == 'http' && port == 80);
  }

  static Set<String>? _normalizeAllowedOrigins(Iterable<String>? origins) {
    if (origins == null) return null;
    final Set<String> normalized = <String>{};
    for (final String raw in origins) {
      final String trimmed = raw.trim();
      if (trimmed.isEmpty) continue;
      final Uri? uri = Uri.tryParse(trimmed);
      if (uri != null &&
          (uri.scheme == 'http' || uri.scheme == 'https') &&
          uri.host.isNotEmpty) {
        normalized.add(_canonicalOrigin(uri));
      }
    }
    return normalized.isEmpty ? null : Set<String>.unmodifiable(normalized);
  }

  static bool _isSensitiveHeader(String name) {
    final String lower = name.trim().toLowerCase();
    if (_sensitiveHeaderNames.contains(lower)) return true;
    return lower.contains('authorization') ||
        lower.contains('cookie') ||
        lower.endsWith('-token') ||
        lower.endsWith('-api-key') ||
        lower.endsWith('-secret');
  }

  static bool _isAllowedImageContentType(String? contentType) {
    if (contentType == null || contentType.trim().isEmpty) {
      return true;
    }
    final String mediaType = contentType.split(';').first.trim().toLowerCase();
    if (mediaType.isEmpty) return true;
    if (mediaType == 'image/heic' ||
        mediaType == 'image/heif' ||
        mediaType == 'image/heic-sequence' ||
        mediaType == 'image/heif-sequence' ||
        mediaType == 'image/avif') {
      return false;
    }
    if (mediaType.startsWith('image/')) {
      return true;
    }
    return mediaType == 'application/octet-stream' ||
        mediaType == 'binary/octet-stream' ||
        mediaType == 'application/xml' ||
        mediaType == 'text/xml';
  }

  /// 纯 Dart 检测主机是否为私网、回环、链路本地、云元数据或本地域名（零 `dart:io`，Web/Wasm 兼容）。
  @visibleForTesting
  static bool isPrivateNetworkHost(String rawHost) {
    String host = rawHost.trim().toLowerCase();
    if (host.isEmpty) return true;
    if (host.startsWith('[') && host.endsWith(']')) {
      host = host.substring(1, host.length - 1);
    }
    if (host.endsWith('.')) {
      host = host.substring(0, host.length - 1);
    }
    if (host == 'localhost' ||
        host.endsWith('.localhost') ||
        host.endsWith('.local') ||
        host.endsWith('.internal')) {
      return true;
    }

    // IPv4-mapped IPv6（如 ::ffff:127.0.0.1 或 ::ffff:7f00:1）
    if (host.startsWith('::ffff:')) {
      final String mapped = host.substring(7);
      if (mapped.contains('.')) {
        return isPrivateNetworkHost(mapped);
      }
      final List<String> hexParts = mapped.split(':');
      if (hexParts.length == 2) {
        final int? hi = int.tryParse(hexParts[0], radix: 16);
        final int? lo = int.tryParse(hexParts[1], radix: 16);
        if (hi != null && lo != null) {
          final int a = (hi >> 8) & 0xFF;
          final int b = hi & 0xFF;
          return _isPrivateIpv4Octets(a, b);
        }
      }
    }

    // IPv6 回环、未指定、ULA（fc00::/7）、链路本地（fe80::/10）
    if (host.contains(':')) {
      if (host == '::1' ||
          host == '::' ||
          host == '0:0:0:0:0:0:0:1' ||
          host == '0:0:0:0:0:0:0:0') {
        return true;
      }
      final String firstGroup = host.split(':').first;
      final int? firstVal = int.tryParse(firstGroup, radix: 16);
      if (firstVal != null) {
        if ((firstVal & 0xFE00) == 0xFC00) return true; // fc00::/7 (ULA)
        if ((firstVal & 0xFFC0) == 0xFE80) return true; // fe80::/10 (link-local)
      }
      return false;
    }

    // 单整数/十六进制 IPv4 绕过形式（如 2130706433 / 0x7f000001）
    final int? singleInt = _parseIpInt(host);
    if (singleInt != null && singleInt >= 0 && singleInt <= 0xFFFFFFFF) {
      final int a = (singleInt >> 24) & 0xFF;
      final int b = (singleInt >> 16) & 0xFF;
      return _isPrivateIpv4Octets(a, b);
    }

    // 标准点分 IPv4（支持十进制/八进制/十六进制段解析防绕过）
    final List<String> parts = host.split('.');
    if (parts.length == 4) {
      final List<int?> octets = parts.map(_parseIpInt).toList();
      if (octets.every((int? o) => o != null && o >= 0 && o <= 255)) {
        return _isPrivateIpv4Octets(octets[0]!, octets[1]!);
      }
    }

    return false;
  }

  static int? _parseIpInt(String token) {
    if (token.isEmpty) return null;
    if (token.startsWith('0x') || token.startsWith('0X')) {
      return int.tryParse(token.substring(2), radix: 16);
    }
    if (token.length > 1 && token.startsWith('0') && RegExp(r'^[0-7]+$').hasMatch(token)) {
      return int.tryParse(token, radix: 8);
    }
    if (RegExp(r'^\d+$').hasMatch(token)) {
      return int.tryParse(token);
    }
    return null;
  }

  static bool _isPrivateIpv4Octets(int a, int b) {
    if (a == 0) return true; // 0.0.0.0/8
    if (a == 10) return true; // 10.0.0.0/8
    if (a == 127) return true; // 127.0.0.0/8 (loopback)
    if (a == 169 && b == 254) return true; // 169.254.0.0/16 (link-local / cloud metadata)
    if (a == 172 && b >= 16 && b <= 31) return true; // 172.16.0.0/12
    if (a == 192 && b == 168) return true; // 192.168.0.0/16
    if (a == 100 && b >= 64 && b <= 127) return true; // 100.64.0.0/10 (CGNAT / Tailscale)
    return false;
  }

  Future<T> _withPermit<T>(Future<T> Function() action) async {
    if (_activeRequests >= maxConcurrency) {
      final Completer<void> completer = Completer<void>();
      _waitQueue.addLast(completer);
      await completer.future;
    }

    _activeRequests++;
    try {
      return await action();
    } finally {
      _activeRequests--;
      if (_waitQueue.isNotEmpty) {
        _waitQueue.removeFirst().complete();
      }
    }
  }
}

/// 绘制期异常安全保护包装器：若底层图片或 SVG 在 layout/paint 阶段抛出解码异常，
/// 自动安全降级为 [fallback]，杜绝单张畸形图击垮整份 PDF。
class _SafeImageWidget extends pw.Widget {
  _SafeImageWidget({
    required this.child,
    required this.fallback,
  });

  final pw.Widget child;
  final pw.Widget fallback;
  bool _failed = false;

  @override
  void layout(
    pw.Context context,
    pw.BoxConstraints constraints, {
    bool parentUsesSize = false,
  }) {
    try {
      child.layout(context, constraints, parentUsesSize: parentUsesSize);
      box = child.box ?? PdfRect.zero;
    } catch (_) {
      _failed = true;
      fallback.layout(context, constraints, parentUsesSize: parentUsesSize);
      box = fallback.box ?? PdfRect.zero;
    }
  }

  @override
  void paint(pw.Context context) {
    super.paint(context);
    final PdfRect selfBox = box ?? PdfRect.zero;
    if (!_failed) {
      try {
        child.box = selfBox;
        child.paint(context);
        return;
      } catch (_) {
        _failed = true;
      }
    }
    try {
      fallback.layout(
        context,
        pw.BoxConstraints(
          maxWidth: selfBox.width > 0 ? selfBox.width : double.infinity,
          maxHeight: selfBox.height > 0 ? selfBox.height : double.infinity,
        ),
        parentUsesSize: true,
      );
      fallback.box = selfBox;
      fallback.paint(context);
    } catch (_) {
      // 最终兜底：静默跳过，保障文档导出成功
    }
  }
}
