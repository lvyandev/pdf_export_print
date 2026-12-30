/// 文本水平对齐方式（与 Flutter / PDF 解耦）。
enum PrintTextAlignment {
  left,
  center,
  right,
}

/// 垂直对齐方式。
enum PrintVerticalAlignment {
  top,
  middle,
  bottom,
}

/// 每页固定页眉或页脚槽位配置。
///
/// 文本模板支持变量替换：`{page}`、`{pages}`、`{title}`、`{userName}`、`{printTime}`
/// 以及 [PrintPageChrome.variables] 中注入的任意自定义变量。
class PrintHeaderFooterSlot {
  const PrintHeaderFooterSlot({
    this.left,
    this.center,
    this.right,
    this.showDivider = true,
    this.fontSize,
    this.colorHex,
  });

  final String? left;
  final String? center;
  final String? right;
  final bool showDivider;
  final double? fontSize;
  final String? colorHex;

  bool get isEmpty =>
      (left == null || left!.trim().isEmpty) &&
      (center == null || center!.trim().isEmpty) &&
      (right == null || right!.trim().isEmpty);

  /// 替换模板字符串中的占位变量。
  static String resolveTemplate(
    String template, {
    required int pageNumber,
    required int pagesCount,
    Map<String, String> variables = const <String, String>{},
  }) {
    String result = template
        .replaceAll('{page}', '$pageNumber')
        .replaceAll('{pages}', '$pagesCount');
    for (final MapEntry<String, String> entry in variables.entries) {
      result = result.replaceAll('{${entry.key}}', entry.value);
    }
    return result;
  }

  PrintHeaderFooterSlot copyWith({
    String? left,
    String? center,
    String? right,
    bool? showDivider,
    double? fontSize,
    String? colorHex,
  }) {
    return PrintHeaderFooterSlot(
      left: left ?? this.left,
      center: center ?? this.center,
      right: right ?? this.right,
      showDivider: showDivider ?? this.showDivider,
      fontSize: fontSize ?? this.fontSize,
      colorHex: colorHex ?? this.colorHex,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    if (left != null) 'left': left,
    if (center != null) 'center': center,
    if (right != null) 'right': right,
    'showDivider': showDivider,
    if (fontSize != null) 'fontSize': fontSize,
    if (colorHex != null) 'colorHex': colorHex,
  };

  factory PrintHeaderFooterSlot.fromJson(Map<String, dynamic> json) {
    return PrintHeaderFooterSlot(
      left: json['left']?.toString(),
      center: json['center']?.toString(),
      right: json['right']?.toString(),
      showDivider: json['showDivider'] as bool? ?? true,
      fontSize: (json['fontSize'] as num?)?.toDouble(),
      colorHex: json['colorHex']?.toString(),
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is PrintHeaderFooterSlot &&
            other.left == left &&
            other.center == center &&
            other.right == right &&
            other.showDivider == showDivider &&
            other.fontSize == fontSize &&
            other.colorHex == colorHex);
  }

  @override
  int get hashCode =>
      Object.hash(left, center, right, showDivider, fontSize, colorHex);
}

/// 铺底水印配置（支持斜向平铺多行文本及 `{userName}`/`{printTime}` 变量替换）。
class PrintWatermarkConfig {
  const PrintWatermarkConfig({
    this.enabled = false,
    this.text = '',
    this.secondaryText,
    this.angleDegrees = -28.0,
    this.opacity = 0.12,
    this.fontSize = 20.0,
    this.horizontalGap = 170.0,
    this.verticalGap = 115.0,
    this.colorHex = '#64748B',
    this.tiled = true,
  });

  final bool enabled;

  /// 主水印文本（支持 `{userName}`、`{printTime}`、`{title}` 等变量）。
  final String text;

  /// 可选第二行水印文本（如 `{printTime}`）。
  final String? secondaryText;

  /// 旋转角度（度，默认 -28°）。
  final double angleDegrees;

  /// 不透明度（0.02 ~ 0.6）。
  final double opacity;

  final double fontSize;
  final double horizontalGap;
  final double verticalGap;
  final String colorHex;

  /// `true` 表示全页平铺，`false` 表示居中单条水印。
  final bool tiled;

  bool get isActive =>
      enabled &&
      (text.trim().isNotEmpty ||
          (secondaryText != null && secondaryText!.trim().isNotEmpty));

  /// 解析变量后的水印行列表。
  List<String> resolveLines(Map<String, String> variables) {
    String replaceVars(String input) {
      String out = input;
      for (final MapEntry<String, String> entry in variables.entries) {
        out = out.replaceAll('{${entry.key}}', entry.value);
      }
      return out.trim();
    }

    final List<String> lines = <String>[];
    final String primary = replaceVars(text);
    if (primary.isNotEmpty) {
      lines.add(primary);
    }
    if (secondaryText != null && secondaryText!.trim().isNotEmpty) {
      final String secondary = replaceVars(secondaryText!);
      if (secondary.isNotEmpty) {
        lines.add(secondary);
      }
    }
    return lines;
  }

  PrintWatermarkConfig copyWith({
    bool? enabled,
    String? text,
    String? secondaryText,
    double? angleDegrees,
    double? opacity,
    double? fontSize,
    double? horizontalGap,
    double? verticalGap,
    String? colorHex,
    bool? tiled,
  }) {
    return PrintWatermarkConfig(
      enabled: enabled ?? this.enabled,
      text: text ?? this.text,
      secondaryText: secondaryText ?? this.secondaryText,
      angleDegrees: angleDegrees ?? this.angleDegrees,
      opacity: opacity ?? this.opacity,
      fontSize: fontSize ?? this.fontSize,
      horizontalGap: horizontalGap ?? this.horizontalGap,
      verticalGap: verticalGap ?? this.verticalGap,
      colorHex: colorHex ?? this.colorHex,
      tiled: tiled ?? this.tiled,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'enabled': enabled,
    'text': text,
    if (secondaryText != null) 'secondaryText': secondaryText,
    'angleDegrees': angleDegrees,
    'opacity': opacity,
    'fontSize': fontSize,
    'horizontalGap': horizontalGap,
    'verticalGap': verticalGap,
    'colorHex': colorHex,
    'tiled': tiled,
  };

  factory PrintWatermarkConfig.fromJson(Map<String, dynamic> json) {
    return PrintWatermarkConfig(
      enabled: json['enabled'] as bool? ?? false,
      text: json['text']?.toString() ?? '',
      secondaryText: json['secondaryText']?.toString(),
      angleDegrees: (json['angleDegrees'] as num?)?.toDouble() ?? -28.0,
      opacity: ((json['opacity'] as num?)?.toDouble() ?? 0.12).clamp(0.02, 0.6),
      fontSize: ((json['fontSize'] as num?)?.toDouble() ?? 20.0).clamp(
        8.0,
        72.0,
      ),
      horizontalGap: ((json['horizontalGap'] as num?)?.toDouble() ?? 170.0)
          .clamp(60.0, 500.0),
      verticalGap: ((json['verticalGap'] as num?)?.toDouble() ?? 115.0).clamp(
        40.0,
        400.0,
      ),
      colorHex: json['colorHex']?.toString() ?? '#64748B',
      tiled: json['tiled'] as bool? ?? true,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is PrintWatermarkConfig &&
            other.enabled == enabled &&
            other.text == text &&
            other.secondaryText == secondaryText &&
            other.angleDegrees == angleDegrees &&
            other.opacity == opacity &&
            other.fontSize == fontSize &&
            other.horizontalGap == horizontalGap &&
            other.verticalGap == verticalGap &&
            other.colorHex == colorHex &&
            other.tiled == tiled);
  }

  @override
  int get hashCode => Object.hash(
    enabled,
    text,
    secondaryText,
    angleDegrees,
    opacity,
    fontSize,
    horizontalGap,
    verticalGap,
    colorHex,
    tiled,
  );
}

/// 每页公共页眉、页脚、真页码与铺底水印配置。
class PrintPageChrome {
  const PrintPageChrome({
    this.header,
    this.footer,
    this.showContinuationHeader = true,
    this.showPageNumbers = true,
    this.pageNumberTemplate = '第 {page} / {pages} 页',
    this.pageNumberAlignment = PrintTextAlignment.right,
    this.watermark,
    this.variables = const <String, String>{},
  });

  final PrintHeaderFooterSlot? header;
  final PrintHeaderFooterSlot? footer;

  /// 当未指定自定义 [header] 且文档跨多页时，是否在第 2 页及之后顶部自动渲染精简续页页眉（单据标题 + 单据编号）。
  final bool showContinuationHeader;

  /// 是否在页脚自动展示真页码（若 [footer] 未显式占用对应槽位则自动注入）。
  final bool showPageNumbers;

  final String pageNumberTemplate;
  final PrintTextAlignment pageNumberAlignment;
  final PrintWatermarkConfig? watermark;

  /// 供页眉/页脚/水印模板替换的上下文字典，例如 `{'userName': '张三', 'printTime': '2026-12-29 10:00'}`。
  final Map<String, String> variables;

  PrintPageChrome copyWith({
    PrintHeaderFooterSlot? header,
    bool clearHeader = false,
    PrintHeaderFooterSlot? footer,
    bool clearFooter = false,
    bool? showContinuationHeader,
    bool? showPageNumbers,
    String? pageNumberTemplate,
    PrintTextAlignment? pageNumberAlignment,
    PrintWatermarkConfig? watermark,
    bool clearWatermark = false,
    Map<String, String>? variables,
  }) {
    return PrintPageChrome(
      header: clearHeader ? null : (header ?? this.header),
      footer: clearFooter ? null : (footer ?? this.footer),
      showContinuationHeader:
          showContinuationHeader ?? this.showContinuationHeader,
      showPageNumbers: showPageNumbers ?? this.showPageNumbers,
      pageNumberTemplate: pageNumberTemplate ?? this.pageNumberTemplate,
      pageNumberAlignment: pageNumberAlignment ?? this.pageNumberAlignment,
      watermark: clearWatermark ? null : (watermark ?? this.watermark),
      variables: variables ?? this.variables,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    if (header != null) 'header': header!.toJson(),
    if (footer != null) 'footer': footer!.toJson(),
    'showContinuationHeader': showContinuationHeader,
    'showPageNumbers': showPageNumbers,
    'pageNumberTemplate': pageNumberTemplate,
    'pageNumberAlignment': pageNumberAlignment.name,
    if (watermark != null) 'watermark': watermark!.toJson(),
    if (variables.isNotEmpty) 'variables': variables,
  };

  factory PrintPageChrome.fromJson(Map<String, dynamic> json) {
    final Object? rawHeader = json['header'];
    final Object? rawFooter = json['footer'];
    final Object? rawWatermark = json['watermark'];
    final Object? rawVars = json['variables'];
    final Map<String, String> vars = <String, String>{};
    if (rawVars is Map) {
      for (final MapEntry<Object?, Object?> entry in rawVars.entries) {
        if (entry.key != null && entry.value != null) {
          vars[entry.key.toString()] = entry.value.toString();
        }
      }
    }
    return PrintPageChrome(
      header: rawHeader is Map<String, dynamic>
          ? PrintHeaderFooterSlot.fromJson(rawHeader)
          : null,
      footer: rawFooter is Map<String, dynamic>
          ? PrintHeaderFooterSlot.fromJson(rawFooter)
          : null,
      showContinuationHeader: json['showContinuationHeader'] as bool? ?? true,
      showPageNumbers: json['showPageNumbers'] as bool? ?? true,
      pageNumberTemplate:
          json['pageNumberTemplate']?.toString() ?? '第 {page} / {pages} 页',
      pageNumberAlignment: PrintTextAlignment.values.firstWhere(
        (PrintTextAlignment e) => e.name == json['pageNumberAlignment'],
        orElse: () => PrintTextAlignment.right,
      ),
      watermark: rawWatermark is Map<String, dynamic>
          ? PrintWatermarkConfig.fromJson(rawWatermark)
          : null,
      variables: vars,
    );
  }
}
