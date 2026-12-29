import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:developer' as dev;
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:pdf/widgets.dart' as pw;

import '../ir/print_cell.dart';

/// 单次或跨次 PDF 构建作用域内的图片加载与缓存器。
///
/// 完整保留并升级核心能力：
/// - 复用的作用域 [http.Client]（构建结束时由 [dispose] 统一释放，外部注入的 client 不会误关）；
/// - 按 URL 去重的字节缓存（并发同源合并、失败负缓存、按总字节上限 [maxTotalCacheBytes] LRU 淘汰）；
/// - 单图字节上限保护 [maxImageBytes]（`Content-Length` 与流式分片双重截断防 OOM）；
/// - 鉴权自定义请求头 [headers] 与图片预处理钩子 [imagePreprocessor]；
/// - 有界并发预拉取（[maxConcurrency]，避免大量失效外链串行阻塞）；
/// - 零拷贝 `Uint8List.sublistView` SVG 检测；100% Wasm/Web 兼容（零 `dart:io`）。
class PdfImageLoader {
  /// 默认单次请求超时时间。
  static const Duration defaultTimeout = Duration(seconds: 5);

  /// 默认最大并发请求数。
  static const int defaultMaxConcurrency = 5;

  /// 默认单张图片最大允许字节数（10 MB）。
  static const int defaultMaxImageBytes = 10 * 1024 * 1024;

  /// 默认缓存总字节数上限（50 MB）。
  static const int defaultMaxTotalCacheBytes = 50 * 1024 * 1024;

  final http.Client _client;
  final bool _ownsClient;
  final Duration timeout;
  final int maxConcurrency;

  /// 单张图片允许的最大字节数（超限拒绝加载，防 OOM）。
  final int maxImageBytes;

  /// 缓存字节总上限（超限按 LRU 淘汰最久未使用的非空缓存条目）。
  final int maxTotalCacheBytes;

  /// 透传给网络图片请求的自定义请求头（用于鉴权附件等场景）。
  final Map<String, String>? headers;

  /// 可选图片预处理回调（如压缩、缩略图生成），在字节大小校验通过后执行。
  final FutureOr<Uint8List> Function(Uint8List bytes)? imagePreprocessor;

  final Map<String, Future<Uint8List?>> _inFlight =
      <String, Future<Uint8List?>>{};
  final LinkedHashMap<String, Uint8List?> _resolvedCache =
      LinkedHashMap<String, Uint8List?>();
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
    this.imagePreprocessor,
  }) : _client = client ?? http.Client(),
       _ownsClient = client == null,
       maxConcurrency = maxConcurrency.clamp(1, 16),
       headers = (headers == null || headers.isEmpty)
           ? null
           : Map<String, String>.unmodifiable(headers) {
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
  }

  /// 当前已缓存图片总字节数。
  int get cachedBytes => _totalCacheBytes;

  /// 当前已缓存条目数（含失败负缓存）。
  int get cacheEntryCount => _resolvedCache.length;

  /// 同步读取已缓存字节（用于预取完成后的纯同步布局阶段）。
  Uint8List? getCached(String url) {
    final String normalized = url.trim();
    if (normalized.isEmpty || !_resolvedCache.containsKey(normalized)) {
      return null;
    }
    final Uint8List? value = _resolvedCache.remove(normalized);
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
      final Uint8List? cached = _resolvedCache.remove(normalized);
      _resolvedCache[normalized] = cached;
      return Future<Uint8List?>.value(cached);
    }

    final Future<Uint8List?>? pending = _inFlight[normalized];
    if (pending != null) {
      return pending;
    }

    final Future<Uint8List?> future = _loadAndCache(normalized);
    _inFlight[normalized] = future;
    return future;
  }

  /// 并发预加载一批图片 URL（自动去重并受 [maxConcurrency] 限制）。
  Future<void> prefetch(Iterable<String> urls) async {
    final Set<String> uniqueUrls = <String>{};
    for (final String url in urls) {
      final String normalized = url.trim();
      if (normalized.isNotEmpty) {
        uniqueUrls.add(normalized);
      }
    }
    if (uniqueUrls.isEmpty) return;
    await Future.wait<Uint8List?>(uniqueUrls.map(load));
  }

  /// 清空当前已缓存的图片字节数据。
  void clearCache() {
    _resolvedCache.clear();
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

  /// 根据字节内容构建 SVG 或光栅图片组件。
  static pw.Widget buildImageWidget(
    String url,
    Uint8List bytes, {
    pw.BoxFit fit = pw.BoxFit.contain,
    double? width,
    double? height,
  }) {
    if (isSvg(url, bytes)) {
      return pw.SvgImage(
        svg: utf8.decode(bytes, allowMalformed: true),
        fit: fit,
        width: width,
        height: height,
      );
    }
    return pw.Image(
      pw.MemoryImage(bytes),
      fit: fit,
      width: width,
      height: height,
    );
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
        '图片超出单图字节上限(${rawBytes.length} > $maxImageBytes): $url',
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
      return processed;
    } catch (e) {
      dev.log('图片预处理失败: $url - $e', level: 900);
      return null;
    }
  }

  void _storeInCache(String key, Uint8List? value) {
    if (_disposed) return;

    if (_resolvedCache.containsKey(key)) {
      final Uint8List? old = _resolvedCache.remove(key);
      if (old != null) _totalCacheBytes -= old.length;
    }

    if (value == null) {
      _resolvedCache[key] = null;
      return;
    }

    if (value.length > maxTotalCacheBytes) {
      return;
    }

    while (_totalCacheBytes + value.length > maxTotalCacheBytes) {
      String? evictKey;
      for (final MapEntry<String, Uint8List?> entry in _resolvedCache.entries) {
        if (entry.value != null) {
          evictKey = entry.key;
          break;
        }
      }
      if (evictKey == null) break;
      final Uint8List? evicted = _resolvedCache.remove(evictKey);
      if (evicted != null) {
        _totalCacheBytes -= evicted.length;
      }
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
      return _withPermit(() async {
        if (_disposed) return null;
        try {
          return await _fetchHttpBytes(uri);
        } catch (e) {
          dev.log('图片加载失败: $url - $e', level: 900);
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
        dev.log('本地资源图片加载失败: $url - $e', level: 900);
      }
      return null;
    }

    dev.log('不支持的图片来源格式: $url', level: 900);
    return null;
  }

  Future<Uint8List?> _fetchHttpBytes(Uri uri) async {
    final Stopwatch stopwatch = Stopwatch()..start();
    final http.Request request = http.Request('GET', uri);
    final Map<String, String>? requestHeaders = headers;
    if (requestHeaders != null) {
      request.headers.addAll(requestHeaders);
    }

    final http.StreamedResponse response = await _client
        .send(request)
        .timeout(timeout);
    if (response.statusCode != 200) {
      await response.stream.listen(null).cancel();
      dev.log('图片加载失败: $uri - HTTP ${response.statusCode}', level: 900);
      return null;
    }

    final int? contentLength = response.contentLength;
    if (contentLength != null && contentLength > maxImageBytes) {
      await response.stream.listen(null).cancel();
      dev.log(
        '图片超出单图字节上限($contentLength > $maxImageBytes): $uri',
        level: 900,
      );
      return null;
    }

    final BytesBuilder builder = BytesBuilder(copy: false);
    final Completer<Uint8List?> completer = Completer<Uint8List?>();
    late final StreamSubscription<List<int>> subscription;
    subscription = response.stream.listen(
      (List<int> chunk) {
        if (builder.length + chunk.length > maxImageBytes) {
          unawaited(subscription.cancel());
          if (!completer.isCompleted) {
            dev.log('图片流超出单图字节上限(> $maxImageBytes): $uri', level: 900);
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
