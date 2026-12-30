import 'print_block.dart';
import 'print_cell.dart';
import 'print_page_chrome.dart';

/// 表单字段语义类型（供默认排版生成器智能推导栅格宽度与对齐）。
enum PrintFieldType {
  text,
  multiline,
  number,
  currency,
  date,
  boolean,
  image,
  attachment,
  barcode,
  signature,
  richText,
}

/// 表单分组元数据。
class PrintFormSection {
  const PrintFormSection({
    required this.id,
    required this.title,
    this.order = 0,
    this.visible = true,
    this.authorizedVisible = true,
  });

  final String id;
  final String title;
  final int order;
  final bool visible;
  final bool authorizedVisible;

  /// 权限与配置显隐交集（免疫 IO-02）。
  bool get effectiveVisible => authorizedVisible && visible;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'title': title,
    'order': order,
    'visible': visible,
    'authorizedVisible': authorizedVisible,
  };

  factory PrintFormSection.fromJson(Map<String, dynamic> json) {
    return PrintFormSection(
      id: (json['id'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      order: (json['order'] as num?)?.toInt() ?? 0,
      visible: json['visible'] as bool? ?? true,
      authorizedVisible: json['authorizedVisible'] as bool? ?? true,
    );
  }
}

/// 通用纯数据表单字段快照（零 `junny_form` 依赖）。
///
/// 强制区分 [authorizedVisible] 与 [visible]，实际渲染显隐由 [effectiveVisible] 决定（免疫 IO-02）。
class PrintFormField {
  const PrintFormField({
    required this.key,
    required this.label,
    this.value,
    this.displayText,
    this.sectionId,
    this.fieldType = PrintFieldType.text,
    this.span = 12,
    this.order = 0,
    this.visible = true,
    this.authorizedVisible = true,
    this.alignment,
    this.trueText = '是',
    this.falseText = '否',
    this.decimals,
    this.useThousands = false,
    this.prefix,
    this.suffix,
  });

  final String key;
  final String label;
  final Object? value;

  /// 已解析的展示文本（如字典翻译、选人姓名、格式化日期）；非 null 时优先使用。
  final String? displayText;

  final String? sectionId;
  final PrintFieldType fieldType;
  final int span;
  final int order;
  final bool visible;
  final bool authorizedVisible;
  final PrintTextAlignment? alignment;
  final String trueText;
  final String falseText;
  final int? decimals;
  final bool useThousands;
  final String? prefix;
  final String? suffix;

  /// 有效可见性 = 权限可见 && 业务/配置可见（免疫 IO-02）。
  bool get effectiveVisible => authorizedVisible && visible;

  PrintFormField copyWith({
    String? key,
    String? label,
    Object? value,
    String? displayText,
    String? sectionId,
    PrintFieldType? fieldType,
    int? span,
    int? order,
    bool? visible,
    bool? authorizedVisible,
    PrintTextAlignment? alignment,
    String? trueText,
    String? falseText,
    int? decimals,
    bool? useThousands,
    String? prefix,
    String? suffix,
  }) {
    return PrintFormField(
      key: key ?? this.key,
      label: label ?? this.label,
      value: value ?? this.value,
      displayText: displayText ?? this.displayText,
      sectionId: sectionId ?? this.sectionId,
      fieldType: fieldType ?? this.fieldType,
      span: span ?? this.span,
      order: order ?? this.order,
      visible: visible ?? this.visible,
      authorizedVisible: authorizedVisible ?? this.authorizedVisible,
      alignment: alignment ?? this.alignment,
      trueText: trueText ?? this.trueText,
      falseText: falseText ?? this.falseText,
      decimals: decimals ?? this.decimals,
      useThousands: useThousands ?? this.useThousands,
      prefix: prefix ?? this.prefix,
      suffix: suffix ?? this.suffix,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'key': key,
    'label': label,
    'value': value is DateTime ? (value as DateTime).toIso8601String() : value,
    if (displayText != null) 'displayText': displayText,
    if (sectionId != null) 'sectionId': sectionId,
    'fieldType': fieldType.name,
    'span': span,
    'order': order,
    'visible': visible,
    'authorizedVisible': authorizedVisible,
    if (alignment != null) 'alignment': alignment!.name,
    'trueText': trueText,
    'falseText': falseText,
    if (decimals != null) 'decimals': decimals,
    'useThousands': useThousands,
    if (prefix != null) 'prefix': prefix,
    if (suffix != null) 'suffix': suffix,
  };

  factory PrintFormField.fromJson(Map<String, dynamic> json) {
    final PrintFieldType type = PrintFieldType.values.firstWhere(
      (PrintFieldType e) => e.name == json['fieldType'],
      orElse: () => PrintFieldType.text,
    );
    PrintTextAlignment? alignment;
    if (json['alignment'] != null) {
      alignment = PrintTextAlignment.values.firstWhere(
        (PrintTextAlignment e) => e.name == json['alignment'],
        orElse: () => PrintTextAlignment.left,
      );
    }
    return PrintFormField(
      key: (json['key'] ?? '').toString(),
      label: (json['label'] ?? '').toString(),
      value: json['value'],
      displayText: json['displayText']?.toString(),
      sectionId: json['sectionId']?.toString(),
      fieldType: type,
      span: ((json['span'] as num?)?.toInt() ?? 12).clamp(1, 24),
      order: (json['order'] as num?)?.toInt() ?? 0,
      visible: json['visible'] as bool? ?? true,
      authorizedVisible: json['authorizedVisible'] as bool? ?? true,
      alignment: alignment,
      trueText: json['trueText']?.toString() ?? '是',
      falseText: json['falseText']?.toString() ?? '否',
      decimals: (json['decimals'] as num?)?.toInt(),
      useThousands: json['useThousands'] as bool? ?? false,
      prefix: json['prefix']?.toString(),
      suffix: json['suffix']?.toString(),
    );
  }
}

/// 表单子表列快照。
class PrintFormSubtableColumn {
  const PrintFormSubtableColumn({
    required this.key,
    required this.title,
    this.widthFlex = 1.0,
    this.alignment = PrintTextAlignment.left,
    this.visible = true,
    this.authorizedVisible = true,
    this.enableSummary = false,
    this.summaryMode = PrintSummaryMode.sum,
    this.summaryPrecision = 2,
    this.fieldType = PrintFieldType.text,
    this.decimals,
    this.useThousands = false,
  });

  final String key;
  final String title;
  final double widthFlex;
  final PrintTextAlignment alignment;
  final bool visible;
  final bool authorizedVisible;
  final bool enableSummary;
  final PrintSummaryMode summaryMode;
  final int summaryPrecision;
  final PrintFieldType fieldType;
  final int? decimals;
  final bool useThousands;

  bool get effectiveVisible => authorizedVisible && visible;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'key': key,
    'title': title,
    'widthFlex': widthFlex,
    'alignment': alignment.name,
    'visible': visible,
    'authorizedVisible': authorizedVisible,
    'enableSummary': enableSummary,
    'summaryMode': summaryMode.name,
    'summaryPrecision': summaryPrecision,
    'fieldType': fieldType.name,
    if (decimals != null) 'decimals': decimals,
    'useThousands': useThousands,
  };

  factory PrintFormSubtableColumn.fromJson(Map<String, dynamic> json) {
    return PrintFormSubtableColumn(
      key: (json['key'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      widthFlex: (json['widthFlex'] as num?)?.toDouble() ?? 1.0,
      alignment: PrintTextAlignment.values.firstWhere(
        (PrintTextAlignment e) => e.name == json['alignment'],
        orElse: () => PrintTextAlignment.left,
      ),
      visible: json['visible'] as bool? ?? true,
      authorizedVisible: json['authorizedVisible'] as bool? ?? true,
      enableSummary: json['enableSummary'] as bool? ?? false,
      summaryMode: PrintSummaryMode.values.firstWhere(
        (PrintSummaryMode e) => e.name == json['summaryMode'],
        orElse: () => PrintSummaryMode.sum,
      ),
      summaryPrecision: (json['summaryPrecision'] as num?)?.toInt() ?? 2,
      fieldType: PrintFieldType.values.firstWhere(
        (PrintFieldType e) => e.name == json['fieldType'],
        orElse: () => PrintFieldType.text,
      ),
      decimals: (json['decimals'] as num?)?.toInt(),
      useThousands: json['useThousands'] as bool? ?? false,
    );
  }
}

/// 表单子表快照。
class PrintFormSubtable {
  const PrintFormSubtable({
    required this.id,
    required this.title,
    required this.columns,
    required this.rows,
    this.sectionId,
    this.headerGroups = const <PrintTableHeaderGroup>[],
    this.showIndexColumn = true,
    this.showSummaryRow,
    this.summaries = const <String, num>{},
    this.summaryTexts = const <String, String>{},
    this.order = 0,
    this.visible = true,
    this.authorizedVisible = true,
  });

  final String id;
  final String title;
  final String? sectionId;
  final List<PrintFormSubtableColumn> columns;
  final List<Map<String, Object?>> rows;
  final List<PrintTableHeaderGroup> headerGroups;
  final bool showIndexColumn;
  final bool? showSummaryRow;

  /// 预计算或服务端权威汇总数值映射（`columnKey -> summaryValue`）。
  final Map<String, num> summaries;

  /// 预计算或服务端权威汇总展示文本映射（`columnKey -> summaryText`），优先于客户端重算。
  final Map<String, String> summaryTexts;

  final int order;
  final bool visible;
  final bool authorizedVisible;

  bool get effectiveVisible => authorizedVisible && visible;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'title': title,
    if (sectionId != null) 'sectionId': sectionId,
    'columns': columns.map((PrintFormSubtableColumn c) => c.toJson()).toList(),
    'rows': rows,
    if (headerGroups.isNotEmpty)
      'headerGroups':
          headerGroups.map((PrintTableHeaderGroup g) => g.toJson()).toList(),
    'showIndexColumn': showIndexColumn,
    if (showSummaryRow != null) 'showSummaryRow': showSummaryRow,
    if (summaries.isNotEmpty) 'summaries': summaries,
    if (summaryTexts.isNotEmpty) 'summaryTexts': summaryTexts,
    'order': order,
    'visible': visible,
    'authorizedVisible': authorizedVisible,
  };

  factory PrintFormSubtable.fromJson(Map<String, dynamic> json) {
    final List<PrintFormSubtableColumn> cols = <PrintFormSubtableColumn>[];
    final Object? rawCols = json['columns'];
    if (rawCols is List) {
      for (final Object? item in rawCols) {
        if (item is Map) {
          cols.add(
            PrintFormSubtableColumn.fromJson(Map<String, dynamic>.from(item)),
          );
        }
      }
    }
    final List<Map<String, Object?>> parsedRows = <Map<String, Object?>>[];
    final Object? rawRows = json['rows'];
    if (rawRows is List) {
      for (final Object? row in rawRows) {
        if (row is Map) {
          parsedRows.add(Map<String, Object?>.from(row));
        }
      }
    }
    final List<PrintTableHeaderGroup> groups = <PrintTableHeaderGroup>[];
    final Object? rawGroups = json['headerGroups'];
    if (rawGroups is List) {
      for (final Object? g in rawGroups) {
        if (g is Map) {
          groups.add(
            PrintTableHeaderGroup.fromJson(Map<String, dynamic>.from(g)),
          );
        }
      }
    }
    final Map<String, num> parsedSummaries = <String, num>{};
    final Object? rawSummaries = json['summaries'];
    if (rawSummaries is Map) {
      rawSummaries.forEach((Object? k, Object? v) {
        if (k == null || v == null) return;
        if (v is num) {
          parsedSummaries[k.toString()] = v;
        } else if (v is String) {
          final num? parsed = num.tryParse(v.trim());
          if (parsed != null) {
            parsedSummaries[k.toString()] = parsed;
          }
        }
      });
    }
    final Map<String, String> parsedSummaryTexts = <String, String>{};
    final Object? rawSummaryTexts = json['summaryTexts'];
    if (rawSummaryTexts is Map) {
      rawSummaryTexts.forEach((Object? k, Object? v) {
        if (k == null || v == null) return;
        parsedSummaryTexts[k.toString()] = v.toString();
      });
    }
    return PrintFormSubtable(
      id: (json['id'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      sectionId: json['sectionId']?.toString(),
      columns: cols,
      rows: parsedRows,
      headerGroups: groups,
      showIndexColumn: json['showIndexColumn'] as bool? ?? true,
      showSummaryRow: json['showSummaryRow'] as bool?,
      summaries: parsedSummaries,
      summaryTexts: parsedSummaryTexts,
      order: (json['order'] as num?)?.toInt() ?? 0,
      visible: json['visible'] as bool? ?? true,
      authorizedVisible: json['authorizedVisible'] as bool? ?? true,
    );
  }
}

/// 零 `junny_form` 依赖的通用纯数据表单快照。
///
/// 由 `packages/pdf_export_print_form`、`dynamic_ui`（WJC）或任意业务详情页直接构造并交由
/// [DefaultLayoutBuilder] 生成高保真矢量 [PrintDocument]。
class PrintFormSnapshot {
  const PrintFormSnapshot({
    this.id = 'form_snapshot',
    required this.title,
    this.subtitle,
    this.companyName,
    this.logo,
    this.barcode,
    this.sections = const <PrintFormSection>[],
    this.fields = const <PrintFormField>[],
    this.subtables = const <PrintFormSubtable>[],
    this.attachments = const <PrintAttachmentItem>[],
    this.approvals = const <PrintApprovalRecord>[],
    this.footerItems = const <PrintFooterItem>[],
    this.metadata = const <String, Object?>{},
  });

  final String id;
  final String title;
  final String? subtitle;
  final String? companyName;
  final PrintImageSource? logo;
  final PrintBarcodeSpec? barcode;
  final List<PrintFormSection> sections;
  final List<PrintFormField> fields;
  final List<PrintFormSubtable> subtables;
  final List<PrintAttachmentItem> attachments;
  final List<PrintApprovalRecord> approvals;
  final List<PrintFooterItem> footerItems;
  final Map<String, Object?> metadata;

  PrintFormSnapshot copyWith({
    String? id,
    String? title,
    String? subtitle,
    String? companyName,
    PrintImageSource? logo,
    PrintBarcodeSpec? barcode,
    List<PrintFormSection>? sections,
    List<PrintFormField>? fields,
    List<PrintFormSubtable>? subtables,
    List<PrintAttachmentItem>? attachments,
    List<PrintApprovalRecord>? approvals,
    List<PrintFooterItem>? footerItems,
    Map<String, Object?>? metadata,
  }) {
    return PrintFormSnapshot(
      id: id ?? this.id,
      title: title ?? this.title,
      subtitle: subtitle ?? this.subtitle,
      companyName: companyName ?? this.companyName,
      logo: logo ?? this.logo,
      barcode: barcode ?? this.barcode,
      sections: sections ?? this.sections,
      fields: fields ?? this.fields,
      subtables: subtables ?? this.subtables,
      attachments: attachments ?? this.attachments,
      approvals: approvals ?? this.approvals,
      footerItems: footerItems ?? this.footerItems,
      metadata: metadata ?? this.metadata,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'title': title,
    if (subtitle != null) 'subtitle': subtitle,
    if (companyName != null) 'companyName': companyName,
    if (logo != null) 'logo': logo!.toJson(),
    if (barcode != null) 'barcode': barcode!.toJson(),
    'sections': sections.map((PrintFormSection s) => s.toJson()).toList(),
    'fields': fields.map((PrintFormField f) => f.toJson()).toList(),
    'subtables': subtables.map((PrintFormSubtable t) => t.toJson()).toList(),
    'attachments':
        attachments.map((PrintAttachmentItem a) => a.toJson()).toList(),
    'approvals': approvals.map((PrintApprovalRecord r) => r.toJson()).toList(),
    'footerItems': footerItems.map((PrintFooterItem f) => f.toJson()).toList(),
    if (metadata.isNotEmpty) 'metadata': metadata,
  };

  factory PrintFormSnapshot.fromJson(Map<String, dynamic> json) {
    List<T> parseList<T>(
      Object? raw,
      T Function(Map<String, dynamic> m) builder,
    ) {
      final List<T> result = <T>[];
      if (raw is List) {
        for (final Object? item in raw) {
          if (item is Map) {
            result.add(builder(Map<String, dynamic>.from(item)));
          }
        }
      }
      return result;
    }

    return PrintFormSnapshot(
      id: (json['id'] ?? 'form_snapshot').toString(),
      title: (json['title'] ?? '').toString(),
      subtitle: json['subtitle']?.toString(),
      companyName: json['companyName']?.toString(),
      logo: json['logo'] is Map
          ? PrintImageSource.fromJson(
              Map<String, dynamic>.from(json['logo'] as Map),
            )
          : null,
      barcode: json['barcode'] is Map
          ? PrintBarcodeSpec.fromJson(
              Map<String, dynamic>.from(json['barcode'] as Map),
            )
          : null,
      sections: parseList(json['sections'], PrintFormSection.fromJson),
      fields: parseList(json['fields'], PrintFormField.fromJson),
      subtables: parseList(json['subtables'], PrintFormSubtable.fromJson),
      attachments: parseList(json['attachments'], PrintAttachmentItem.fromJson),
      approvals: parseList(json['approvals'], PrintApprovalRecord.fromJson),
      footerItems: parseList(json['footerItems'], PrintFooterItem.fromJson),
      metadata: json['metadata'] is Map
          ? Map<String, Object?>.from(json['metadata'] as Map)
          : const <String, Object?>{},
    );
  }
}
