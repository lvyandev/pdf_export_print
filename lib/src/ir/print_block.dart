import 'print_cell.dart';
import 'print_page_chrome.dart';
import 'print_page_setup.dart';

/// 子表合计统计方式。
enum PrintSummaryMode {
  sum,
  average,
  count,
  min,
  max,
  custom,
}

/// 24 栅格主表字段项。
///
/// 强制分离 [authorizedVisible]（权限显隐）与 [visible]（用户/模板显隐），
/// 实际生效可见性为 [effectiveVisible] = `authorizedVisible && visible`（免疫 IO-02）。
class PrintGridItem {
  const PrintGridItem({
    required this.key,
    required this.label,
    required this.value,
    this.span = 12,
    this.rowSpan = 1,
    this.labelWidthRatio,
    this.visible = true,
    this.authorizedVisible = true,
    this.alignment,
    this.labelBold = true,
  });

  final String key;
  final String label;
  final PrintCellValue value;

  /// 栅格宽度（1..24；常用 8=1/3、12=1/2、16=2/3、24=整行）。
  final int span;

  /// 纵向跨行数（>= 1）。
  final int rowSpan;

  /// 标签占该单元格宽度比例（0.15..0.65，未指定时使用所在 [PrintGridBlock.labelWidthRatio]）。
  final double? labelWidthRatio;

  final bool visible;
  final bool authorizedVisible;
  final PrintTextAlignment? alignment;
  final bool labelBold;

  /// 权限与配置取交集后的最终可见性（免疫 IO-02）。
  bool get effectiveVisible => authorizedVisible && visible;

  PrintGridItem copyWith({
    String? key,
    String? label,
    PrintCellValue? value,
    int? span,
    int? rowSpan,
    double? labelWidthRatio,
    bool? visible,
    bool? authorizedVisible,
    PrintTextAlignment? alignment,
    bool? labelBold,
  }) {
    return PrintGridItem(
      key: key ?? this.key,
      label: label ?? this.label,
      value: value ?? this.value,
      span: span ?? this.span,
      rowSpan: rowSpan ?? this.rowSpan,
      labelWidthRatio: labelWidthRatio ?? this.labelWidthRatio,
      visible: visible ?? this.visible,
      authorizedVisible: authorizedVisible ?? this.authorizedVisible,
      alignment: alignment ?? this.alignment,
      labelBold: labelBold ?? this.labelBold,
    );
  }
}

/// 子表双层分组表头定义。
class PrintTableHeaderGroup {
  const PrintTableHeaderGroup({
    required this.title,
    required this.columnKeys,
    this.alignment = PrintTextAlignment.center,
  });

  final String title;
  final List<String> columnKeys;
  final PrintTextAlignment alignment;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'title': title,
    'columnKeys': columnKeys,
    'alignment': alignment.name,
  };

  factory PrintTableHeaderGroup.fromJson(Map<String, dynamic> json) {
    final List<String> keys = <String>[];
    final Object? raw = json['columnKeys'];
    if (raw is List) {
      for (final Object? item in raw) {
        if (item != null) keys.add(item.toString());
      }
    }
    return PrintTableHeaderGroup(
      title: json['title']?.toString() ?? '',
      columnKeys: keys,
      alignment: PrintTextAlignment.values.firstWhere(
        (PrintTextAlignment e) => e.name == json['alignment'],
        orElse: () => PrintTextAlignment.center,
      ),
    );
  }
}

/// 子表列定义。
class PrintTableColumn {
  const PrintTableColumn({
    required this.key,
    required this.title,
    this.widthFlex = 1.0,
    this.alignment = PrintTextAlignment.left,
    this.visible = true,
    this.authorizedVisible = true,
    this.enableSummary = false,
    this.summaryMode = PrintSummaryMode.sum,
    this.summaryPrecision = 2,
    this.summaryPrefix,
    this.summarySuffix,
    this.customSummaryText,
    this.useThousandsInSummary = true,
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
  final String? summaryPrefix;
  final String? summarySuffix;
  final String? customSummaryText;
  final bool useThousandsInSummary;

  bool get effectiveVisible => authorizedVisible && visible;

  PrintTableColumn copyWith({
    String? key,
    String? title,
    double? widthFlex,
    PrintTextAlignment? alignment,
    bool? visible,
    bool? authorizedVisible,
    bool? enableSummary,
    PrintSummaryMode? summaryMode,
    int? summaryPrecision,
    String? summaryPrefix,
    String? summarySuffix,
    String? customSummaryText,
    bool? useThousandsInSummary,
  }) {
    return PrintTableColumn(
      key: key ?? this.key,
      title: title ?? this.title,
      widthFlex: widthFlex ?? this.widthFlex,
      alignment: alignment ?? this.alignment,
      visible: visible ?? this.visible,
      authorizedVisible: authorizedVisible ?? this.authorizedVisible,
      enableSummary: enableSummary ?? this.enableSummary,
      summaryMode: summaryMode ?? this.summaryMode,
      summaryPrecision: summaryPrecision ?? this.summaryPrecision,
      summaryPrefix: summaryPrefix ?? this.summaryPrefix,
      summarySuffix: summarySuffix ?? this.summarySuffix,
      customSummaryText: customSummaryText ?? this.customSummaryText,
      useThousandsInSummary:
          useThousandsInSummary ?? this.useThousandsInSummary,
    );
  }
}

/// 子表数据行。
class PrintTableRow {
  const PrintTableRow({
    required this.cells,
    this.rawValues = const <String, Object?>{},
    this.highlighted = false,
    this.rowId,
  });

  final Map<String, PrintCellValue> cells;
  final Map<String, Object?> rawValues;
  final bool highlighted;
  final String? rowId;
}

/// 审批记录表列定义。
class PrintApprovalColumn {
  const PrintApprovalColumn({
    required this.key,
    required this.title,
    this.widthFlex = 1.0,
    this.visible = true,
    this.alignment = PrintTextAlignment.left,
  });

  final String key;
  final String title;
  final double widthFlex;
  final bool visible;
  final PrintTextAlignment alignment;

  /// 标准 6 列（对齐 WJC 与施企云审批记录表）。
  static const List<PrintApprovalColumn> defaultColumns = <PrintApprovalColumn>[
    PrintApprovalColumn(
      key: 'nodeName',
      title: '节点名称',
      widthFlex: 1.2,
    ),
    PrintApprovalColumn(
      key: 'approver',
      title: '操作人员',
      widthFlex: 1.0,
    ),
    PrintApprovalColumn(
      key: 'time',
      title: '操作时间',
      widthFlex: 1.4,
    ),
    PrintApprovalColumn(
      key: 'action',
      title: '执行动作',
      widthFlex: 0.9,
      alignment: PrintTextAlignment.center,
    ),
    PrintApprovalColumn(
      key: 'opinion',
      title: '审批意见',
      widthFlex: 1.8,
    ),
    PrintApprovalColumn(
      key: 'signature',
      title: '签名',
      widthFlex: 1.1,
      alignment: PrintTextAlignment.center,
    ),
  ];

  PrintApprovalColumn copyWith({
    String? key,
    String? title,
    double? widthFlex,
    bool? visible,
    PrintTextAlignment? alignment,
  }) {
    return PrintApprovalColumn(
      key: key ?? this.key,
      title: title ?? this.title,
      widthFlex: widthFlex ?? this.widthFlex,
      visible: visible ?? this.visible,
      alignment: alignment ?? this.alignment,
    );
  }
}

/// 单条审批记录。
class PrintApprovalRecord {
  const PrintApprovalRecord({
    required this.nodeName,
    required this.approver,
    this.time,
    this.actionCode,
    this.actionLabel,
    this.opinion,
    this.signature,
    this.extra = const <String, Object?>{},
  });

  final String nodeName;
  final String approver;
  final Object? time;
  final Object? actionCode;
  final String? actionLabel;
  final String? opinion;
  final PrintImageSource? signature;
  final Map<String, Object?> extra;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'nodeName': nodeName,
    'approver': approver,
    if (time != null) 'time': time is DateTime ? (time as DateTime).toIso8601String() : time,
    if (actionCode != null) 'actionCode': actionCode,
    if (actionLabel != null) 'actionLabel': actionLabel,
    if (opinion != null) 'opinion': opinion,
    if (signature != null) 'signature': signature!.toJson(),
    if (extra.isNotEmpty) 'extra': extra,
  };

  factory PrintApprovalRecord.fromJson(Map<String, dynamic> json) {
    PrintImageSource? sig;
    final Object? rawSig = json['signature'] ?? json['signImg'];
    if (rawSig is Map<String, dynamic>) {
      sig = PrintImageSource.fromJson(rawSig);
    } else if (rawSig is String && rawSig.trim().isNotEmpty) {
      sig = PrintImageSource.url(rawSig.trim());
    }
    return PrintApprovalRecord(
      nodeName: (json['nodeName'] ?? '').toString(),
      approver: (json['approver'] ?? json['userName'] ?? '').toString(),
      time: json['time'] ?? json['handleTime'],
      actionCode: json['actionCode'] ?? json['handleStatus'],
      actionLabel: json['actionLabel']?.toString(),
      opinion: (json['opinion'] ?? json['handleOpinion'])?.toString(),
      signature: sig,
      extra: json['extra'] is Map
          ? Map<String, Object?>.from(json['extra'] as Map)
          : const <String, Object?>{},
    );
  }
}

/// 单据末尾制单/审核/签字栏项。
class PrintFooterItem {
  const PrintFooterItem({
    required this.key,
    required this.label,
    required this.value,
    this.span = 8,
    this.visible = true,
  });

  final String key;
  final String label;
  final PrintCellValue value;
  final int span;
  final bool visible;

  PrintFooterItem copyWith({
    String? key,
    String? label,
    PrintCellValue? value,
    int? span,
    bool? visible,
  }) {
    return PrintFooterItem(
      key: key ?? this.key,
      label: label ?? this.label,
      value: value ?? this.value,
      span: span ?? this.span,
      visible: visible ?? this.visible,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'key': key,
    'label': label,
    'value': value.plainText,
    'span': span,
    'visible': visible,
  };

  factory PrintFooterItem.fromJson(Map<String, dynamic> json) {
    return PrintFooterItem(
      key: (json['key'] ?? json['label'] ?? '').toString(),
      label: (json['label'] ?? '').toString(),
      value: PrintTextCell.fromDynamic(json['value']),
      span: ((json['span'] as num?)?.toInt() ?? 8).clamp(1, 24),
      visible: json['visible'] as bool? ?? true,
    );
  }
}

/// 合并单元格矢量网格中的单个格子（供 [PrintSpanGridBlock] 与 HTML `<table>` 编译器使用）。
class PrintSpanGridCell {
  const PrintSpanGridCell({
    required this.value,
    this.colSpan = 1,
    this.rowSpan = 1,
    this.nestedBlocks,
    this.backgroundColorHex,
    this.textColorHex,
    this.borderColorHex,
    this.hasBorder = true,
    this.paddingHorizontal,
    this.paddingLeft,
    this.paddingRight,
    this.paddingVertical,
    this.alignment,
    this.verticalAlignment = PrintVerticalAlignment.middle,
    this.isHeader = false,
  });

  final PrintCellValue value;
  final int colSpan;
  final int rowSpan;

  /// 当单元格内包含嵌套块（如 HTML 嵌套 `<table>` 或多段落）时填充。
  final List<PrintBlock>? nestedBlocks;

  final String? backgroundColorHex;
  final String? textColorHex;
  final String? borderColorHex;
  final bool hasBorder;
  final double? paddingHorizontal;
  final double? paddingLeft;
  final double? paddingRight;
  final double? paddingVertical;
  final PrintTextAlignment? alignment;
  final PrintVerticalAlignment verticalAlignment;
  final bool isHeader;
}

/// 合并单元格矢量网格的行。
class PrintSpanGridRow {
  const PrintSpanGridRow({
    required this.cells,
    this.isHeader = false,
    this.minHeight,
    this.backgroundColorHex,
  });

  final List<PrintSpanGridCell> cells;
  final bool isHeader;
  final double? minHeight;
  final String? backgroundColorHex;
}

/// 强类型声明式文档区块（密封类，每块必带唯一 [id] 与 [visible]，彻底消除多子表覆盖）。
sealed class PrintBlock {
  const PrintBlock({
    required this.id,
    this.visible = true,
  });

  /// 区块在文档内的唯一标识。
  final String id;

  /// 区块是否参与渲染。
  final bool visible;

  /// 用于配置面板展示的可读标题。
  String get displayName;

  /// 返回修改 [visible] 后的副本。
  PrintBlock copyWithVisibility(bool visible);
}

/// 单据顶部抬头区块（Logo、公司全称、主/副标题、右上角二维码/条码、元数据副行）。
final class PrintHeaderBlock extends PrintBlock {
  const PrintHeaderBlock({
    required super.id,
    super.visible = true,
    this.logo,
    this.companyName,
    required this.title,
    this.subtitle,
    this.barcode,
    this.metaItems = const <PrintGridItem>[],
    this.showBottomDivider = true,
  });

  final PrintImageSource? logo;
  final String? companyName;
  final String title;
  final String? subtitle;
  final PrintBarcodeSpec? barcode;
  final List<PrintGridItem> metaItems;
  final bool showBottomDivider;

  @override
  String get displayName => title.isEmpty ? '单据抬头' : title;

  @override
  PrintHeaderBlock copyWithVisibility(bool visible) =>
      copyWith(visible: visible);

  PrintHeaderBlock copyWith({
    String? id,
    bool? visible,
    PrintImageSource? logo,
    bool clearLogo = false,
    String? companyName,
    bool clearCompanyName = false,
    String? title,
    String? subtitle,
    PrintBarcodeSpec? barcode,
    bool clearBarcode = false,
    List<PrintGridItem>? metaItems,
    bool? showBottomDivider,
  }) {
    return PrintHeaderBlock(
      id: id ?? this.id,
      visible: visible ?? this.visible,
      logo: clearLogo ? null : (logo ?? this.logo),
      companyName: clearCompanyName ? null : (companyName ?? this.companyName),
      title: title ?? this.title,
      subtitle: subtitle ?? this.subtitle,
      barcode: clearBarcode ? null : (barcode ?? this.barcode),
      metaItems: metaItems ?? this.metaItems,
      showBottomDivider: showBottomDivider ?? this.showBottomDivider,
    );
  }
}

/// 分组标题条（样式随主题自动切换左蓝竖条或灰底条）。
final class PrintSectionBlock extends PrintBlock {
  const PrintSectionBlock({
    required super.id,
    required this.title,
    super.visible = true,
    this.subtitle,
  });

  final String title;
  final String? subtitle;

  @override
  String get displayName => title;

  @override
  PrintSectionBlock copyWithVisibility(bool visible) =>
      copyWith(visible: visible);

  PrintSectionBlock copyWith({
    String? id,
    bool? visible,
    String? title,
    String? subtitle,
  }) {
    return PrintSectionBlock(
      id: id ?? this.id,
      visible: visible ?? this.visible,
      title: title ?? this.title,
      subtitle: subtitle ?? this.subtitle,
    );
  }
}

/// 24 栅格主表信息区块。
final class PrintGridBlock extends PrintBlock {
  const PrintGridBlock({
    required super.id,
    required this.items,
    super.visible = true,
    this.title,
    this.showTitle = false,
    this.columns = 24,
    this.showBorder = true,
    this.fillEmptyRowCells = true,
    this.mergeTrailingCell = true,
    this.labelWidthRatio = 0.35,
  });

  final String? title;
  final bool showTitle;
  final List<PrintGridItem> items;
  final int columns;
  final bool showBorder;
  final bool fillEmptyRowCells;

  /// 当某行末尾存在剩余栅格时（如 2 列最后一行仅剩 1 字段、3 列剩余 1~2 字段），
  /// 自动将行尾字段的值单元格向右合并占满整行，消除孤立空白格。
  final bool mergeTrailingCell;

  final double labelWidthRatio;

  @override
  String get displayName => (title != null && title!.isNotEmpty) ? title! : '主表信息';

  @override
  PrintGridBlock copyWithVisibility(bool visible) => copyWith(visible: visible);

  PrintGridBlock copyWith({
    String? id,
    bool? visible,
    String? title,
    bool? showTitle,
    List<PrintGridItem>? items,
    int? columns,
    bool? showBorder,
    bool? fillEmptyRowCells,
    bool? mergeTrailingCell,
    double? labelWidthRatio,
  }) {
    return PrintGridBlock(
      id: id ?? this.id,
      visible: visible ?? this.visible,
      title: title ?? this.title,
      showTitle: showTitle ?? this.showTitle,
      items: items ?? this.items,
      columns: columns ?? this.columns,
      showBorder: showBorder ?? this.showBorder,
      fillEmptyRowCells: fillEmptyRowCells ?? this.fillEmptyRowCells,
      mergeTrailingCell: mergeTrailingCell ?? this.mergeTrailingCell,
      labelWidthRatio: labelWidthRatio ?? this.labelWidthRatio,
    );
  }
}

/// 明细宽表溢出排版策略。
enum PrintTableOverflowMode {
  /// 默认单表自适应：始终输出一张完整子表与唯一表头（仅跨页时在页顶重复一次），
  /// 自动按列内容分配比例并随列数自适应字号与内边距。
  autoFit,

  /// 超宽分带（可选）：列数超出纸宽舒适阈值时自动按列拆分为多个水平带（每带保留首列作行锚点）。
  splitBands,
}

/// 多子表明细区块（支持双层分组表头、真跨页重复表头、序号列、定点合计、斑马纹）。
final class PrintTableBlock extends PrintBlock {
  const PrintTableBlock({
    required super.id,
    required this.columns,
    required this.rows,
    super.visible = true,
    this.title,
    this.showTitle = true,
    this.showIndexColumn = true,
    this.indexColumnTitle = '序号',
    this.indexColumnWidthFlex = 0.65,
    this.repeatHeader = true,
    this.headerGroups = const <PrintTableHeaderGroup>[],
    this.showSummaryRow = false,
    this.summaryRowTitle = '合计',
    this.striped = true,
    this.showBorder = true,
    this.emptyText = '暂无明细数据',
    this.overflowMode = PrintTableOverflowMode.autoFit,
    this.summarySourceRows,
  });

  final String? title;
  final bool showTitle;
  final bool showIndexColumn;
  final String indexColumnTitle;
  final double indexColumnWidthFlex;
  final bool repeatHeader;
  final List<PrintTableHeaderGroup> headerGroups;
  final List<PrintTableColumn> columns;
  final List<PrintTableRow> rows;
  final bool showSummaryRow;
  final String summaryRowTitle;
  final bool striped;
  final bool showBorder;
  final String emptyText;

  /// 超宽明细表排版策略（默认单表自适应，始终仅有一个表头）。
  final PrintTableOverflowMode overflowMode;

  /// 可选全量合计数据源（工作台抽样预览前 N 行时保留完整行数用于精确 `BigInt` 合计）。
  final List<PrintTableRow>? summarySourceRows;

  @override
  String get displayName => (title != null && title!.isNotEmpty) ? title! : '明细表 ($id)';

  @override
  PrintTableBlock copyWithVisibility(bool visible) =>
      copyWith(visible: visible);

  PrintTableBlock copyWith({
    String? id,
    bool? visible,
    String? title,
    bool? showTitle,
    bool? showIndexColumn,
    String? indexColumnTitle,
    double? indexColumnWidthFlex,
    bool? repeatHeader,
    List<PrintTableHeaderGroup>? headerGroups,
    List<PrintTableColumn>? columns,
    List<PrintTableRow>? rows,
    bool? showSummaryRow,
    String? summaryRowTitle,
    bool? striped,
    bool? showBorder,
    String? emptyText,
    PrintTableOverflowMode? overflowMode,
    List<PrintTableRow>? summarySourceRows,
  }) {
    return PrintTableBlock(
      id: id ?? this.id,
      visible: visible ?? this.visible,
      title: title ?? this.title,
      showTitle: showTitle ?? this.showTitle,
      showIndexColumn: showIndexColumn ?? this.showIndexColumn,
      indexColumnTitle: indexColumnTitle ?? this.indexColumnTitle,
      indexColumnWidthFlex: indexColumnWidthFlex ?? this.indexColumnWidthFlex,
      repeatHeader: repeatHeader ?? this.repeatHeader,
      headerGroups: headerGroups ?? this.headerGroups,
      columns: columns ?? this.columns,
      rows: rows ?? this.rows,
      showSummaryRow: showSummaryRow ?? this.showSummaryRow,
      summaryRowTitle: summaryRowTitle ?? this.summaryRowTitle,
      striped: striped ?? this.striped,
      showBorder: showBorder ?? this.showBorder,
      emptyText: emptyText ?? this.emptyText,
      overflowMode: overflowMode ?? this.overflowMode,
      summarySourceRows: summarySourceRows ?? this.summarySourceRows,
    );
  }
}

/// 审批流记录表区块。
final class PrintApprovalBlock extends PrintBlock {
  const PrintApprovalBlock({
    required super.id,
    required this.records,
    super.visible = true,
    this.title = '审批记录',
    this.showTitle = true,
    this.columns = PrintApprovalColumn.defaultColumns,
    this.showBorder = true,
    this.repeatHeader = true,
    this.emptyText = '暂无审批记录',
  });

  final String title;
  final bool showTitle;
  final List<PrintApprovalColumn> columns;
  final List<PrintApprovalRecord> records;
  final bool showBorder;
  final bool repeatHeader;
  final String emptyText;

  @override
  String get displayName => title.isEmpty ? '审批记录' : title;

  @override
  PrintApprovalBlock copyWithVisibility(bool visible) =>
      copyWith(visible: visible);

  PrintApprovalBlock copyWith({
    String? id,
    bool? visible,
    String? title,
    bool? showTitle,
    List<PrintApprovalColumn>? columns,
    List<PrintApprovalRecord>? records,
    bool? showBorder,
    bool? repeatHeader,
    String? emptyText,
  }) {
    return PrintApprovalBlock(
      id: id ?? this.id,
      visible: visible ?? this.visible,
      title: title ?? this.title,
      showTitle: showTitle ?? this.showTitle,
      columns: columns ?? this.columns,
      records: records ?? this.records,
      showBorder: showBorder ?? this.showBorder,
      repeatHeader: repeatHeader ?? this.repeatHeader,
      emptyText: emptyText ?? this.emptyText,
    );
  }
}

/// 图片画廊与非图片附件清单区块。
final class PrintGalleryBlock extends PrintBlock {
  const PrintGalleryBlock({
    required super.id,
    required this.attachments,
    super.visible = true,
    this.title = '附件与图片',
    this.showTitle = true,
    this.imagesPerRow = 3,
    this.imageHeight = 110,
    this.showFileList = true,
    this.showBorder = true,
  });

  final String title;
  final bool showTitle;
  final List<PrintAttachmentItem> attachments;
  final int imagesPerRow;
  final double imageHeight;
  final bool showFileList;
  final bool showBorder;

  @override
  String get displayName => title.isEmpty ? '附件与图片' : title;

  @override
  PrintGalleryBlock copyWithVisibility(bool visible) =>
      copyWith(visible: visible);

  PrintGalleryBlock copyWith({
    String? id,
    bool? visible,
    String? title,
    bool? showTitle,
    List<PrintAttachmentItem>? attachments,
    int? imagesPerRow,
    double? imageHeight,
    bool? showFileList,
    bool? showBorder,
  }) {
    return PrintGalleryBlock(
      id: id ?? this.id,
      visible: visible ?? this.visible,
      title: title ?? this.title,
      showTitle: showTitle ?? this.showTitle,
      attachments: attachments ?? this.attachments,
      imagesPerRow: imagesPerRow ?? this.imagesPerRow,
      imageHeight: imageHeight ?? this.imageHeight,
      showFileList: showFileList ?? this.showFileList,
      showBorder: showBorder ?? this.showBorder,
    );
  }
}

/// 单据末尾制单/审核/签字/声明区块。
final class PrintFooterBlock extends PrintBlock {
  const PrintFooterBlock({
    required super.id,
    required this.items,
    super.visible = true,
    this.columns = 24,
    this.showBorder = true,
    this.outerBorderOnly = true,
    this.declarationText,
  });

  final List<PrintFooterItem> items;
  final int columns;
  final bool showBorder;
  final bool outerBorderOnly;
  final String? declarationText;

  @override
  String get displayName => '页脚签字栏';

  @override
  PrintFooterBlock copyWithVisibility(bool visible) =>
      copyWith(visible: visible);

  PrintFooterBlock copyWith({
    String? id,
    bool? visible,
    List<PrintFooterItem>? items,
    int? columns,
    bool? showBorder,
    bool? outerBorderOnly,
    String? declarationText,
  }) {
    return PrintFooterBlock(
      id: id ?? this.id,
      visible: visible ?? this.visible,
      items: items ?? this.items,
      columns: columns ?? this.columns,
      showBorder: showBorder ?? this.showBorder,
      outerBorderOnly: outerBorderOnly ?? this.outerBorderOnly,
      declarationText: declarationText ?? this.declarationText,
    );
  }
}

/// 支持任意 `colspan`/`rowspan` 与嵌套表的通用矢量网格区块。
final class PrintSpanGridBlock extends PrintBlock {
  const PrintSpanGridBlock({
    required super.id,
    required this.columnWeights,
    required this.rows,
    super.visible = true,
    this.showBorder = true,
    this.collapseOuterBorder = false,
    this.borderColorHex,
    this.repeatHeader = true,
    this.roundedOuterBorder = false,
  });

  final List<double> columnWeights;
  final List<PrintSpanGridRow> rows;
  final bool showBorder;
  final bool collapseOuterBorder;
  final String? borderColorHex;
  final bool repeatHeader;
  final bool roundedOuterBorder;

  @override
  String get displayName => '自定义网格 ($id)';

  @override
  PrintSpanGridBlock copyWithVisibility(bool visible) =>
      copyWith(visible: visible);

  PrintSpanGridBlock copyWith({
    String? id,
    bool? visible,
    List<double>? columnWeights,
    List<PrintSpanGridRow>? rows,
    bool? showBorder,
    bool? collapseOuterBorder,
    String? borderColorHex,
    bool? repeatHeader,
    bool? roundedOuterBorder,
  }) {
    return PrintSpanGridBlock(
      id: id ?? this.id,
      visible: visible ?? this.visible,
      columnWeights: columnWeights ?? this.columnWeights,
      rows: rows ?? this.rows,
      showBorder: showBorder ?? this.showBorder,
      collapseOuterBorder: collapseOuterBorder ?? this.collapseOuterBorder,
      borderColorHex: borderColorHex ?? this.borderColorHex,
      repeatHeader: repeatHeader ?? this.repeatHeader,
      roundedOuterBorder: roundedOuterBorder ?? this.roundedOuterBorder,
    );
  }
}

/// 由 [HtmlTemplateCompiler] 编译得到的高保真矢量富文本块容器。
final class PrintRichHtmlBlock extends PrintBlock {
  const PrintRichHtmlBlock({
    required super.id,
    required this.blocks,
    super.visible = true,
    this.sourceHtml,
    this.pageSetupOverride,
  });

  final List<PrintBlock> blocks;
  final String? sourceHtml;
  final PrintPageSetup? pageSetupOverride;

  @override
  String get displayName => '富文本模板区块';

  @override
  PrintRichHtmlBlock copyWithVisibility(bool visible) =>
      copyWith(visible: visible);

  PrintRichHtmlBlock copyWith({
    String? id,
    bool? visible,
    List<PrintBlock>? blocks,
    String? sourceHtml,
    PrintPageSetup? pageSetupOverride,
  }) {
    return PrintRichHtmlBlock(
      id: id ?? this.id,
      visible: visible ?? this.visible,
      blocks: blocks ?? this.blocks,
      sourceHtml: sourceHtml ?? this.sourceHtml,
      pageSetupOverride: pageSetupOverride ?? this.pageSetupOverride,
    );
  }
}

/// 矢量段落/标题/列表项区块。
final class PrintParagraphBlock extends PrintBlock {
  const PrintParagraphBlock({
    required super.id,
    required this.spans,
    super.visible = true,
    this.alignment = PrintTextAlignment.left,
    this.headingLevel = 0,
    this.marginTop = 2,
    this.marginBottom = 4,
    this.indentLeft = 0,
    this.bulletText,
  });

  final List<PrintRichSpan> spans;
  final PrintTextAlignment alignment;

  /// 0 表示普通段落，1..6 对应 HTML `h1`..`h6`。
  final int headingLevel;

  final double marginTop;
  final double marginBottom;
  final double indentLeft;
  final String? bulletText;

  String get plainText => spans.map((PrintRichSpan s) => s.text).join();

  @override
  String get displayName =>
      plainText.isEmpty ? '文本段落' : (plainText.length > 16 ? '${plainText.substring(0, 16)}...' : plainText);

  @override
  PrintParagraphBlock copyWithVisibility(bool visible) =>
      copyWith(visible: visible);

  PrintParagraphBlock copyWith({
    String? id,
    bool? visible,
    List<PrintRichSpan>? spans,
    PrintTextAlignment? alignment,
    int? headingLevel,
    double? marginTop,
    double? marginBottom,
    double? indentLeft,
    String? bulletText,
  }) {
    return PrintParagraphBlock(
      id: id ?? this.id,
      visible: visible ?? this.visible,
      spans: spans ?? this.spans,
      alignment: alignment ?? this.alignment,
      headingLevel: headingLevel ?? this.headingLevel,
      marginTop: marginTop ?? this.marginTop,
      marginBottom: marginBottom ?? this.marginBottom,
      indentLeft: indentLeft ?? this.indentLeft,
      bulletText: bulletText ?? this.bulletText,
    );
  }
}

/// 水平分隔线区块。
final class PrintDividerBlock extends PrintBlock {
  const PrintDividerBlock({
    required super.id,
    super.visible = true,
    this.thickness = 0.75,
    this.colorHex,
    this.marginVertical = 6,
    this.doubleLine = false,
  });

  final double thickness;
  final String? colorHex;
  final double marginVertical;
  final bool doubleLine;

  @override
  String get displayName => '分隔线';

  @override
  PrintDividerBlock copyWithVisibility(bool visible) =>
      PrintDividerBlock(
        id: id,
        visible: visible,
        thickness: thickness,
        colorHex: colorHex,
        marginVertical: marginVertical,
        doubleLine: doubleLine,
      );
}

/// 强制分页符区块。
final class PrintPageBreakBlock extends PrintBlock {
  const PrintPageBreakBlock({
    required super.id,
    super.visible = true,
  });

  @override
  String get displayName => '强制分页符';

  @override
  PrintPageBreakBlock copyWithVisibility(bool visible) =>
      PrintPageBreakBlock(id: id, visible: visible);
}
