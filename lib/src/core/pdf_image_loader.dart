import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:developer' as dev;

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:pdf/widgets.dart' as pw;

/// 单次 PDF 构建作用域内的图片加载与缓存器。
///
/// 提供：
/// - 复用的作用域 [http.Client]（构建结束时由 [dispose] 统一释放）；
/// - 按 URL 去重的构建期字节缓存（含并发同源合并与失败结果缓存）；
/// - 有界并发预拉取（默认并发上限 5，避免多行失效链接串行触发超时）；
/// - 统一支持 `http(s)://`、`data:image/...` 与打包资源路径，以及 SVG/光栅图渲染。
class PDFImageLoader {
  /// 默认单次请求超时时间
  static const Duration defaultTimeout = Duration(seconds: 5);

  /// 默认最大并发请求数
  static const int defaultMaxConcurrency = 5;

  final http.Client _client;
  final bool _ownsClient;
  final Duration timeout;
  final int maxConcurrency;

  final Map<String, Future<Uint8List?>> _cache = <String, Future<Uint8List?>>{};
  final Queue<Completer<void>> _waitQueue = Queue<Completer<void>>();
  int _activeRequests = 0;
  bool _disposed = false;

  PDFImageLoader({
    http.Client? client,
    this.timeout = defaultTimeout,
    int maxConcurrency = defaultMaxConcurrency,
  }) : _client = client ?? http.Client(),
       _ownsClient = client == null,
       maxConcurrency = maxConcurrency.clamp(1, 16);

  /// 加载单个图片资源（同一构建周期内按规范化 URL 缓存结果）。
  Future<Uint8List?> load(String url) {
    final String normalized = url.trim();
    if (normalized.isEmpty) {
      return Future<Uint8List?>.value(null);
    }

    return _cache.putIfAbsent(normalized, () => _loadUncached(normalized));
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
    if (uniqueUrls.isEmpty) {
      return;
    }

    await Future.wait<Uint8List?>(uniqueUrls.map(load));
  }

  /// 释放内部持有的 [http.Client]（外部注入的 client 不由此处关闭）。
  void dispose() {
    if (_disposed) {
      return;
    }
    _disposed = true;
    if (_ownsClient) {
      _client.close();
    }
  }

  /// 判断图片字节或来源是否为 SVG。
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

    final String head = utf8
        .decode(bytes.take(256).toList(), allowMalformed: true)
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
  }) {
    if (isSvg(url, bytes)) {
      return pw.SvgImage(
        svg: utf8.decode(bytes, allowMalformed: true),
        fit: fit,
      );
    }
    return pw.Image(pw.MemoryImage(bytes), fit: fit);
  }

  Future<Uint8List?> _loadUncached(String url) async {
    final String lower = url.toLowerCase();

    // 1. Data URI（离线直接解码，无需网络请求；兼容标准 RFC 2397 与常见 ;utf8, 写法）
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
        if (_disposed) {
          return null;
        }
        try {
          final http.Response response = await _client
              .get(uri)
              .timeout(timeout);
          if (response.statusCode == 200 && response.bodyBytes.isNotEmpty) {
            return response.bodyBytes;
          }
          dev.log('图片加载失败: $url - HTTP ${response.statusCode}', level: 900);
        } catch (e) {
          dev.log('图片加载失败: $url - $e', level: 900);
        }
        return null;
      });
    }

    // 3. Flutter 打包资源路径（如 assets/... 或 packages/...）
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
