import '../formatters/print_formatters.dart';
import '../ir/print_block.dart';
import '../ir/print_cell.dart';
import '../ir/print_document.dart';
import '../ir/print_page_chrome.dart';
import '../ir/print_page_setup.dart';
import '../theme/print_theme.dart';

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
  };

  factory PrintBlockPreset.fromJson(Map<String, dynamic> json) {
    List<String>? parseStringList(Object? raw) {
      if (raw is! List) return null;
      return raw.where((Object? e) => e != null).map((Object? e) => e.toString()).toList();
    }

    Set<String> parseStringSet(Object? raw) {
      if (raw is! List) return const <String>{};
      return raw.where((Object? e) => e != null).map((Object? e) => e.toString()).toSet();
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

  /// 主表动态列数覆盖（支持 `1` / `2` / `3` 列；`1` 列时所有字段整行合并单元格）。
  final int? mainGridColumns;

  /// 明细宽表溢出策略（默认单表自适应，始终只有 1 个表头）。
  final PrintTableOverflowMode tableOverflowMode;

  final PrintWatermarkConfig? watermark;
  final List<PrintBlockPreset> blocks;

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

    // 1. 排序区块
    final List<({PrintBlock block, int sortKey, int originalIndex})> entries =
        <({PrintBlock block, int sortKey, int originalIndex})>[];
    for (int i = 0; i < document.blocks.length; i++) {
      final PrintBlock block = document.blocks[i];
      final PrintBlockPreset? preset = byId[block.id];
      entries.add((
        block: block,
        sortKey: preset?.order ?? (10000 + i),
        originalIndex: i,
      ));
    }
    entries.sort((a, b) {
      final int cmp = a.sortKey.compareTo(b.sortKey);
      return cmp != 0 ? cmp : a.originalIndex.compareTo(b.originalIndex);
    });

    // 2. 应用每个区块的显隐、边框、字段/列排序与栅格宽度
    final List<PrintBlock> transformed = <PrintBlock>[];
    for (final entry in entries) {
      final PrintBlock block = entry.block;
      final PrintBlockPreset? bp = byId[block.id];
      final bool effectiveVisible = bp?.visible ?? block.visible;

      switch (block) {
        case PrintHeaderBlock():
          transformed.add(
            block.copyWith(
              visible: effectiveVisible,
              clearBarcode: showHeaderBarcode == false,
            ),
          );

        case PrintGridBlock():
          final bool showBorder =
              bp?.showBorder ?? borderRegions?.main ?? block.showBorder;
          final int? colsOverride = mainGridColumns?.clamp(1, 3);
          final List<PrintGridItem> reordered = _reorderByKey(
            block.items,
            (PrintGridItem item) => item.key,
            bp?.fieldOrder,
          ).map((PrintGridItem item) {
            bool userVisible = bp == null
                ? item.visible
                : !bp.hiddenFields.contains(item.key);
            if (userVisible &&
                hideEmptyFields &&
                _isCellEmpty(item.value)) {
              userVisible = false;
            }
            final int? explicitFieldSpan = bp?.fieldSpans[item.key];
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
            return item.copyWith(visible: userVisible, span: resolvedSpan);
          }).toList();
          transformed.add(
            block.copyWith(
              visible: effectiveVisible,
              showBorder: showBorder,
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
          final List<PrintApprovalColumn> reordered = _reorderByKey(
            block.columns,
            (PrintApprovalColumn col) => col.key,
            bp?.columnOrder,
          ).map((PrintApprovalColumn col) {
            final bool userVisible = bp == null
                ? col.visible
                : !bp.hiddenColumns.contains(col.key);
            return col.copyWith(visible: userVisible);
          }).toList();
          transformed.add(
            block.copyWith(
              visible: effectiveVisible,
              showBorder: showBorder,
              columns: reordered,
            ),
          );

        case PrintFooterBlock():
          final bool showBorder =
              bp?.showBorder ?? borderRegions?.footer ?? block.showBorder;
          final List<PrintFooterItem> reordered = _reorderByKey(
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
          transformed.add(
            block.copyWith(
              visible: effectiveVisible,
              showBorder: showBorder,
              items: reordered,
            ),
          );

        default:
          transformed.add(block.copyWithVisibility(effectiveVisible));
      }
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
      blocks: transformed,
      theme: nextTheme,
      pageSetup: pageSetup ?? document.pageSetup,
      chrome: nextChrome,
    );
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
