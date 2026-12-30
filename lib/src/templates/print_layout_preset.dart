import 'dart:async';

import '../formatters/print_formatters.dart';
import '../ir/print_block.dart';
import '../ir/print_cell.dart';
import '../ir/print_document.dart';
import '../ir/print_page_chrome.dart';
import '../ir/print_page_setup.dart';
import '../theme/print_theme.dart';

/// 常用纸质签字栏预设集合。
class PrintFooterPresets {
  const PrintFooterPresets._();

  /// 标准 3 栏纸质签字位：制单人 / 复核 / 审批。
  static const List<PrintFooterItem> standard3 = <PrintFooterItem>[
    PrintFooterItem(
      key: 'maker',
      label: '制单人',
      value: PrintTextCell(''),
      span: 8,
    ),
    PrintFooterItem(
      key: 'reviewer',
      label: '复核',
      value: PrintTextCell(''),
      span: 8,
    ),
    PrintFooterItem(
      key: 'approver',
      label: '审批',
      value: PrintTextCell(''),
      span: 8,
    ),
  ];

  /// 财务 4 栏纸质签字位：制单人 / 审核 / 财务审核 / 批准。
  static const List<PrintFooterItem> finance4 = <PrintFooterItem>[
    PrintFooterItem(
      key: 'maker',
      label: '制单人',
      value: PrintTextCell(''),
      span: 6,
    ),
    PrintFooterItem(
      key: 'auditor',
      label: '审核',
      value: PrintTextCell(''),
      span: 6,
    ),
    PrintFooterItem(
      key: 'financeAuditor',
      label: '财务审核',
      value: PrintTextCell(''),
      span: 6,
    ),
    PrintFooterItem(
      key: 'approver',
      label: '批准',
      value: PrintTextCell(''),
      span: 6,
    ),
  ];
}

/// 模板自定义新增字段规格（对应 `web_framework` `statusCode != '01'` 的动态取值或固定文案字段）。
class PrintCustomFieldSpec {
  const PrintCustomFieldSpec({
    required this.key,
    required this.label,
    this.value = '',
    this.isDynamic = false,
    this.span = 12,
    this.visible = true,
  });

  final String key;
  final String label;

  /// 当 [isDynamic] 为 `true` 时表示从单据元数据/表单数据读取的键名；
  /// 当 [isDynamic] 为 `false` 时表示固定展示文本。
  final String value;

  final bool isDynamic;
  final int span;
  final bool visible;

  PrintCustomFieldSpec copyWith({
    String? key,
    String? label,
    String? value,
    bool? isDynamic,
    int? span,
    bool? visible,
  }) {
    return PrintCustomFieldSpec(
      key: key ?? this.key,
      label: label ?? this.label,
      value: value ?? this.value,
      isDynamic: isDynamic ?? this.isDynamic,
      span: span ?? this.span,
      visible: visible ?? this.visible,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'key': key,
    'label': label,
    'value': value,
    'isDynamic': isDynamic,
    'span': span,
    'visible': visible,
  };

  factory PrintCustomFieldSpec.fromJson(Map<String, dynamic> json) {
    return PrintCustomFieldSpec(
      key: (json['key'] ?? '').toString(),
      label: (json['label'] ?? '').toString(),
      value: (json['value'] ?? '').toString(),
      isDynamic: json['isDynamic'] as bool? ?? false,
      span: ((json['span'] as num?)?.toInt() ?? 12).clamp(1, 24),
      visible: json['visible'] as bool? ?? true,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is PrintCustomFieldSpec &&
            other.key == key &&
            other.label == label &&
            other.value == value &&
            other.isDynamic == isDynamic &&
            other.span == span &&
            other.visible == visible);
  }

  @override
  int get hashCode => Object.hash(key, label, value, isDynamic, span, visible);
}

/// 打印布局预设本地/远端持久化抽象接口。
abstract class PrintPresetStore {
  FutureOr<PrintLayoutPreset?> load(String key);
  FutureOr<void> save(String key, PrintLayoutPreset preset);
  FutureOr<void> remove(String key);
}

/// 内存态打印预设存储（便于单元测试与会话内记忆）。
class InMemoryPrintPresetStore implements PrintPresetStore {
  InMemoryPrintPresetStore([Map<String, PrintLayoutPreset>? initial])
    : _storage = Map<String, PrintLayoutPreset>.of(
        initial ?? const <String, PrintLayoutPreset>{},
      );

  final Map<String, PrintLayoutPreset> _storage;

  @override
  PrintLayoutPreset? load(String key) => _storage[key];

  @override
  void save(String key, PrintLayoutPreset preset) {
    _storage[key] = preset;
  }

  @override
  void remove(String key) {
    _storage.remove(key);
  }

  bool containsKey(String key) => _storage.containsKey(key);
  void clear() => _storage.clear();
}

/// 分区域边框开关配置（对应主表/明细子表/审批记录/页脚签字栏）。
class PrintBorderRegions {
  const PrintBorderRegions({
    this.main = true,
    this.table = true,
    this.approval = true,
    this.footer = true,
  });

  final bool main;
  final bool table;
  final bool approval;
  final bool footer;

  PrintBorderRegions copyWith({
    bool? main,
    bool? table,
    bool? approval,
    bool? footer,
  }) {
    return PrintBorderRegions(
      main: main ?? this.main,
      table: table ?? this.table,
      approval: approval ?? this.approval,
      footer: footer ?? this.footer,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'main': main,
    'table': table,
    'approval': approval,
    'footer': footer,
  };

  factory PrintBorderRegions.fromJson(Map<String, dynamic> json) {
    return PrintBorderRegions(
      main: json['main'] as bool? ?? true,
      table: json['table'] as bool? ?? true,
      approval: json['approval'] as bool? ?? true,
      footer: json['footer'] as bool? ?? true,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is PrintBorderRegions &&
            other.main == main &&
            other.table == table &&
            other.approval == approval &&
            other.footer == footer);
  }

  @override
  int get hashCode => Object.hash(main, table, approval, footer);
}

/// 单个区块的布局覆盖配置（按区块唯一 [id] 绑定，多子表互不串台）。
class PrintBlockPreset {
  const PrintBlockPreset({
    required this.id,
    this.visible = true,
    this.order,
    this.showBorder,
    this.fieldOrder,
    this.hiddenFields = const <String>{},
    this.fieldSpans = const <String, int>{},
    this.columnOrder,
    this.hiddenColumns = const <String>{},
    this.columnWidthFlex = const <String, double>{},
    this.customFields = const <PrintCustomFieldSpec>[],
  });

  final String id;
  final bool visible;
  final int? order;
  final bool? showBorder;
  final List<String>? fieldOrder;
  final Set<String> hiddenFields;
  final Map<String, int> fieldSpans;
  final List<String>? columnOrder;
  final Set<String> hiddenColumns;
  final Map<String, double> columnWidthFlex;
  final List<PrintCustomFieldSpec> customFields;

  PrintBlockPreset copyWith({
    String? id,
    bool? visible,
    int? order,
    bool? showBorder,
    List<String>? fieldOrder,
    Set<String>? hiddenFields,
    Map<String, int>? fieldSpans,
    List<String>? columnOrder,
    Set<String>? hiddenColumns,
    Map<String, double>? columnWidthFlex,
    List<PrintCustomFieldSpec>? customFields,
  }) {
    return PrintBlockPreset(
      id: id ?? this.id,
      visible: visible ?? this.visible,
      order: order ?? this.order,
      showBorder: showBorder ?? this.showBorder,
      fieldOrder: fieldOrder ?? this.fieldOrder,
      hiddenFields: hiddenFields ?? this.hiddenFields,
      fieldSpans: fieldSpans ?? this.fieldSpans,
      columnOrder: columnOrder ?? this.columnOrder,
      hiddenColumns: hiddenColumns ?? this.hiddenColumns,
      columnWidthFlex: columnWidthFlex ?? this.columnWidthFlex,
      customFields: customFields ?? this.customFields,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'visible': visible,
    if (order != null) 'order': order,
    if (showBorder != null) 'showBorder': showBorder,
    if (fieldOrder != null) 'fieldOrder': fieldOrder,
    if (hiddenFields.isNotEmpty) 'hiddenFields': hiddenFields.toList(),
    if (fieldSpans.isNotEmpty) 'fieldSpans': fieldSpans,
    if (columnOrder != null) 'columnOrder': columnOrder,
    if (hiddenColumns.isNotEmpty) 'hiddenColumns': hiddenColumns.toList(),
    if (columnWidthFlex.isNotEmpty) 'columnWidthFlex': columnWidthFlex,
    if (customFields.isNotEmpty)
      'customFields': customFields
          .map((PrintCustomFieldSpec c) => c.toJson())
          .toList(),
  };

  factory PrintBlockPreset.fromJson(Map<String, dynamic> json) {
    List<String>? parseStringList(Object? raw) {
      if (raw is! List) return null;
      return raw
          .where((Object? e) => e != null)
          .map((Object? e) => e.toString())
          .toList();
    }

    Set<String> parseStringSet(Object? raw) {
      if (raw is! List) return const <String>{};
      return raw
          .where((Object? e) => e != null)
          .map((Object? e) => e.toString())
          .toSet();
    }

    final Map<String, int> spans = <String, int>{};
    if (json['fieldSpans'] is Map) {
      for (final MapEntry<Object?, Object?> entry
          in (json['fieldSpans'] as Map).entries) {
        if (entry.key != null && entry.value is num) {
          spans[entry.key.toString()] = (entry.value as num).toInt().clamp(1, 24);
        }
      }
    }

    final Map<String, double> flexes = <String, double>{};
    if (json['columnWidthFlex'] is Map) {
      for (final MapEntry<Object?, Object?> entry
          in (json['columnWidthFlex'] as Map).entries) {
        if (entry.key != null && entry.value is num) {
          flexes[entry.key.toString()] = (entry.value as num).toDouble();
        }
      }
    }

    final List<PrintCustomFieldSpec> custom = <PrintCustomFieldSpec>[];
    if (json['customFields'] is List) {
      for (final Object? item in json['customFields'] as List) {
        if (item is Map) {
          custom.add(
            PrintCustomFieldSpec.fromJson(Map<String, dynamic>.from(item)),
          );
        }
      }
    }

    return PrintBlockPreset(
      id: (json['id'] ?? '').toString(),
      visible: json['visible'] as bool? ?? true,
      order: (json['order'] as num?)?.toInt(),
      showBorder: json['showBorder'] as bool?,
      fieldOrder: parseStringList(json['fieldOrder']),
      hiddenFields: parseStringSet(json['hiddenFields']),
      fieldSpans: spans,
      columnOrder: parseStringList(json['columnOrder']),
      hiddenColumns: parseStringSet(json['hiddenColumns']),
      columnWidthFlex: flexes,
      customFields: custom,
    );
  }
}

/// 可持久化、可跨端同步的统一打印布局配置方案。
class PrintLayoutPreset {
  const PrintLayoutPreset({
    required this.id,
    this.name = '默认布局',
    this.themePreset,
    this.pageSetup,
    this.borderRegions,
    this.showPageNumbers,
    this.hideEmptyFields = false,
    this.hideEmptyColumns = false,
    this.autoTableSummary = false,
    this.showHeaderBarcode,
    this.titleOverride,
    this.companyNameOverride,
    this.showCompanyName,
    this.showHeaderLogo,
    this.mainLabelWidthRatio,
    this.showSignOffFooter,
    this.customFooterItems,
    this.mainGridColumns,
    this.tableOverflowMode = PrintTableOverflowMode.autoFit,
    this.watermark,
    this.blocks = const <PrintBlockPreset>[],
  });

  final String id;
  final String name;
  final PrintThemePreset? themePreset;
  final PrintPageSetup? pageSetup;
  final PrintBorderRegions? borderRegions;
  final bool? showPageNumbers;

  /// 是否隐藏主表网格中值为空的纯文本/数值字段（消除连续空白行）。
  final bool hideEmptyFields;

  final bool hideEmptyColumns;

  /// 是否对明细子表的可累加数值列（数量/金额/税额/支付金额等）自动开启底部定点 `BigInt` 合计行。
  final bool autoTableSummary;

  /// 可选覆盖抬头右上角二维码/条码的显隐（`null` 保持文档原设置）。
  final bool? showHeaderBarcode;

  /// 可选单据标题覆盖（同步覆盖 `PrintHeaderBlock.title` 与 `PrintDocument.title`）。
  final String? titleOverride;

  /// 可选公司抬头名称覆盖。
  final String? companyNameOverride;

  /// 是否显示公司抬头（`false` 时清空 `PrintHeaderBlock.companyName`）。
  final bool? showCompanyName;

  /// 是否显示企业 Logo（`false` 时清空 `PrintHeaderBlock.logo`）。
  final bool? showHeaderLogo;

  /// 可选主表标签列占比覆盖（钳制在 `0.18..0.55`）。
  final double? mainLabelWidthRatio;

  /// 是否显示底部纸质签字栏（`true` 时自动启用或合成 `PrintFooterBlock`，`false` 时隐藏）。
  final bool? showSignOffFooter;

  /// 可选自定义底部纸质签字栏项列表（配合 [showSignOffFooter] 生效）。
  final List<PrintFooterItem>? customFooterItems;

  /// 主表动态列数覆盖（支持 `1` / `2` / `3` 列；`1` 列时所有字段整行合并单元格）。
  final int? mainGridColumns;

  /// 明细宽表溢出策略（默认单表自适应，始终只有 1 个表头）。
  final PrintTableOverflowMode tableOverflowMode;

  final PrintWatermarkConfig? watermark;
  final List<PrintBlockPreset> blocks;

  /// 审批记录列键名双向归一（兼容 `web_framework` 与 `pdf_export_print` 标准键）。
  static String normalizeApprovalColumnKey(String key) {
    return switch (key.trim()) {
      'autograph' => 'signature',
      'assigneeName' => 'approver',
      'executeDate' => 'time',
      'approval' => 'action',
      'comment' => 'opinion',
      _ => key.trim(),
    };
  }

  /// 将标准审批列键映射回 `web_framework` 约定键名（供编码输出使用）。
  static String toWebFrameworkApprovalKey(String key) {
    return switch (key.trim()) {
      'signature' => 'autograph',
      'approver' => 'assigneeName',
      'time' => 'executeDate',
      'action' => 'approval',
      'opinion' => 'comment',
      _ => key.trim(),
    };
  }

  /// 从现有 [PrintDocument] 提取当前布局快照，供工作台编辑或持久化保存。
  factory PrintLayoutPreset.fromDocument(
    PrintDocument document, {
    String? id,
    String? name,
  }) {
    bool mainBorder = true;
    bool tableBorder = true;
    bool approvalBorder = true;
    bool footerBorder = true;

    final List<PrintBlockPreset> blockPresets = <PrintBlockPreset>[];
    for (int i = 0; i < document.blocks.length; i++) {
      final PrintBlock block = document.blocks[i];
      switch (block) {
        case PrintGridBlock():
          mainBorder = block.showBorder;
          blockPresets.add(
            PrintBlockPreset(
              id: block.id,
              visible: block.visible,
              order: i,
              showBorder: block.showBorder,
              fieldOrder: block.items.map((PrintGridItem e) => e.key).toList(),
              hiddenFields: block.items
                  .where((PrintGridItem e) => !e.visible)
                  .map((PrintGridItem e) => e.key)
                  .toSet(),
            ),
          );
        case PrintTableBlock():
          tableBorder = block.showBorder;
          blockPresets.add(
            PrintBlockPreset(
              id: block.id,
              visible: block.visible,
              order: i,
              showBorder: block.showBorder,
              columnOrder:
                  block.columns.map((PrintTableColumn c) => c.key).toList(),
              hiddenColumns: block.columns
                  .where((PrintTableColumn c) => !c.visible)
                  .map((PrintTableColumn c) => c.key)
                  .toSet(),
              columnWidthFlex: <String, double>{
                for (final PrintTableColumn col in block.columns)
                  col.key: col.widthFlex,
              },
            ),
          );
        case PrintApprovalBlock():
          approvalBorder = block.showBorder;
          blockPresets.add(
            PrintBlockPreset(
              id: block.id,
              visible: block.visible,
              order: i,
              showBorder: block.showBorder,
              columnOrder:
                  block.columns.map((PrintApprovalColumn c) => c.key).toList(),
              hiddenColumns: block.columns
                  .where((PrintApprovalColumn c) => !c.visible)
                  .map((PrintApprovalColumn c) => c.key)
                  .toSet(),
              columnWidthFlex: <String, double>{
                for (final PrintApprovalColumn col in block.columns)
                  col.key: col.widthFlex,
              },
            ),
          );
        case PrintFooterBlock():
          footerBorder = block.showBorder;
          blockPresets.add(
            PrintBlockPreset(
              id: block.id,
              visible: block.visible,
              order: i,
              showBorder: block.showBorder,
              fieldOrder:
                  block.items.map((PrintFooterItem e) => e.key).toList(),
              hiddenFields: block.items
                  .where((PrintFooterItem e) => !e.visible)
                  .map((PrintFooterItem e) => e.key)
                  .toSet(),
              fieldSpans: <String, int>{
                for (final PrintFooterItem item in block.items)
                  item.key: item.span,
              },
            ),
          );
        default:
          blockPresets.add(
            PrintBlockPreset(
              id: block.id,
              visible: block.visible,
              order: i,
            ),
          );
      }
    }

    int? inferredMainCols;
    PrintTableOverflowMode inferredOverflow = PrintTableOverflowMode.autoFit;
    for (final PrintBlock block in document.blocks) {
      if (inferredMainCols == null && block is PrintGridBlock) {
        final List<int> nonFull = block.items
            .where((PrintGridItem i) => i.effectiveVisible && i.span < 24)
            .map((PrintGridItem i) => i.span)
            .toList();
        if (nonFull.isEmpty && block.items.isNotEmpty) {
          inferredMainCols = 1;
        } else if (nonFull.isNotEmpty) {
          final int avg =
              (nonFull.reduce((int a, int b) => a + b) / nonFull.length).round();
          inferredMainCols = avg <= 9 ? 3 : 2;
        }
      }
      if (block is PrintTableBlock) {
        inferredOverflow = block.overflowMode;
      }
    }

    return PrintLayoutPreset(
      id: id ?? document.id,
      name: name ?? document.title,
      themePreset: document.theme.preset,
      pageSetup: document.pageSetup,
      borderRegions: PrintBorderRegions(
        main: mainBorder,
        table: tableBorder,
        approval: approvalBorder,
        footer: footerBorder,
      ),
      showPageNumbers: document.chrome.showPageNumbers,
      mainGridColumns: inferredMainCols ?? 2,
      tableOverflowMode: inferredOverflow,
      watermark: document.chrome.watermark,
      blocks: blockPresets,
    );
  }

  /// 将本布局预设无损应用到目标 [PrintDocument]（严守 IO-02：绝不突破 `authorizedVisible == false`）。
  PrintDocument applyTo(PrintDocument document) {
    final Map<String, PrintBlockPreset> byId = <String, PrintBlockPreset>{
      for (final PrintBlockPreset p in blocks) p.id: p,
    };

    // 收集原始主表字段值作为动态自定义字段回退字典（优先使用 document.metadata）
    final Map<String, String> fallbackGridValues = <String, String>{};
    for (final PrintBlock b in document.blocks) {
      if (b is PrintGridBlock) {
        for (final PrintGridItem item in b.items) {
          fallbackGridValues.putIfAbsent(item.key, () => item.value.plainText);
        }
      }
    }

    // 1. 排序区块（支持主表 main_grid、子表 table_ 前缀及审批/页脚智能匹配）
    final List<
      ({
        PrintBlock block,
        PrintBlockPreset? bp,
        bool isFallbackMainGrid,
        int sortKey,
        int originalIndex,
      })
    > entries =
        <
          ({
            PrintBlock block,
            PrintBlockPreset? bp,
            bool isFallbackMainGrid,
            int sortKey,
            int originalIndex,
          })
        >[];
    for (int i = 0; i < document.blocks.length; i++) {
      final PrintBlock block = document.blocks[i];
      final ({PrintBlockPreset? preset, bool isFallbackMainGrid}) match =
          _matchBlockPreset(block, byId);
      entries.add((
        block: block,
        bp: match.preset,
        isFallbackMainGrid: match.isFallbackMainGrid,
        sortKey: match.preset?.order ?? (10000 + i),
        originalIndex: i,
      ));
    }
    entries.sort((a, b) {
      final int cmp = a.sortKey.compareTo(b.sortKey);
      return cmp != 0 ? cmp : a.originalIndex.compareTo(b.originalIndex);
    });

    // 定位最后一个可见的回退匹配主表区块，用于挂载 main_grid 的 customFields（避免多分组重复追加）
    int lastVisibleFallbackGridIdx = -1;
    for (int i = 0; i < entries.length; i++) {
      final entry = entries[i];
      if (entry.block is PrintGridBlock &&
          entry.isFallbackMainGrid &&
          (entry.bp?.visible ?? entry.block.visible)) {
        lastVisibleFallbackGridIdx = i;
      }
    }

    final String? effectiveTitleOverride =
        (titleOverride != null && titleOverride!.trim().isNotEmpty)
            ? titleOverride!.trim()
            : null;
    final double? clampedLabelRatio = mainLabelWidthRatio?.clamp(0.18, 0.55);

    // 2. 应用每个区块的显隐、边框、字段/列排序与栅格宽度
    bool hasFooterBlock = false;
    final List<PrintBlock> transformed = <PrintBlock>[];
    for (int idx = 0; idx < entries.length; idx++) {
      final entry = entries[idx];
      final PrintBlock block = entry.block;
      final PrintBlockPreset? bp = entry.bp;
      final bool effectiveVisible = bp?.visible ?? block.visible;

      switch (block) {
        case PrintHeaderBlock():
          final bool hideCompany = showCompanyName == false;
          final bool clearCompanyByOverride =
              companyNameOverride != null &&
              companyNameOverride!.trim().isEmpty;
          final String? nextCompanyName =
              (!hideCompany &&
                      companyNameOverride != null &&
                      companyNameOverride!.trim().isNotEmpty)
                  ? companyNameOverride!.trim()
                  : null;
          transformed.add(
            block.copyWith(
              visible: effectiveVisible,
              title: effectiveTitleOverride,
              companyName: nextCompanyName,
              clearCompanyName: hideCompany || clearCompanyByOverride,
              clearLogo: showHeaderLogo == false,
              clearBarcode: showHeaderBarcode == false,
            ),
          );

        case PrintGridBlock():
          final bool showBorder =
              bp?.showBorder ?? borderRegions?.main ?? block.showBorder;
          final int? colsOverride = mainGridColumns?.clamp(1, 3);
          final bool isFallback = entry.isFallbackMainGrid;

          List<String>? scopedOrder;
          if (bp?.fieldOrder != null && bp!.fieldOrder!.isNotEmpty) {
            if (isFallback) {
              final Set<String> blockKeys =
                  block.items.map((PrintGridItem e) => e.key).toSet();
              scopedOrder = bp.fieldOrder!
                  .where((String k) => blockKeys.contains(k))
                  .toList();
            } else {
              scopedOrder = bp.fieldOrder;
            }
          }

          final Set<String>? fallbackMentionedKeys =
              (isFallback && bp?.fieldOrder != null)
                  ? bp!.fieldOrder!.toSet()
                  : null;

          final List<PrintGridItem> reordered = _reorderByKey(
            block.items,
            (PrintGridItem item) => item.key,
            scopedOrder,
          ).map((PrintGridItem item) {
            final bool isInFallbackScope = fallbackMentionedKeys == null ||
                fallbackMentionedKeys.contains(item.key);
            bool userVisible;
            if (bp == null) {
              userVisible = item.visible;
            } else if (bp.hiddenFields.contains(item.key)) {
              userVisible = false;
            } else if (isInFallbackScope) {
              userVisible = true;
            } else {
              userVisible = item.visible;
            }
            if (userVisible &&
                hideEmptyFields &&
                _isCellEmpty(item.value)) {
              userVisible = false;
            }

            final int? explicitFieldSpan =
                isInFallbackScope ? bp?.fieldSpans[item.key] : null;
            final int resolvedSpan;
            if (explicitFieldSpan != null) {
              resolvedSpan = explicitFieldSpan.clamp(1, 24);
            } else if (colsOverride == 1) {
              resolvedSpan = 24;
            } else if (colsOverride != null) {
              // 2 列/3 列模式下保留原本整行长文本（span == 24），其余按列数均分
              resolvedSpan = item.span >= 24 ? 24 : (24 ~/ colsOverride);
            } else {
              resolvedSpan = item.span.clamp(1, 24);
            }
            // 严守 IO-02：绝不修改 item.authorizedVisible
            return item.copyWith(visible: userVisible, span: resolvedSpan);
          }).toList();

          // 追加自定义字段：直接匹配时直接追加，回退匹配 main_grid 时仅追加至最后一个可见主表区块
          final bool shouldAppendCustom = bp != null &&
              bp.customFields.isNotEmpty &&
              (!isFallback || idx == lastVisibleFallbackGridIdx);
          if (shouldAppendCustom) {
            final Set<String> existingKeys =
                reordered.map((PrintGridItem e) => e.key).toSet();
            for (final PrintCustomFieldSpec cf in bp.customFields) {
              if (cf.key.isEmpty || existingKeys.contains(cf.key)) continue;
              final Object? rawVal = cf.isDynamic
                  ? (document.metadata.containsKey(cf.value)
                      ? document.metadata[cf.value]
                      : fallbackGridValues[cf.value])
                  : cf.value;
              final PrintCellValue cell = PrintTextCell.fromDynamic(rawVal);
              bool cfVisible = cf.visible && !bp.hiddenFields.contains(cf.key);
              if (cfVisible && hideEmptyFields && _isCellEmpty(cell)) {
                cfVisible = false;
              }
              final int cfSpan =
                  (bp.fieldSpans[cf.key] ?? cf.span).clamp(1, 24);
              reordered.add(
                PrintGridItem(
                  key: cf.key,
                  label: cf.label,
                  value: cell,
                  span: cfSpan,
                  visible: cfVisible,
                  authorizedVisible: true,
                ),
              );
              existingKeys.add(cf.key);
            }
          }

          transformed.add(
            block.copyWith(
              visible: effectiveVisible,
              showBorder: showBorder,
              labelWidthRatio: clampedLabelRatio ?? block.labelWidthRatio,
              items: reordered,
            ),
          );

        case PrintTableBlock():
          final bool showBorder =
              bp?.showBorder ?? borderRegions?.table ?? block.showBorder;
          final List<PrintTableColumn> reordered = _reorderByKey(
            block.columns,
            (PrintTableColumn col) => col.key,
            bp?.columnOrder,
          ).map((PrintTableColumn col) {
            final bool userVisible = bp == null
                ? col.visible
                : !bp.hiddenColumns.contains(col.key);
            final double flex = bp?.columnWidthFlex[col.key] ?? col.widthFlex;
            // 严守 IO-02：绝不修改 col.authorizedVisible
            return col.copyWith(
              visible: userVisible,
              widthFlex: flex > 0 ? flex : col.widthFlex,
            );
          }).toList();
          final List<PrintTableColumn> finalColumns;
          if (hideEmptyColumns && block.rows.isNotEmpty) {
            final Set<String> nonEmptyKeys = <String>{};
            for (final PrintTableColumn col in reordered) {
              if (!col.effectiveVisible) continue;
              final bool hasData = block.rows.any((PrintTableRow r) {
                final PrintCellValue? cell = r.cells[col.key];
                return cell != null && !_isCellEmpty(cell);
              });
              if (hasData) {
                nonEmptyKeys.add(col.key);
              }
            }
            finalColumns = nonEmptyKeys.isEmpty
                ? reordered
                : reordered
                    .map(
                      (PrintTableColumn col) => nonEmptyKeys.contains(col.key)
                          ? col
                          : col.copyWith(visible: false),
                    )
                    .toList();
          } else {
            finalColumns = reordered;
          }
          List<PrintTableColumn> summaryColumns = finalColumns;
          bool effectiveShowSummary = block.showSummaryRow;
          if (autoTableSummary && block.rows.isNotEmpty) {
            summaryColumns = finalColumns.map((PrintTableColumn col) {
              if (col.enableSummary || !col.effectiveVisible) return col;
              if (!PrintFormatters.isAdditiveFinancialColumnTitle(col.title)) {
                return col;
              }
              final bool hasNumeric = block.rows.any((PrintTableRow r) {
                final String txt = r.cells[col.key]?.plainText.trim() ?? '';
                return PrintFormatters.tryParseNum(
                      txt.replaceAll(RegExp(r'^[¥￥$€£]+'), ''),
                    ) !=
                    null;
              });
              return hasNumeric ? col.copyWith(enableSummary: true) : col;
            }).toList();
            if (summaryColumns.any(
              (PrintTableColumn c) => c.effectiveVisible && c.enableSummary,
            )) {
              effectiveShowSummary = true;
            }
          }
          transformed.add(
            block.copyWith(
              visible: effectiveVisible,
              showBorder: showBorder,
              columns: summaryColumns,
              showSummaryRow: effectiveShowSummary,
              overflowMode: tableOverflowMode,
            ),
          );

        case PrintApprovalBlock():
          final bool showBorder =
              bp?.showBorder ?? borderRegions?.approval ?? block.showBorder;
          final List<String>? normalizedOrder = bp?.columnOrder
              ?.map(normalizeApprovalColumnKey)
              .toList();
          final Set<String> normalizedHidden = bp == null
              ? const <String>{}
              : bp.hiddenColumns.map(normalizeApprovalColumnKey).toSet();
          final Map<String, double> normalizedWidths = <String, double>{
            if (bp != null)
              for (final MapEntry<String, double> e
                  in bp.columnWidthFlex.entries)
                normalizeApprovalColumnKey(e.key): e.value,
          };

          final List<PrintApprovalColumn> reordered = _reorderByKey(
            block.columns,
            (PrintApprovalColumn col) => normalizeApprovalColumnKey(col.key),
            normalizedOrder,
          ).map((PrintApprovalColumn col) {
            final String normKey = normalizeApprovalColumnKey(col.key);
            final bool userVisible = bp == null
                ? col.visible
                : !normalizedHidden.contains(normKey);
            final double flex = normalizedWidths[normKey] ?? col.widthFlex;
            return col.copyWith(
              visible: userVisible,
              widthFlex: flex > 0 ? flex : col.widthFlex,
            );
          }).toList();
          transformed.add(
            block.copyWith(
              visible: effectiveVisible,
              showBorder: showBorder,
              columns: reordered,
            ),
          );

        case PrintFooterBlock():
          hasFooterBlock = true;
          final bool showBorder =
              bp?.showBorder ?? borderRegions?.footer ?? block.showBorder;
          final bool footerVisible = showSignOffFooter ?? effectiveVisible;
          final List<PrintFooterItem> resolvedItems;
          if (customFooterItems != null && customFooterItems!.isNotEmpty) {
            resolvedItems = List<PrintFooterItem>.of(customFooterItems!);
          } else {
            final List<PrintFooterItem> baseItems = _reorderByKey(
              block.items,
              (PrintFooterItem item) => item.key,
              bp?.fieldOrder,
            ).map((PrintFooterItem item) {
              final bool userVisible = bp == null
                  ? item.visible
                  : !bp.hiddenFields.contains(item.key);
              final int span =
                  (bp?.fieldSpans[item.key] ?? item.span).clamp(1, 24);
              return item.copyWith(visible: userVisible, span: span);
            }).toList();
            if (bp != null && bp.customFields.isNotEmpty) {
              final Set<String> existingKeys =
                  baseItems.map((PrintFooterItem e) => e.key).toSet();
              for (final PrintCustomFieldSpec cf in bp.customFields) {
                if (cf.key.isEmpty || existingKeys.contains(cf.key)) continue;
                final Object? rawVal = cf.isDynamic
                    ? (document.metadata.containsKey(cf.value)
                        ? document.metadata[cf.value]
                        : fallbackGridValues[cf.value])
                    : cf.value;
                baseItems.add(
                  PrintFooterItem(
                    key: cf.key,
                    label: cf.label,
                    value: PrintTextCell.fromDynamic(rawVal),
                    span: (bp.fieldSpans[cf.key] ?? cf.span).clamp(1, 24),
                    visible: cf.visible && !bp.hiddenFields.contains(cf.key),
                  ),
                );
                existingKeys.add(cf.key);
              }
            }
            resolvedItems = baseItems;
          }
          transformed.add(
            block.copyWith(
              visible: footerVisible,
              showBorder: showBorder,
              items: resolvedItems,
            ),
          );

        default:
          transformed.add(block.copyWithVisibility(effectiveVisible));
      }
    }

    // 若原文档无 PrintFooterBlock，但预设显式开启纸质签字栏，则在末尾合成
    if (!hasFooterBlock && showSignOffFooter == true) {
      transformed.add(
        PrintFooterBlock(
          id: 'footer',
          items: (customFooterItems != null && customFooterItems!.isNotEmpty)
              ? List<PrintFooterItem>.of(customFooterItems!)
              : PrintFooterPresets.standard3,
          showBorder: borderRegions?.footer ?? false,
        ),
      );
    }

    final PrintThemeData nextTheme = themePreset != null
        ? PrintThemeData.fromPreset(
            themePreset!,
            regularFont: document.theme.regularFont,
            boldFont: document.theme.boldFont,
            titleFont: document.theme.titleFont,
          )
        : document.theme;

    final PrintPageChrome nextChrome = document.chrome.copyWith(
      showPageNumbers: showPageNumbers ?? document.chrome.showPageNumbers,
      watermark: watermark ?? document.chrome.watermark,
    );

    return document.copyWith(
      title: effectiveTitleOverride ?? document.title,
      blocks: transformed,
      theme: nextTheme,
      pageSetup: pageSetup ?? document.pageSetup,
      chrome: nextChrome,
    );
  }

  static ({PrintBlockPreset? preset, bool isFallbackMainGrid})
  _matchBlockPreset(
    PrintBlock block,
    Map<String, PrintBlockPreset> byId,
  ) {
    final PrintBlockPreset? direct = byId[block.id];
    if (direct != null) {
      return (preset: direct, isFallbackMainGrid: false);
    }
    switch (block) {
      case PrintGridBlock():
        final PrintBlockPreset? mainFallback = byId['main_grid'];
        return (
          preset: mainFallback,
          isFallbackMainGrid: mainFallback != null,
        );
      case PrintTableBlock():
        if (block.id.startsWith('table_')) {
          final String stripped = block.id.substring('table_'.length);
          final PrintBlockPreset? strippedMatch = byId[stripped];
          if (strippedMatch != null) {
            return (preset: strippedMatch, isFallbackMainGrid: false);
          }
        }
        final PrintBlockPreset? prefixedMatch = byId['table_${block.id}'];
        return (preset: prefixedMatch, isFallbackMainGrid: false);
      case PrintApprovalBlock():
        return (preset: byId['approval'], isFallbackMainGrid: false);
      case PrintFooterBlock():
        return (preset: byId['footer'], isFallbackMainGrid: false);
      default:
        return (preset: null, isFallbackMainGrid: false);
    }
  }

  static bool _isCellEmpty(PrintCellValue cell) {
    switch (cell) {
      case PrintImageCell():
        return cell.images.isEmpty;
      case PrintSignatureCell():
        return (cell.image == null || !cell.image!.hasSource) &&
            (cell.signerName == null || cell.signerName!.trim().isEmpty);
      case PrintBarcodeCell():
        return cell.spec.data.trim().isEmpty;
      case PrintAttachmentListCell():
        return cell.items.isEmpty;
      case PrintTextCell():
      case PrintNumberCell():
      case PrintRichSpanCell():
        return cell.plainText.trim().isEmpty;
    }
  }

  static List<T> _reorderByKey<T>(
    List<T> items,
    String Function(T item) keyOf,
    List<String>? desiredOrder,
  ) {
    if (desiredOrder == null || desiredOrder.isEmpty) {
      return List<T>.of(items);
    }
    final Map<String, int> rank = <String, int>{
      for (int i = 0; i < desiredOrder.length; i++) desiredOrder[i]: i,
    };
    final List<({T item, int order, int idx})> indexed =
        <({T item, int order, int idx})>[];
    for (int i = 0; i < items.length; i++) {
      final T item = items[i];
      indexed.add((item: item, order: rank[keyOf(item)] ?? (10000 + i), idx: i));
    }
    indexed.sort((a, b) {
      final int cmp = a.order.compareTo(b.order);
      return cmp != 0 ? cmp : a.idx.compareTo(b.idx);
    });
    return indexed.map((e) => e.item).toList();
  }

  PrintLayoutPreset copyWith({
    String? id,
    String? name,
    PrintThemePreset? themePreset,
    PrintPageSetup? pageSetup,
    PrintBorderRegions? borderRegions,
    bool? showPageNumbers,
    bool? hideEmptyFields,
    bool? hideEmptyColumns,
    bool? autoTableSummary,
    bool? showHeaderBarcode,
    String? titleOverride,
    bool clearTitleOverride = false,
    String? companyNameOverride,
    bool clearCompanyNameOverride = false,
    bool? showCompanyName,
    bool? showHeaderLogo,
    double? mainLabelWidthRatio,
    bool clearMainLabelWidthRatio = false,
    bool? showSignOffFooter,
    List<PrintFooterItem>? customFooterItems,
    bool clearCustomFooterItems = false,
    int? mainGridColumns,
    PrintTableOverflowMode? tableOverflowMode,
    PrintWatermarkConfig? watermark,
    List<PrintBlockPreset>? blocks,
  }) {
    return PrintLayoutPreset(
      id: id ?? this.id,
      name: name ?? this.name,
      themePreset: themePreset ?? this.themePreset,
      pageSetup: pageSetup ?? this.pageSetup,
      borderRegions: borderRegions ?? this.borderRegions,
      showPageNumbers: showPageNumbers ?? this.showPageNumbers,
      hideEmptyFields: hideEmptyFields ?? this.hideEmptyFields,
      hideEmptyColumns: hideEmptyColumns ?? this.hideEmptyColumns,
      autoTableSummary: autoTableSummary ?? this.autoTableSummary,
      showHeaderBarcode: showHeaderBarcode ?? this.showHeaderBarcode,
      titleOverride:
          clearTitleOverride ? null : (titleOverride ?? this.titleOverride),
      companyNameOverride: clearCompanyNameOverride
          ? null
          : (companyNameOverride ?? this.companyNameOverride),
      showCompanyName: showCompanyName ?? this.showCompanyName,
      showHeaderLogo: showHeaderLogo ?? this.showHeaderLogo,
      mainLabelWidthRatio: clearMainLabelWidthRatio
          ? null
          : (mainLabelWidthRatio ?? this.mainLabelWidthRatio),
      showSignOffFooter: showSignOffFooter ?? this.showSignOffFooter,
      customFooterItems: clearCustomFooterItems
          ? null
          : (customFooterItems ?? this.customFooterItems),
      mainGridColumns: mainGridColumns ?? this.mainGridColumns,
      tableOverflowMode: tableOverflowMode ?? this.tableOverflowMode,
      watermark: watermark ?? this.watermark,
      blocks: blocks ?? this.blocks,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'name': name,
    if (themePreset != null) 'themePreset': themePreset!.name,
    if (pageSetup != null) 'pageSetup': pageSetup!.toJson(),
    if (borderRegions != null) 'borderRegions': borderRegions!.toJson(),
    if (showPageNumbers != null) 'showPageNumbers': showPageNumbers,
    if (hideEmptyFields) 'hideEmptyFields': hideEmptyFields,
    if (hideEmptyColumns) 'hideEmptyColumns': hideEmptyColumns,
    if (autoTableSummary) 'autoTableSummary': autoTableSummary,
    if (showHeaderBarcode != null) 'showHeaderBarcode': showHeaderBarcode,
    if (titleOverride != null) 'titleOverride': titleOverride,
    if (companyNameOverride != null)
      'companyNameOverride': companyNameOverride,
    if (showCompanyName != null) 'showCompanyName': showCompanyName,
    if (showHeaderLogo != null) 'showHeaderLogo': showHeaderLogo,
    if (mainLabelWidthRatio != null)
      'mainLabelWidthRatio': mainLabelWidthRatio,
    if (showSignOffFooter != null) 'showSignOffFooter': showSignOffFooter,
    if (customFooterItems != null)
      'customFooterItems': customFooterItems!
          .map((PrintFooterItem e) => e.toJson())
          .toList(),
    if (mainGridColumns != null) 'mainGridColumns': mainGridColumns,
    if (tableOverflowMode != PrintTableOverflowMode.autoFit)
      'tableOverflowMode': tableOverflowMode.name,
    if (watermark != null) 'watermark': watermark!.toJson(),
    'blocks': blocks.map((PrintBlockPreset b) => b.toJson()).toList(),
  };

  factory PrintLayoutPreset.fromJson(Map<String, dynamic> json) {
    PrintThemePreset? themePreset;
    if (json['themePreset'] != null) {
      themePreset = PrintThemePreset.values.firstWhere(
        (PrintThemePreset e) => e.name == json['themePreset'],
        orElse: () => PrintThemePreset.erpGrid,
      );
    }
    final List<PrintBlockPreset> blockList = <PrintBlockPreset>[];
    if (json['blocks'] is List) {
      for (final Object? item in json['blocks'] as List) {
        if (item is Map) {
          blockList.add(
            PrintBlockPreset.fromJson(Map<String, dynamic>.from(item)),
          );
        }
      }
    }
    List<PrintFooterItem>? footerItems;
    if (json['customFooterItems'] is List) {
      footerItems = <PrintFooterItem>[];
      for (final Object? item in json['customFooterItems'] as List) {
        if (item is Map) {
          footerItems.add(
            PrintFooterItem.fromJson(Map<String, dynamic>.from(item)),
          );
        }
      }
    }
    final double? rawLabelRatio = (json['mainLabelWidthRatio'] as num?)
        ?.toDouble();
    return PrintLayoutPreset(
      id: (json['id'] ?? 'preset').toString(),
      name: (json['name'] ?? '默认布局').toString(),
      themePreset: themePreset,
      pageSetup: json['pageSetup'] is Map
          ? PrintPageSetup.fromJson(
              Map<String, dynamic>.from(json['pageSetup'] as Map),
            )
          : null,
      borderRegions: json['borderRegions'] is Map
          ? PrintBorderRegions.fromJson(
              Map<String, dynamic>.from(json['borderRegions'] as Map),
            )
          : null,
      showPageNumbers: json['showPageNumbers'] as bool?,
      hideEmptyFields: json['hideEmptyFields'] as bool? ?? false,
      hideEmptyColumns: json['hideEmptyColumns'] as bool? ?? false,
      autoTableSummary: json['autoTableSummary'] as bool? ?? false,
      showHeaderBarcode: json['showHeaderBarcode'] as bool?,
      titleOverride: json['titleOverride']?.toString(),
      companyNameOverride: json['companyNameOverride']?.toString(),
      showCompanyName: json['showCompanyName'] as bool?,
      showHeaderLogo: json['showHeaderLogo'] as bool?,
      mainLabelWidthRatio: rawLabelRatio?.clamp(0.18, 0.55),
      showSignOffFooter: json['showSignOffFooter'] as bool?,
      customFooterItems: footerItems,
      mainGridColumns: (json['mainGridColumns'] as num?)?.toInt().clamp(1, 3),
      tableOverflowMode: PrintTableOverflowMode.values.firstWhere(
        (PrintTableOverflowMode m) => m.name == json['tableOverflowMode'],
        orElse: () => PrintTableOverflowMode.autoFit,
      ),
      watermark: json['watermark'] is Map
          ? PrintWatermarkConfig.fromJson(
              Map<String, dynamic>.from(json['watermark'] as Map),
            )
          : null,
      blocks: blockList,
    );
  }
}
