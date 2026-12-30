import 'package:pdf/pdf.dart';

/// 标准纸张尺寸预设。
enum PrintPaperPreset {
  /// A4 (210 × 297 mm)
  a4,

  /// A5 (148 × 210 mm)
  a5,

  /// A3 (297 × 420 mm)
  a3,

  /// B5 (176 × 250 mm)
  b5,

  /// 自定义尺寸（毫米）
  custom,
}

/// 页面方向。
enum PrintOrientation {
  /// 纵向
  portrait,

  /// 横向
  landscape,
}

/// 全局字号档位。
enum PrintFontScale {
  /// 紧凑（0.88x，适合信息密集报表）
  compact,

  /// 标准（1.0x）
  standard,

  /// 舒适（1.15x，适合大字号/公文）
  comfortable,
}

extension PrintFontScaleExtension on PrintFontScale {
  /// 字号缩放倍率。
  double get multiplier => switch (this) {
    PrintFontScale.compact => 0.88,
    PrintFontScale.standard => 1.0,
    PrintFontScale.comfortable => 1.15,
  };
}

/// 四边距配置（单位：毫米 mm）。
class PrintPageMargins {
  const PrintPageMargins({
    this.topMm = 12,
    this.rightMm = 12,
    this.bottomMm = 12,
    this.leftMm = 12,
  });

  const PrintPageMargins.all(double mm)
    : topMm = mm,
      rightMm = mm,
      bottomMm = mm,
      leftMm = mm;

  const PrintPageMargins.symmetric({
    double horizontalMm = 12,
    double verticalMm = 12,
  }) : topMm = verticalMm,
       bottomMm = verticalMm,
       leftMm = horizontalMm,
       rightMm = horizontalMm;

  final double topMm;
  final double rightMm;
  final double bottomMm;
  final double leftMm;

  PrintPageMargins copyWith({
    double? topMm,
    double? rightMm,
    double? bottomMm,
    double? leftMm,
  }) {
    return PrintPageMargins(
      topMm: topMm ?? this.topMm,
      rightMm: rightMm ?? this.rightMm,
      bottomMm: bottomMm ?? this.bottomMm,
      leftMm: leftMm ?? this.leftMm,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'topMm': topMm,
    'rightMm': rightMm,
    'bottomMm': bottomMm,
    'leftMm': leftMm,
  };

  factory PrintPageMargins.fromJson(Map<String, dynamic> json) {
    double parse(Object? v, double fallback) {
      if (v is num) return v.toDouble().clamp(0.0, 100.0);
      if (v is String) {
        final double? parsed = double.tryParse(v.trim());
        if (parsed != null) return parsed.clamp(0.0, 100.0);
      }
      return fallback;
    }

    return PrintPageMargins(
      topMm: parse(json['topMm'] ?? json['mt'], 12),
      rightMm: parse(json['rightMm'] ?? json['mr'], 12),
      bottomMm: parse(json['bottomMm'] ?? json['mb'], 12),
      leftMm: parse(json['leftMm'] ?? json['ml'], 12),
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is PrintPageMargins &&
            other.topMm == topMm &&
            other.rightMm == rightMm &&
            other.bottomMm == bottomMm &&
            other.leftMm == leftMm);
  }

  @override
  int get hashCode => Object.hash(topMm, rightMm, bottomMm, leftMm);
}

/// PDF 页面排版设置（纸张、方向、边距、缩放、字号档位、最大页数保护）。
class PrintPageSetup {
  const PrintPageSetup({
    this.preset = PrintPaperPreset.a4,
    this.widthMm,
    this.heightMm,
    this.orientation = PrintOrientation.portrait,
    this.margins = const PrintPageMargins(),
    this.offsetXMm = 0.0,
    this.offsetYMm = 0.0,
    this.scale = 1.0,
    this.fontScale = PrintFontScale.standard,
    this.maxPages = 100,
  });

  const PrintPageSetup.a4({
    PrintOrientation orientation = PrintOrientation.portrait,
    PrintPageMargins margins = const PrintPageMargins(),
    double offsetXMm = 0.0,
    double offsetYMm = 0.0,
    double scale = 1.0,
    PrintFontScale fontScale = PrintFontScale.standard,
    int maxPages = 100,
  }) : this(
         preset: PrintPaperPreset.a4,
         orientation: orientation,
         margins: margins,
         offsetXMm: offsetXMm,
         offsetYMm: offsetYMm,
         scale: scale,
         fontScale: fontScale,
         maxPages: maxPages,
       );

  const PrintPageSetup.a5({
    PrintOrientation orientation = PrintOrientation.portrait,
    PrintPageMargins margins = const PrintPageMargins.all(10),
    double offsetXMm = 0.0,
    double offsetYMm = 0.0,
    double scale = 1.0,
    PrintFontScale fontScale = PrintFontScale.compact,
    int maxPages = 100,
  }) : this(
         preset: PrintPaperPreset.a5,
         orientation: orientation,
         margins: margins,
         offsetXMm: offsetXMm,
         offsetYMm: offsetYMm,
         scale: scale,
         fontScale: fontScale,
         maxPages: maxPages,
       );

  const PrintPageSetup.a3({
    PrintOrientation orientation = PrintOrientation.landscape,
    PrintPageMargins margins = const PrintPageMargins.all(14),
    double offsetXMm = 0.0,
    double offsetYMm = 0.0,
    double scale = 1.0,
    PrintFontScale fontScale = PrintFontScale.standard,
    int maxPages = 100,
  }) : this(
         preset: PrintPaperPreset.a3,
         orientation: orientation,
         margins: margins,
         offsetXMm: offsetXMm,
         offsetYMm: offsetYMm,
         scale: scale,
         fontScale: fontScale,
         maxPages: maxPages,
       );

  const PrintPageSetup.b5({
    PrintOrientation orientation = PrintOrientation.portrait,
    PrintPageMargins margins = const PrintPageMargins.all(10),
    double offsetXMm = 0.0,
    double offsetYMm = 0.0,
    double scale = 1.0,
    PrintFontScale fontScale = PrintFontScale.standard,
    int maxPages = 100,
  }) : this(
         preset: PrintPaperPreset.b5,
         orientation: orientation,
         margins: margins,
         offsetXMm: offsetXMm,
         offsetYMm: offsetYMm,
         scale: scale,
         fontScale: fontScale,
         maxPages: maxPages,
       );

  const PrintPageSetup.custom({
    required double widthMm,
    required double heightMm,
    PrintOrientation orientation = PrintOrientation.portrait,
    PrintPageMargins margins = const PrintPageMargins(),
    double offsetXMm = 0.0,
    double offsetYMm = 0.0,
    double scale = 1.0,
    PrintFontScale fontScale = PrintFontScale.standard,
    int maxPages = 100,
  }) : this(
         preset: PrintPaperPreset.custom,
         widthMm: widthMm,
         heightMm: heightMm,
         orientation: orientation,
         margins: margins,
         offsetXMm: offsetXMm,
         offsetYMm: offsetYMm,
         scale: scale,
         fontScale: fontScale,
         maxPages: maxPages,
       );

  final PrintPaperPreset preset;

  /// 自定义宽度（毫米），仅在 [preset] == [PrintPaperPreset.custom] 时生效。
  final double? widthMm;

  /// 自定义高度（毫米），仅在 [preset] == [PrintPaperPreset.custom] 时生效。
  final double? heightMm;

  final PrintOrientation orientation;
  final PrintPageMargins margins;

  /// 凭证套打水平毫米偏移（正值向右偏移，负值向左偏移）。
  final double offsetXMm;

  /// 凭证套打垂直毫米偏移（正值向下偏移，负值向上偏移）。
  final double offsetYMm;

  /// 内容缩放比例（0.5 ~ 2.0）。
  final double scale;

  final PrintFontScale fontScale;

  /// 单份文档最大分页数上限（防死循环）。
  final int maxPages;

  /// 基础纸张尺寸（纵向，毫米）。
  (double, double) get baseSizeMm => switch (preset) {
    PrintPaperPreset.a4 => (210.0, 297.0),
    PrintPaperPreset.a5 => (148.0, 210.0),
    PrintPaperPreset.a3 => (297.0, 420.0),
    PrintPaperPreset.b5 => (176.0, 250.0),
    PrintPaperPreset.custom => (
      (widthMm != null && widthMm! > 20) ? widthMm! : 210.0,
      (heightMm != null && heightMm! > 20) ? heightMm! : 297.0,
    ),
  };

  /// 应用方向后的有效纸张尺寸（毫米）。
  (double, double) get effectiveSizeMm {
    final (double rawW, double rawH) = baseSizeMm;
    if (orientation == PrintOrientation.landscape) {
      return rawW >= rawH ? (rawW, rawH) : (rawH, rawW);
    }
    return rawW <= rawH ? (rawW, rawH) : (rawH, rawW);
  }

  /// 有效页面宽度（点 pt）。
  double get effectiveWidthPt => effectiveSizeMm.$1 * PdfPageFormat.mm;

  /// 有效页面高度（点 pt）。
  double get effectiveHeightPt => effectiveSizeMm.$2 * PdfPageFormat.mm;

  /// 扣除左右边距后的可用内容宽度（点 pt）。
  double get contentWidthPt {
    final double w =
        effectiveWidthPt -
        (margins.leftMm + margins.rightMm) * PdfPageFormat.mm;
    return w > 40 ? w : 40;
  }

  /// 有效字号倍率（叠加 [fontScale] 与 [scale]）。
  double get effectiveFontMultiplier =>
      (fontScale.multiplier * scale.clamp(0.5, 2.0)).clamp(0.5, 2.2);

  /// 转换为 `package:pdf` 所需的 [PdfPageFormat]（不会对横向做二次反转，并应用套打偏移校准）。
  PdfPageFormat toPdfPageFormat() {
    final (double wMm, double hMm) = effectiveSizeMm;
    final double widthPt = wMm * PdfPageFormat.mm;
    final double heightPt = hMm * PdfPageFormat.mm;
    final double marginScale =
        fontScale == PrintFontScale.compact ? 0.85 : 1.0;
    final double dxPt = offsetXMm * PdfPageFormat.mm;
    final double dyPt = offsetYMm * PdfPageFormat.mm;

    final double maxHorizontal = (widthPt - 40.0).clamp(0.0, widthPt);
    final double maxVertical = (heightPt - 40.0).clamp(0.0, heightPt);

    double mLeft = margins.leftMm * marginScale * PdfPageFormat.mm + dxPt;
    double mRight = margins.rightMm * marginScale * PdfPageFormat.mm - dxPt;
    double mTop = margins.topMm * marginScale * PdfPageFormat.mm + dyPt;
    double mBottom = margins.bottomMm * marginScale * PdfPageFormat.mm - dyPt;

    mLeft = mLeft.clamp(0.0, maxHorizontal);
    mRight = mRight.clamp(0.0, (maxHorizontal - mLeft).clamp(0.0, maxHorizontal));
    mTop = mTop.clamp(0.0, maxVertical);
    mBottom = mBottom.clamp(0.0, (maxVertical - mTop).clamp(0.0, maxVertical));

    return PdfPageFormat(
      widthPt,
      heightPt,
      marginTop: mTop,
      marginRight: mRight,
      marginBottom: mBottom,
      marginLeft: mLeft,
    );
  }

  PrintPageSetup copyWith({
    PrintPaperPreset? preset,
    double? widthMm,
    double? heightMm,
    PrintOrientation? orientation,
    PrintPageMargins? margins,
    double? offsetXMm,
    double? offsetYMm,
    double? scale,
    PrintFontScale? fontScale,
    int? maxPages,
  }) {
    return PrintPageSetup(
      preset: preset ?? this.preset,
      widthMm: widthMm ?? this.widthMm,
      heightMm: heightMm ?? this.heightMm,
      orientation: orientation ?? this.orientation,
      margins: margins ?? this.margins,
      offsetXMm: offsetXMm ?? this.offsetXMm,
      offsetYMm: offsetYMm ?? this.offsetYMm,
      scale: scale ?? this.scale,
      fontScale: fontScale ?? this.fontScale,
      maxPages: maxPages ?? this.maxPages,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'preset': preset.name,
    if (widthMm != null) 'widthMm': widthMm,
    if (heightMm != null) 'heightMm': heightMm,
    'orientation': orientation.name,
    'margins': margins.toJson(),
    if (offsetXMm != 0.0) 'offsetXMm': offsetXMm,
    if (offsetYMm != 0.0) 'offsetYMm': offsetYMm,
    'scale': scale,
    'fontScale': fontScale.name,
    'maxPages': maxPages,
  };

  factory PrintPageSetup.fromJson(Map<String, dynamic> json) {
    final PrintPaperPreset preset = PrintPaperPreset.values.firstWhere(
      (PrintPaperPreset e) => e.name == json['preset'],
      orElse: () => PrintPaperPreset.a4,
    );
    final PrintOrientation orientation = PrintOrientation.values.firstWhere(
      (PrintOrientation e) => e.name == json['orientation'],
      orElse: () => PrintOrientation.portrait,
    );
    final PrintFontScale fontScale = PrintFontScale.values.firstWhere(
      (PrintFontScale e) => e.name == json['fontScale'],
      orElse: () => PrintFontScale.standard,
    );
    final Object? rawMargins = json['margins'];
    return PrintPageSetup(
      preset: preset,
      widthMm: (json['widthMm'] as num?)?.toDouble(),
      heightMm: (json['heightMm'] as num?)?.toDouble(),
      orientation: orientation,
      margins: rawMargins is Map<String, dynamic>
          ? PrintPageMargins.fromJson(rawMargins)
          : const PrintPageMargins(),
      offsetXMm: ((json['offsetXMm'] as num?)?.toDouble() ?? 0.0).clamp(
        -100.0,
        100.0,
      ),
      offsetYMm: ((json['offsetYMm'] as num?)?.toDouble() ?? 0.0).clamp(
        -100.0,
        100.0,
      ),
      scale: ((json['scale'] as num?)?.toDouble() ?? 1.0).clamp(0.5, 2.0),
      fontScale: fontScale,
      maxPages: ((json['maxPages'] as num?)?.toInt() ?? 100).clamp(1, 500),
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is PrintPageSetup &&
            other.preset == preset &&
            other.widthMm == widthMm &&
            other.heightMm == heightMm &&
            other.orientation == orientation &&
            other.margins == margins &&
            other.offsetXMm == offsetXMm &&
            other.offsetYMm == offsetYMm &&
            other.scale == scale &&
            other.fontScale == fontScale &&
            other.maxPages == maxPages);
  }

  @override
  int get hashCode => Object.hash(
    preset,
    widthMm,
    heightMm,
    orientation,
    margins,
    offsetXMm,
    offsetYMm,
    scale,
    fontScale,
    maxPages,
  );
}
