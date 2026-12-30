import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// 4 套企业单据内置视觉预设。
enum PrintThemePreset {
  /// 经典 ERP 灰阶表头 + 清晰网格边框 + 斑马纹
  erpGrid,

  /// 精准对齐 WJC `defaultPrint.vue`：无灰底标签、无竖线、浅灰横线 `#F1F5F9`、左蓝竖条分组头、圆角外框子表
  cleanDetail,

  /// 正式公文红头标题 + 庄重双横线
  officialDoc,

  /// 商务极简留白风
  minimal,
}

/// 企业单据 PDF 排版视觉主题。
class PrintThemeData {
  const PrintThemeData({
    required this.preset,
    required this.name,
    required this.primaryColor,
    required this.accentColor,
    required this.titleColor,
    required this.textColor,
    required this.mutedTextColor,
    required this.borderColor,
    required this.dividerColor,
    required this.tableHeaderBgColor,
    required this.tableHeaderTextColor,
    required this.tableStripeColor,
    required this.tableSummaryBgColor,
    this.labelBgColor,
    this.sectionBgColor,
    this.sectionAccentBar = false,
    this.gridVerticalLines = true,
    this.gridHorizontalLines = true,
    this.gridOuterBorder = true,
    this.tableRoundedOuterBorder = false,
    this.headerDoubleLine = false,
    this.baseFontSize = 9.5,
    this.titleFontSize = 16.0,
    this.subtitleFontSize = 10.0,
    this.sectionFontSize = 10.5,
    this.tableFontSize = 8.8,
    this.footerFontSize = 8.5,
    this.borderWidth = 0.6,
    this.cellPaddingHorizontal = 6.0,
    this.cellPaddingVertical = 4.5,
    this.blockSpacing = 10.0,
    this.regularFont,
    this.boldFont,
    this.titleFont,
    this.fontFallback = const <pw.Font>[],
  });

  /// 经典 ERP 灰阶表格主题。
  factory PrintThemeData.erpGrid({
    pw.Font? regularFont,
    pw.Font? boldFont,
    pw.Font? titleFont,
    List<pw.Font> fontFallback = const <pw.Font>[],
  }) {
    return PrintThemeData(
      preset: PrintThemePreset.erpGrid,
      name: '经典 ERP 网格',
      primaryColor: const PdfColor.fromInt(0xFF1E293B),
      accentColor: const PdfColor.fromInt(0xFF334155),
      titleColor: const PdfColor.fromInt(0xFF0F172A),
      textColor: const PdfColor.fromInt(0xFF1E293B),
      mutedTextColor: const PdfColor.fromInt(0xFF64748B),
      borderColor: const PdfColor.fromInt(0xFF94A3B8),
      dividerColor: const PdfColor.fromInt(0xFFCBD5E1),
      tableHeaderBgColor: const PdfColor.fromInt(0xFFE2E8F0),
      tableHeaderTextColor: const PdfColor.fromInt(0xFF0F172A),
      tableStripeColor: const PdfColor.fromInt(0xFFF8FAFC),
      tableSummaryBgColor: const PdfColor.fromInt(0xFFF1F5F9),
      labelBgColor: const PdfColor.fromInt(0xFFF1F5F9),
      sectionBgColor: const PdfColor.fromInt(0xFFE2E8F0),
      sectionAccentBar: false,
      gridVerticalLines: true,
      gridHorizontalLines: true,
      gridOuterBorder: true,
      tableRoundedOuterBorder: false,
      headerDoubleLine: false,
      cellPaddingVertical: 3.6,
      blockSpacing: 7.5,
      regularFont: regularFont,
      boldFont: boldFont,
      titleFont: titleFont,
      fontFallback: fontFallback,
    );
  }

  /// 清爽详情主题（精准对齐 WJC `defaultPrint.vue` + 联小君蓝竖条分组头）。
  factory PrintThemeData.cleanDetail({
    pw.Font? regularFont,
    pw.Font? boldFont,
    pw.Font? titleFont,
    List<pw.Font> fontFallback = const <pw.Font>[],
  }) {
    return PrintThemeData(
      preset: PrintThemePreset.cleanDetail,
      name: '清爽详情风',
      primaryColor: const PdfColor.fromInt(0xFF2F6BFF),
      accentColor: const PdfColor.fromInt(0xFF2F6BFF),
      titleColor: const PdfColor.fromInt(0xFF0F172A),
      textColor: const PdfColor.fromInt(0xFF1E293B),
      mutedTextColor: const PdfColor.fromInt(0xFF64748B),
      borderColor: const PdfColor.fromInt(0xFFE2E8F0),
      dividerColor: const PdfColor.fromInt(0xFFF1F5F9),
      tableHeaderBgColor: const PdfColor.fromInt(0xFFF5F8FF),
      tableHeaderTextColor: const PdfColor.fromInt(0xFF1E293B),
      tableStripeColor: const PdfColor.fromInt(0xFFFAFCFF),
      tableSummaryBgColor: const PdfColor.fromInt(0xFFF5F8FF),
      labelBgColor: null,
      sectionBgColor: null,
      sectionAccentBar: true,
      gridVerticalLines: false,
      gridHorizontalLines: true,
      gridOuterBorder: false,
      tableRoundedOuterBorder: true,
      headerDoubleLine: false,
      cellPaddingHorizontal: 6.0,
      cellPaddingVertical: 4.8,
      blockSpacing: 8.5,
      regularFont: regularFont,
      boldFont: boldFont,
      titleFont: titleFont,
      fontFallback: fontFallback,
    );
  }

  /// 正式公文红头主题。
  factory PrintThemeData.officialDoc({
    pw.Font? regularFont,
    pw.Font? boldFont,
    pw.Font? titleFont,
    List<pw.Font> fontFallback = const <pw.Font>[],
  }) {
    return PrintThemeData(
      preset: PrintThemePreset.officialDoc,
      name: '正式公文红头',
      primaryColor: const PdfColor.fromInt(0xFFC81E1E),
      accentColor: const PdfColor.fromInt(0xFFC81E1E),
      titleColor: const PdfColor.fromInt(0xFFC81E1E),
      textColor: const PdfColor.fromInt(0xFF111827),
      mutedTextColor: const PdfColor.fromInt(0xFF4B5563),
      borderColor: const PdfColor.fromInt(0xFF374151),
      dividerColor: const PdfColor.fromInt(0xFFC81E1E),
      tableHeaderBgColor: const PdfColor.fromInt(0xFFFEF2F2),
      tableHeaderTextColor: const PdfColor.fromInt(0xFF991B1B),
      tableStripeColor: const PdfColor.fromInt(0xFFFFFFFF),
      tableSummaryBgColor: const PdfColor.fromInt(0xFFFEF2F2),
      labelBgColor: const PdfColor.fromInt(0xFFFAFAFA),
      sectionBgColor: null,
      sectionAccentBar: true,
      gridVerticalLines: true,
      gridHorizontalLines: true,
      gridOuterBorder: true,
      tableRoundedOuterBorder: false,
      headerDoubleLine: true,
      titleFontSize: 18.0,
      borderWidth: 0.75,
      regularFont: regularFont,
      boldFont: boldFont,
      titleFont: titleFont,
      fontFallback: fontFallback,
    );
  }

  /// 商务极简留白主题。
  factory PrintThemeData.minimal({
    pw.Font? regularFont,
    pw.Font? boldFont,
    pw.Font? titleFont,
    List<pw.Font> fontFallback = const <pw.Font>[],
  }) {
    return PrintThemeData(
      preset: PrintThemePreset.minimal,
      name: '商务极简',
      primaryColor: const PdfColor.fromInt(0xFF111827),
      accentColor: const PdfColor.fromInt(0xFF475569),
      titleColor: const PdfColor.fromInt(0xFF111827),
      textColor: const PdfColor.fromInt(0xFF1F2937),
      mutedTextColor: const PdfColor.fromInt(0xFF6B7280),
      borderColor: const PdfColor.fromInt(0xFFE5E7EB),
      dividerColor: const PdfColor.fromInt(0xFFE5E7EB),
      tableHeaderBgColor: const PdfColor.fromInt(0xFFF9FAFB),
      tableHeaderTextColor: const PdfColor.fromInt(0xFF111827),
      tableStripeColor: const PdfColor.fromInt(0xFFFFFFFF),
      tableSummaryBgColor: const PdfColor.fromInt(0xFFF9FAFB),
      labelBgColor: null,
      sectionBgColor: null,
      sectionAccentBar: false,
      gridVerticalLines: false,
      gridHorizontalLines: true,
      gridOuterBorder: false,
      tableRoundedOuterBorder: false,
      headerDoubleLine: false,
      cellPaddingHorizontal: 7.0,
      cellPaddingVertical: 6.0,
      blockSpacing: 13.0,
      regularFont: regularFont,
      boldFont: boldFont,
      titleFont: titleFont,
      fontFallback: fontFallback,
    );
  }

  /// 按预设枚举快速构建对应主题。
  factory PrintThemeData.fromPreset(
    PrintThemePreset preset, {
    pw.Font? regularFont,
    pw.Font? boldFont,
    pw.Font? titleFont,
    List<pw.Font> fontFallback = const <pw.Font>[],
  }) {
    return switch (preset) {
      PrintThemePreset.erpGrid => PrintThemeData.erpGrid(
        regularFont: regularFont,
        boldFont: boldFont,
        titleFont: titleFont,
        fontFallback: fontFallback,
      ),
      PrintThemePreset.cleanDetail => PrintThemeData.cleanDetail(
        regularFont: regularFont,
        boldFont: boldFont,
        titleFont: titleFont,
        fontFallback: fontFallback,
      ),
      PrintThemePreset.officialDoc => PrintThemeData.officialDoc(
        regularFont: regularFont,
        boldFont: boldFont,
        titleFont: titleFont,
        fontFallback: fontFallback,
      ),
      PrintThemePreset.minimal => PrintThemeData.minimal(
        regularFont: regularFont,
        boldFont: boldFont,
        titleFont: titleFont,
        fontFallback: fontFallback,
      ),
    };
  }

  final PrintThemePreset preset;
  final String name;
  final PdfColor primaryColor;
  final PdfColor accentColor;
  final PdfColor titleColor;
  final PdfColor textColor;
  final PdfColor mutedTextColor;
  final PdfColor borderColor;
  final PdfColor dividerColor;
  final PdfColor tableHeaderBgColor;
  final PdfColor tableHeaderTextColor;
  final PdfColor tableStripeColor;
  final PdfColor tableSummaryBgColor;
  final PdfColor? labelBgColor;
  final PdfColor? sectionBgColor;
  final bool sectionAccentBar;
  final bool gridVerticalLines;
  final bool gridHorizontalLines;
  final bool gridOuterBorder;
  final bool tableRoundedOuterBorder;
  final bool headerDoubleLine;
  final double baseFontSize;
  final double titleFontSize;
  final double subtitleFontSize;
  final double sectionFontSize;
  final double tableFontSize;
  final double footerFontSize;
  final double borderWidth;
  final double cellPaddingHorizontal;
  final double cellPaddingVertical;
  final double blockSpacing;
  final pw.Font? regularFont;
  final pw.Font? boldFont;
  final pw.Font? titleFont;

  /// 可选回退字体列表（透传至 `pw.ThemeData.withFont(..., fontFallback: ...)`）。
  final List<pw.Font> fontFallback;

  /// 是否已由外部完整提供常规/粗体/标题字体（为 `true` 时引擎跳过内置字体资产加载）。
  bool get hasFullCustomFonts =>
      regularFont != null && boldFont != null && titleFont != null;

  PrintThemeData copyWith({
    PrintThemePreset? preset,
    String? name,
    PdfColor? primaryColor,
    PdfColor? accentColor,
    PdfColor? titleColor,
    PdfColor? textColor,
    PdfColor? mutedTextColor,
    PdfColor? borderColor,
    PdfColor? dividerColor,
    PdfColor? tableHeaderBgColor,
    PdfColor? tableHeaderTextColor,
    PdfColor? tableStripeColor,
    PdfColor? tableSummaryBgColor,
    PdfColor? labelBgColor,
    bool clearLabelBgColor = false,
    PdfColor? sectionBgColor,
    bool clearSectionBgColor = false,
    bool? sectionAccentBar,
    bool? gridVerticalLines,
    bool? gridHorizontalLines,
    bool? gridOuterBorder,
    bool? tableRoundedOuterBorder,
    bool? headerDoubleLine,
    double? baseFontSize,
    double? titleFontSize,
    double? subtitleFontSize,
    double? sectionFontSize,
    double? tableFontSize,
    double? footerFontSize,
    double? borderWidth,
    double? cellPaddingHorizontal,
    double? cellPaddingVertical,
    double? blockSpacing,
    pw.Font? regularFont,
    pw.Font? boldFont,
    pw.Font? titleFont,
    List<pw.Font>? fontFallback,
  }) {
    return PrintThemeData(
      preset: preset ?? this.preset,
      name: name ?? this.name,
      primaryColor: primaryColor ?? this.primaryColor,
      accentColor: accentColor ?? this.accentColor,
      titleColor: titleColor ?? this.titleColor,
      textColor: textColor ?? this.textColor,
      mutedTextColor: mutedTextColor ?? this.mutedTextColor,
      borderColor: borderColor ?? this.borderColor,
      dividerColor: dividerColor ?? this.dividerColor,
      tableHeaderBgColor: tableHeaderBgColor ?? this.tableHeaderBgColor,
      tableHeaderTextColor: tableHeaderTextColor ?? this.tableHeaderTextColor,
      tableStripeColor: tableStripeColor ?? this.tableStripeColor,
      tableSummaryBgColor: tableSummaryBgColor ?? this.tableSummaryBgColor,
      labelBgColor: clearLabelBgColor
          ? null
          : (labelBgColor ?? this.labelBgColor),
      sectionBgColor: clearSectionBgColor
          ? null
          : (sectionBgColor ?? this.sectionBgColor),
      sectionAccentBar: sectionAccentBar ?? this.sectionAccentBar,
      gridVerticalLines: gridVerticalLines ?? this.gridVerticalLines,
      gridHorizontalLines: gridHorizontalLines ?? this.gridHorizontalLines,
      gridOuterBorder: gridOuterBorder ?? this.gridOuterBorder,
      tableRoundedOuterBorder:
          tableRoundedOuterBorder ?? this.tableRoundedOuterBorder,
      headerDoubleLine: headerDoubleLine ?? this.headerDoubleLine,
      baseFontSize: baseFontSize ?? this.baseFontSize,
      titleFontSize: titleFontSize ?? this.titleFontSize,
      subtitleFontSize: subtitleFontSize ?? this.subtitleFontSize,
      sectionFontSize: sectionFontSize ?? this.sectionFontSize,
      tableFontSize: tableFontSize ?? this.tableFontSize,
      footerFontSize: footerFontSize ?? this.footerFontSize,
      borderWidth: borderWidth ?? this.borderWidth,
      cellPaddingHorizontal:
          cellPaddingHorizontal ?? this.cellPaddingHorizontal,
      cellPaddingVertical: cellPaddingVertical ?? this.cellPaddingVertical,
      blockSpacing: blockSpacing ?? this.blockSpacing,
      regularFont: regularFont ?? this.regularFont,
      boldFont: boldFont ?? this.boldFont,
      titleFont: titleFont ?? this.titleFont,
      fontFallback: fontFallback ?? this.fontFallback,
    );
  }

  /// 解析 CSS 颜色字符串（支持 `#RGB`、`#RRGGBB`、`#AARRGGBB`、`rgb(...)` 及常见命名色）。
  static PdfColor? parseCssColor(String? raw) {
    if (raw == null) return null;
    final String value = raw.trim().toLowerCase();
    if (value.isEmpty || value == 'transparent' || value == 'none') {
      return null;
    }
    if (value.startsWith('#')) {
      final String hex = value.substring(1);
      if (hex.length == 3) {
        final String expanded =
            'ff${hex[0]}${hex[0]}${hex[1]}${hex[1]}${hex[2]}${hex[2]}';
        final int? parsed = int.tryParse(expanded, radix: 16);
        return parsed == null ? null : PdfColor.fromInt(parsed);
      }
      if (hex.length == 6) {
        final int? parsed = int.tryParse('ff$hex', radix: 16);
        return parsed == null ? null : PdfColor.fromInt(parsed);
      }
      if (hex.length == 8) {
        final int? parsed = int.tryParse(hex, radix: 16);
        return parsed == null ? null : PdfColor.fromInt(parsed);
      }
    }
    final RegExpMatch? rgbMatch = RegExp(
      r'^rgba?\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)(?:\s*,\s*([\d.]+))?\s*\)$',
    ).firstMatch(value);
    if (rgbMatch != null) {
      final int r = int.parse(rgbMatch.group(1)!).clamp(0, 255);
      final int g = int.parse(rgbMatch.group(2)!).clamp(0, 255);
      final int b = int.parse(rgbMatch.group(3)!).clamp(0, 255);
      final double a = rgbMatch.group(4) != null
          ? (double.tryParse(rgbMatch.group(4)!) ?? 1.0).clamp(0.0, 1.0)
          : 1.0;
      return PdfColor(r / 255.0, g / 255.0, b / 255.0, a);
    }
    return switch (value) {
      'black' => PdfColors.black,
      'white' => PdfColors.white,
      'red' => PdfColors.red,
      'blue' => PdfColors.blue,
      'green' => PdfColors.green,
      'gray' || 'grey' => PdfColors.grey,
      'lightgray' || 'lightgrey' => PdfColors.grey300,
      'darkgray' || 'darkgrey' => PdfColors.grey700,
      'yellow' => PdfColors.yellow,
      'orange' => PdfColors.orange,
      _ => null,
    };
  }
}
