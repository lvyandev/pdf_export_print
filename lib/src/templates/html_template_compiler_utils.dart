part of 'html_template_compiler.dart';

extension _HtmlTemplateCompilerUtils on HtmlTemplateCompiler {
  static final RegExp _controlCharsPattern = RegExp(r'[\x00-\x1F\x7F]+');
  static final RegExp _uriSchemePattern = RegExp(r'^[a-z][a-z0-9+.-]*:');

  List<PrintImageSource> _parseImageValueList(
    String rawValue, {
    String? baseUrl,
    double? width,
    double? height,
  }) {
    if (rawValue.trim().isEmpty) return const <PrintImageSource>[];
    final List<PrintImageSource> images = <PrintImageSource>[];

    void addUrl(String rawUrl, {String? name}) {
      final String sanitized = _sanitizeImageUrl(rawUrl);
      if (sanitized.isEmpty || !_isAllowedImageSrc(sanitized)) return;
      final String? resolvedUrl = _resolveUrl(sanitized, baseUrl);
      if (resolvedUrl == null || resolvedUrl.isEmpty) return;
      images.add(
        PrintImageSource.url(
          resolvedUrl,
          name: name,
          width: width,
          height: height,
        ),
      );
    }

    final String trimmed = rawValue.trim();
    if (trimmed.startsWith('[')) {
      Object? decoded;
      try {
        decoded = jsonDecode(trimmed);
      } catch (_) {
        try {
          decoded = jsonDecode(trimmed.replaceAll(_controlCharsPattern, ''));
        } catch (_) {
          decoded = null;
        }
      }
      if (decoded is List) {
        for (final Object? item in decoded) {
          if (item is Map) {
            final String? url =
                (item['url'] ?? item['fileUrl'] ?? item['src'])?.toString();
            if (url != null) {
              addUrl(
                url,
                name: (item['name'] ?? item['fileName'])?.toString(),
              );
            }
          } else if (item is String) {
            addUrl(item);
          }
        }
        return images;
      }
      // 兼容含未转义双引号的内联 SVG Data URI JSON 片段（如 [{"url":"data:image/svg+xml;utf8,<svg ...>"}]）
      final Iterable<RegExpMatch> inlineSvgs = RegExp(
        r'data:image/svg\+xml[^}\]]*?</svg>',
        caseSensitive: false,
      ).allMatches(trimmed);
      for (final RegExpMatch m in inlineSvgs) {
        addUrl(m.group(0)!);
      }
      if (images.isNotEmpty) {
        return images;
      }
    }
    addUrl(trimmed);
    return images;
  }

  PrintImageSource? _parseImgElement(
    dom.Element img,
    HtmlTemplateCompileContext context,
  ) {
    final String? rawSrc = img.attributes['src'];
    if (rawSrc == null) return null;
    final String sanitized = _sanitizeImageUrl(rawSrc);
    if (sanitized.isEmpty || !_isAllowedImageSrc(sanitized)) return null;
    final String? resolved = _resolveUrl(sanitized, context.baseUrl);
    if (resolved == null || resolved.isEmpty) return null;

    final Map<String, String> st = _parseInlineStyle(img.attributes['style']);
    final double? width = _parseCssSizePt(st['width'] ?? img.attributes['width']);
    final double? height =
        _parseCssSizePt(st['height'] ?? img.attributes['height']);
    return PrintImageSource.url(
      resolved,
      width: width,
      height: height,
      altText: img.attributes['alt'],
    );
  }

  /// 剥离 ASCII 控制字符（如 `\r`/`\n`/`\t`/`\0`）并修剪首尾空白，保留 Data URI 内容中的合法空格。
  String _sanitizeImageUrl(String rawSrc) {
    return rawSrc.replaceAll(_controlCharsPattern, '').trim();
  }

  bool _isAllowedImageSrc(String sanitizedSrc) {
    final String cleaned =
        sanitizedSrc.replaceAll(RegExp(r'\s+'), '').toLowerCase();
    if (cleaned.isEmpty) return false;
    if (cleaned.startsWith('//')) {
      // 阻断协议相对 URL（防止跨源劫持）
      return false;
    }
    if (cleaned.startsWith('http://') ||
        cleaned.startsWith('https://') ||
        cleaned.startsWith('data:image/') ||
        cleaned.startsWith('assets/') ||
        cleaned.startsWith('packages/')) {
      return true;
    }
    if (cleaned.startsWith('javascript:') ||
        cleaned.startsWith('vbscript:') ||
        cleaned.startsWith('file:') ||
        cleaned.startsWith('data:')) {
      return false;
    }
    // 阻断其他未知显式 URI scheme（遵循 RFC 3986），允许相对路径
    if (_uriSchemePattern.hasMatch(cleaned)) {
      return false;
    }
    return true;
  }

  String? _resolveUrl(String sanitizedUrl, String? baseUrl) {
    final String lower = sanitizedUrl.toLowerCase();
    if (lower.startsWith('http://') ||
        lower.startsWith('https://') ||
        lower.startsWith('data:image/') ||
        lower.startsWith('assets/') ||
        lower.startsWith('packages/')) {
      return sanitizedUrl;
    }
    if (baseUrl == null) return sanitizedUrl;
    final String cleanBase = _sanitizeImageUrl(baseUrl);
    if (cleanBase.isEmpty) return sanitizedUrl;

    final Uri? baseUri = Uri.tryParse(cleanBase);
    if (baseUri == null ||
        (baseUri.scheme != 'http' && baseUri.scheme != 'https') ||
        baseUri.host.isEmpty) {
      return sanitizedUrl;
    }
    try {
      final Uri resolved = baseUri.resolve(sanitizedUrl);
      if (resolved.scheme != 'http' && resolved.scheme != 'https') {
        return null;
      }
      return resolved.toString();
    } catch (_) {
      try {
        final String encoded = Uri.encodeFull(sanitizedUrl);
        final String safeRelative = encoded.startsWith('/') ? encoded : './$encoded';
        final Uri resolved = baseUri.resolve(safeRelative);
        if (resolved.scheme != 'http' && resolved.scheme != 'https') {
          return null;
        }
        return resolved.toString();
      } catch (_) {
        return null;
      }
    }
  }

  Map<String, String> _parseInlineStyle(String? styleAttr) {
    final Map<String, String> map = <String, String>{};
    if (styleAttr == null || styleAttr.trim().isEmpty) return map;
    for (final String part in styleAttr.split(';')) {
      final int colon = part.indexOf(':');
      if (colon <= 0) continue;
      final String k = part.substring(0, colon).trim().toLowerCase();
      final String v = part.substring(colon + 1).trim();
      if (k.isNotEmpty && v.isNotEmpty) {
        map[k] = v;
      }
    }
    return map;
  }

  PrintTextAlignment _parseAlignment(
    dom.Element el,
    Map<String, String> style, {
    PrintTextAlignment fallback = PrintTextAlignment.left,
  }) {
    final String raw =
        (style['text-align'] ?? el.attributes['align'] ?? '').toLowerCase();
    if (raw.contains('center')) return PrintTextAlignment.center;
    if (raw.contains('right')) return PrintTextAlignment.right;
    if (raw.contains('left')) return PrintTextAlignment.left;
    return fallback;
  }

  PrintVerticalAlignment _parseVerticalAlignment(String? raw) {
    final String lower = (raw ?? '').toLowerCase();
    if (lower.contains('top')) return PrintVerticalAlignment.top;
    if (lower.contains('bottom')) return PrintVerticalAlignment.bottom;
    return PrintVerticalAlignment.middle;
  }

  bool _isBoldStyle(Map<String, String> st) {
    final String? w = st['font-weight']?.toLowerCase();
    if (w == null) return false;
    if (w.contains('bold')) return true;
    final int? numWeight = int.tryParse(w);
    return numWeight != null && numWeight >= 600;
  }

  bool _isItalicStyle(Map<String, String> st) =>
      st['font-style']?.toLowerCase().contains('italic') == true;

  bool _isUnderlineStyle(Map<String, String> st) =>
      st['text-decoration']?.toLowerCase().contains('underline') == true;

  bool _isLineThroughStyle(Map<String, String> st) =>
      st['text-decoration']?.toLowerCase().contains('line-through') == true;

  double? _parseColumnWeightHint(String? raw) {
    if (raw == null) return null;
    final String cleaned = raw.trim().toLowerCase();
    if (cleaned.endsWith('%')) {
      return double.tryParse(cleaned.substring(0, cleaned.length - 1).trim());
    }
    if (cleaned.endsWith('px')) {
      final double? px = double.tryParse(
        cleaned.substring(0, cleaned.length - 2).trim(),
      );
      return px != null ? px / 8.0 : null;
    }
    return double.tryParse(cleaned);
  }

  double? _parseCssSizePt(String? raw) {
    if (raw == null) return null;
    final String cleaned = raw.trim().toLowerCase();
    if (cleaned.endsWith('pt')) {
      return double.tryParse(cleaned.substring(0, cleaned.length - 2).trim());
    }
    if (cleaned.endsWith('px')) {
      final double? px = double.tryParse(
        cleaned.substring(0, cleaned.length - 2).trim(),
      );
      return px != null ? px * 0.75 : null;
    }
    return double.tryParse(cleaned);
  }

  double? _extractAttrDouble(String attrs, String name) {
    final RegExpMatch? match = RegExp(
      '$name\\s*=\\s*["\']?([\\d.]+)',
      caseSensitive: false,
    ).firstMatch(attrs);
    if (match == null) return null;
    return double.tryParse(match.group(1)!);
  }

  String? _stripQuotes(String? raw) {
    if (raw == null) return null;
    String s = raw.trim();
    if ((s.startsWith('"') && s.endsWith('"')) ||
        (s.startsWith("'") && s.endsWith("'"))) {
      if (s.length >= 2) {
        s = s.substring(1, s.length - 1);
      }
    } else if (s.startsWith('&quot;') && s.endsWith('&quot;') && s.length >= 12) {
      s = s.substring(6, s.length - 6);
    } else if (s.startsWith('&#39;') && s.endsWith('&#39;') && s.length >= 10) {
      s = s.substring(5, s.length - 5);
    }
    return s;
  }

  String _escapeHtmlText(String text) {
    return text
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&#39;');
  }
}
