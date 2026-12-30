import '../ir/print_block.dart';
import '../ir/print_document.dart';
import '../ir/print_page_setup.dart';
import 'print_layout_preset.dart';

/// 施企云 `web_framework` 打印模板（`/basic/print/model/*` 的 `printContent` JSON）双向编解码器。
///
/// 彻底对齐真实 `web_framework` 协议（`printComponentsConfig.js`）并兼容历史变体：
/// - `printing.{isPortrait, borderList}`（纸张方向与 `'01'`..`'04'`/`'main'`..`'footer'` 分区域边框）
/// - `printMainList`（表头与审批开关项：`companyFullName`/`title`/`logoShow`/`approvalRecord`/`enableWatermark`）
/// - `masterDataList`（主表字段显隐、排序 `sorts`、栅格宽 `width`、`labelWidth` 与自定义字段 `statusCode != '01'`；若缺失则安全回退 `printMainList` 非表头项）
/// - `list`（多子表数组：兼容 `valueCode`/`id`/`tableCode`/`key` 与 `tableList`/`columns`/`columnList`）
/// - `approvalRecordList`（审批记录表列显隐、排序、列宽与 `autograph`/`assigneeName`/`executeDate`/`approval`/`comment` 双向别名）
/// - `printFooterList`（单据末尾页脚栏显隐、排序、栅格宽与自定义项）
class WebFrameworkTemplateCodec {
  const WebFrameworkTemplateCodec();

  static const Set<String> _headerControlCodes = <String>{
    'companyFullName',
    'title',
    'logoShow',
    'approvalRecord',
    'enableWatermark',
  };

  /// 解析 `web_framework` 的 `printContent` JSON 为统一 [PrintLayoutPreset]。
  PrintLayoutPreset decode(
    Map<String, dynamic> printContent, {
    String id = 'web_framework',
    String name = '施企云模板',
    String mainBlockId = 'main_grid',
    String approvalBlockId = 'approval',
    String footerBlockId = 'footer',
  }) {
    final Map<String, dynamic> printing = _asMap(printContent['printing']);
    final bool isPortrait = _parseBool(printing['isPortrait'], fallback: true);
    final PrintBorderRegions borderRegions = _decodeBorderList(
      printing['borderList'],
    );

    // 1. 解析 printMainList 表头控制项（companyFullName / title / logoShow / approvalRecord）
    final List<Map<String, dynamic>> rawPrintMainList = _asMapList(
      printContent['printMainList'],
    );
    final List<Map<String, dynamic>> rawMasterDataList = _asMapList(
      printContent['masterDataList'],
    );

    String? companyNameOverride;
    bool? showCompanyName;
    String? titleOverride;
    bool? showHeaderLogo;
    bool? showApprovalRecord;

    for (final Map<String, dynamic> item in rawPrintMainList) {
      final String code = _extractKey(item);
      if (code.isEmpty) continue;
      final bool show = _parseBool(
        item['show'] ?? item['visible'] ?? item['checked'],
        fallback: true,
      );
      final String? valueStr = item['columnValue']?.toString().trim();
      switch (code) {
        case 'companyFullName':
          showCompanyName = show;
          if (valueStr != null && valueStr.isNotEmpty) {
            companyNameOverride = valueStr;
          }
        case 'title':
          if (show && valueStr != null && valueStr.isNotEmpty) {
            titleOverride = valueStr;
          }
        case 'logoShow':
          showHeaderLogo = show;
        case 'approvalRecord':
          showApprovalRecord = show;
      }
    }

    final List<PrintBlockPreset> blockPresets = <PrintBlockPreset>[];
    int blockOrder = 0;

    // 2. 主表字段：优先 masterDataList；缺失时仅从 printMainList 提取非表头控制项保持向后兼容
    final List<Map<String, dynamic>> mainItems = rawMasterDataList.isNotEmpty
        ? rawMasterDataList
        : rawPrintMainList
            .where(
              (Map<String, dynamic> item) =>
                  !_headerControlCodes.contains(_extractKey(item)),
            )
            .toList();

    double? mainLabelWidthRatio;
    if (mainItems.isNotEmpty) {
      final ({PrintBlockPreset preset, double? labelWidthRatio}) mainDecoded =
          _decodeFieldBlock(
            id: mainBlockId,
            order: blockOrder++,
            items: mainItems,
            showBorder: borderRegions.main,
          );
      blockPresets.add(mainDecoded.preset);
      mainLabelWidthRatio = mainDecoded.labelWidthRatio;
    }

    // 3. 多子表（每张子表按 valueCode / id / tableCode / key 独立隔离，防串表）
    final List<Map<String, dynamic>> subtables = _asMapList(
      printContent['list'],
    );
    for (int i = 0; i < subtables.length; i++) {
      final Map<String, dynamic> sub = subtables[i];
      final String subId =
          (sub['valueCode'] ??
                  sub['id'] ??
                  sub['tableCode'] ??
                  sub['key'] ??
                  'subtable_$i')
              .toString()
              .trim();
      final bool subVisible = _parseBool(
        sub['show'] ?? sub['visible'] ?? sub['checked'],
        fallback: true,
      );
      final List<Map<String, dynamic>> cols = _sortByOrder(
        _asMapList(
          sub['tableList'] ??
              sub['columns'] ??
              sub['columnList'] ??
              sub['children'] ??
              sub['fields'],
        ),
      );
      final List<String> colOrder = <String>[];
      final Set<String> hiddenCols = <String>{};
      final Map<String, double> colWidths = <String, double>{};

      for (final Map<String, dynamic> col in cols) {
        final String key = _extractKey(col);
        if (key.isEmpty) continue;
        colOrder.add(key);
        final bool colVisible = _parseBool(
          col['show'] ?? col['visible'] ?? col['checked'],
          fallback: true,
        );
        if (!colVisible) {
          hiddenCols.add(key);
        }
        final double? width = _parseDouble(col['width'] ?? col['widthFlex']);
        if (width != null && width > 0) {
          colWidths[key] = width;
        }
      }

      blockPresets.add(
        PrintBlockPreset(
          id: subId.isEmpty ? 'subtable_$i' : subId,
          visible: subVisible,
          order: blockOrder++,
          showBorder: borderRegions.table,
          columnOrder: colOrder.isEmpty ? null : colOrder,
          hiddenColumns: hiddenCols,
          columnWidthFlex: colWidths,
        ),
      );
    }

    // 4. 审批记录列（双向别名归一 + 尊重 printMainList.approvalRecord.show）
    final List<Map<String, dynamic>> approvalCols = _sortByOrder(
      _asMapList(printContent['approvalRecordList']),
    );
    if (approvalCols.isNotEmpty) {
      final List<String> colOrder = <String>[];
      final Set<String> hiddenCols = <String>{};
      final Map<String, double> colWidths = <String, double>{};
      for (final Map<String, dynamic> col in approvalCols) {
        final String rawKey = _extractKey(col);
        if (rawKey.isEmpty) continue;
        final String key = PrintLayoutPreset.normalizeApprovalColumnKey(rawKey);
        colOrder.add(key);
        final bool visible = _parseBool(
          col['show'] ?? col['visible'] ?? col['checked'],
          fallback: true,
        );
        if (!visible) hiddenCols.add(key);
        final double? width = _parseDouble(col['width'] ?? col['widthFlex']);
        if (width != null && width > 0) {
          colWidths[key] = width;
        }
      }
      final bool approvalVisible =
          (showApprovalRecord ?? true) && (colOrder.length > hiddenCols.length);
      blockPresets.add(
        PrintBlockPreset(
          id: approvalBlockId,
          visible: approvalVisible,
          order: blockOrder++,
          showBorder: borderRegions.approval,
          columnOrder: colOrder,
          hiddenColumns: hiddenCols,
          columnWidthFlex: colWidths,
        ),
      );
    } else if (showApprovalRecord == false) {
      blockPresets.add(
        PrintBlockPreset(
          id: approvalBlockId,
          visible: false,
          order: blockOrder++,
          showBorder: borderRegions.approval,
        ),
      );
    }

    // 5. 页脚栏
    final List<Map<String, dynamic>> footerItems = _asMapList(
      printContent['printFooterList'],
    );
    if (footerItems.isNotEmpty) {
      final ({PrintBlockPreset preset, double? labelWidthRatio}) footerDecoded =
          _decodeFieldBlock(
            id: footerBlockId,
            order: blockOrder++,
            items: footerItems,
            showBorder: borderRegions.footer,
          );
      blockPresets.add(footerDecoded.preset);
    }

    return PrintLayoutPreset(
      id: id,
      name: name,
      pageSetup: PrintPageSetup.a4(
        orientation:
            isPortrait ? PrintOrientation.portrait : PrintOrientation.landscape,
      ),
      borderRegions: borderRegions,
      titleOverride: titleOverride,
      companyNameOverride: companyNameOverride,
      showCompanyName: showCompanyName,
      showHeaderLogo: showHeaderLogo,
      mainLabelWidthRatio: mainLabelWidthRatio,
      blocks: blockPresets,
    );
  }

  /// 将统一 [PrintLayoutPreset] 导出回施企云 `printContent` JSON 格式。
  Map<String, dynamic> encode(
    PrintLayoutPreset preset, {
    PrintDocument? sourceDocument,
    String mainBlockId = 'main_grid',
    String approvalBlockId = 'approval',
    String footerBlockId = 'footer',
  }) {
    final PrintBorderRegions regions =
        preset.borderRegions ?? const PrintBorderRegions();
    final List<String> borderList = <String>[
      if (regions.main) '01',
      if (regions.table) '02',
      if (regions.approval) '03',
      if (regions.footer) '04',
    ];

    final bool isPortrait =
        (preset.pageSetup?.orientation ?? PrintOrientation.portrait) ==
        PrintOrientation.portrait;

    final Map<String, PrintBlock> docBlocks = <String, PrintBlock>{
      if (sourceDocument != null)
        for (final PrintBlock b in sourceDocument.blocks) b.id: b,
    };

    PrintBlockPreset? approvalPreset;
    final List<Map<String, dynamic>> masterDataList = <Map<String, dynamic>>[];
    final List<Map<String, dynamic>> subtables = <Map<String, dynamic>>[];
    final List<Map<String, dynamic>> approvalRecordList =
        <Map<String, dynamic>>[];
    final List<Map<String, dynamic>> printFooterList = <Map<String, dynamic>>[];

    final int labelWidthPx = preset.mainLabelWidthRatio != null
        ? (preset.mainLabelWidthRatio!.clamp(0.18, 0.55) * 400.0).round()
        : 140;

    for (final PrintBlockPreset bp in preset.blocks) {
      final PrintBlock? src = docBlocks[bp.id];
      final bool isMain = bp.id == mainBlockId || src is PrintGridBlock;
      final bool isApproval =
          bp.id == approvalBlockId || src is PrintApprovalBlock;
      final bool isFooter = bp.id == footerBlockId || src is PrintFooterBlock;
      final bool isTable =
          src is PrintTableBlock ||
          (!isMain && !isApproval && !isFooter && bp.columnOrder != null);

      if (isMain && bp.fieldOrder != null) {
        final Map<String, PrintCustomFieldSpec> customMap =
            <String, PrintCustomFieldSpec>{
              for (final PrintCustomFieldSpec cf in bp.customFields) cf.key: cf,
            };
        final Set<String> emittedKeys = <String>{};
        int sortIndex = 1;
        for (final String key in bp.fieldOrder!) {
          final PrintCustomFieldSpec? cf = customMap[key];
          final int span = bp.fieldSpans[key] ?? cf?.span ?? 12;
          masterDataList.add(<String, dynamic>{
            'columnCode': key,
            'prop': key,
            if (cf != null) 'columnName': cf.label,
            if (cf != null) 'columnValue': cf.value,
            'statusCode': cf != null ? '02' : '01',
            if (cf != null) 'typeCode': cf.isDynamic ? '01' : '02',
            'show': !bp.hiddenFields.contains(key),
            'width': span,
            'span': span,
            'labelWidth': labelWidthPx,
            'sorts': sortIndex,
            'sort': sortIndex - 1,
          });
          emittedKeys.add(key);
          sortIndex++;
        }
        for (final PrintCustomFieldSpec cf in bp.customFields) {
          if (emittedKeys.contains(cf.key)) continue;
          final int span = bp.fieldSpans[cf.key] ?? cf.span;
          masterDataList.add(<String, dynamic>{
            'columnCode': cf.key,
            'prop': cf.key,
            'columnName': cf.label,
            'columnValue': cf.value,
            'statusCode': '02',
            'typeCode': cf.isDynamic ? '01' : '02',
            'show': cf.visible && !bp.hiddenFields.contains(cf.key),
            'width': span,
            'span': span,
            'labelWidth': labelWidthPx,
            'sorts': sortIndex,
            'sort': sortIndex - 1,
          });
          sortIndex++;
        }
      } else if (isTable) {
        final List<String> cols = bp.columnOrder ?? const <String>[];
        final List<Map<String, dynamic>> encodedCols = <Map<String, dynamic>>[
          for (int i = 0; i < cols.length; i++)
            <String, dynamic>{
              'columnCode': cols[i],
              'prop': cols[i],
              'show': !bp.hiddenColumns.contains(cols[i]),
              if (bp.columnWidthFlex[cols[i]] != null)
                'width': bp.columnWidthFlex[cols[i]],
              'sorts': i + 1,
              'sort': i,
            },
        ];
        subtables.add(<String, dynamic>{
          'valueCode': bp.id,
          'id': bp.id,
          'show': bp.visible,
          'tableList': encodedCols,
          'columns': encodedCols,
        });
      } else if (isApproval) {
        approvalPreset = bp;
        if (bp.columnOrder != null) {
          for (int i = 0; i < bp.columnOrder!.length; i++) {
            final String key = bp.columnOrder![i];
            final String wfKey = PrintLayoutPreset.toWebFrameworkApprovalKey(
              key,
            );
            approvalRecordList.add(<String, dynamic>{
              'columnCode': wfKey,
              'prop': key,
              'show': !bp.hiddenColumns.contains(key),
              if (bp.columnWidthFlex[key] != null)
                'width': bp.columnWidthFlex[key],
              'sorts': i + 1,
              'sort': i,
            });
          }
        }
      } else if (isFooter && bp.fieldOrder != null) {
        for (int i = 0; i < bp.fieldOrder!.length; i++) {
          final String key = bp.fieldOrder![i];
          final int span = bp.fieldSpans[key] ?? 8;
          printFooterList.add(<String, dynamic>{
            'columnCode': key,
            'prop': key,
            'show': !bp.hiddenFields.contains(key),
            'width': span,
            'span': span,
            'sorts': i + 1,
            'sort': i,
          });
        }
      }
    }

    // 真实 web_framework 表头与审批开关配置
    final List<Map<String, dynamic>> printMainList = <Map<String, dynamic>>[
      <String, dynamic>{
        'columnCode': 'companyFullName',
        'show': preset.showCompanyName ?? true,
        'columnValue': preset.companyNameOverride ?? '',
        'sorts': 1,
        'statusCode': '01',
      },
      <String, dynamic>{
        'columnCode': 'title',
        'show': true,
        'columnValue': preset.titleOverride ?? '',
        'sorts': 2,
        'statusCode': '01',
      },
      <String, dynamic>{
        'columnCode': 'approvalRecord',
        'show': approvalPreset?.visible ?? true,
        'columnValue': '',
        'sorts': 3,
        'statusCode': '01',
      },
      <String, dynamic>{
        'columnCode': 'logoShow',
        'show': preset.showHeaderLogo ?? true,
        'columnValue': '',
        'sorts': 4,
        'statusCode': '01',
      },
    ];

    return <String, dynamic>{
      'printing': <String, dynamic>{
        'isPortrait': isPortrait,
        'borderList': borderList,
      },
      'printMainList': printMainList,
      'masterDataList': masterDataList,
      'list': subtables,
      'approvalRecordList': approvalRecordList,
      'printFooterList': printFooterList,
    };
  }

  ({PrintBlockPreset preset, double? labelWidthRatio}) _decodeFieldBlock({
    required String id,
    required int order,
    required List<Map<String, dynamic>> items,
    required bool showBorder,
  }) {
    final List<Map<String, dynamic>> sortedItems = _sortByOrder(items);
    final List<String> fieldOrder = <String>[];
    final Set<String> hidden = <String>{};
    final Map<String, int> spans = <String, int>{};
    final List<PrintCustomFieldSpec> customFields = <PrintCustomFieldSpec>[];
    double? resolvedLabelWidthRatio;

    for (final Map<String, dynamic> item in sortedItems) {
      final String key = _extractKey(item);
      if (key.isEmpty) continue;
      fieldOrder.add(key);
      final bool visible = _parseBool(
        item['show'] ?? item['visible'] ?? item['checked'],
        fallback: true,
      );
      if (!visible) hidden.add(key);

      final int? span = _parseSpan(item['width']) ??
          _parseSpan(item['span']) ??
          _parseSpan(item['colSpan']) ??
          _parseSpan(item['size']);
      if (span != null) {
        spans[key] = span;
      }

      if (resolvedLabelWidthRatio == null) {
        final double? rawLabelW = _parseDouble(item['labelWidth']);
        if (rawLabelW != null && rawLabelW > 0) {
          resolvedLabelWidthRatio = (rawLabelW <= 1.0
                  ? rawLabelW
                  : rawLabelW / 400.0)
              .clamp(0.18, 0.55);
        }
      }

      final String? statusCode = item['statusCode']?.toString().trim();
      final bool isCustom =
          statusCode != null && statusCode.isNotEmpty && statusCode != '01';
      if (isCustom) {
        final String typeCode = item['typeCode']?.toString().trim() ?? '02';
        final bool isDynamic = typeCode == '01';
        final String label =
            (item['columnName'] ?? item['label'] ?? key).toString().trim();
        final String value = (item['columnValue'] ?? '').toString();
        customFields.add(
          PrintCustomFieldSpec(
            key: key,
            label: label.isEmpty ? key : label,
            value: value,
            isDynamic: isDynamic,
            span: span ?? 12,
            visible: visible,
          ),
        );
      }
    }

    return (
      preset: PrintBlockPreset(
        id: id,
        visible: true,
        order: order,
        showBorder: showBorder,
        fieldOrder: fieldOrder,
        hiddenFields: hidden,
        fieldSpans: spans,
        customFields: customFields,
      ),
      labelWidthRatio: resolvedLabelWidthRatio,
    );
  }

  String _extractKey(Map<String, dynamic> map) {
    return (map['columnCode'] ??
            map['prop'] ??
            map['code'] ??
            map['key'] ??
            map['field'] ??
            '')
        .toString()
        .trim();
  }

  List<Map<String, dynamic>> _sortByOrder(List<Map<String, dynamic>> items) {
    if (items.length <= 1) return items;
    final bool hasSortKey = items.any(
      (Map<String, dynamic> item) =>
          _parseDouble(item['sorts'] ?? item['sort'] ?? item['order']) != null,
    );
    if (!hasSortKey) return items;

    final List<({Map<String, dynamic> item, double? sortKey, int index})>
    indexed = <({Map<String, dynamic> item, double? sortKey, int index})>[
      for (int i = 0; i < items.length; i++)
        (
          item: items[i],
          sortKey: _parseDouble(
            items[i]['sorts'] ?? items[i]['sort'] ?? items[i]['order'],
          ),
          index: i,
        ),
    ];
    indexed.sort((a, b) {
      if (a.sortKey != null && b.sortKey != null) {
        final int cmp = a.sortKey!.compareTo(b.sortKey!);
        if (cmp != 0) return cmp;
      } else if (a.sortKey != null) {
        return -1;
      } else if (b.sortKey != null) {
        return 1;
      }
      return a.index.compareTo(b.index);
    });
    return indexed.map((e) => e.item).toList();
  }

  int? _parseSpan(Object? raw) {
    if (raw == null) return null;
    if (raw is num) {
      final int v = raw.toInt();
      if (v <= 0) return null;
      // 兼容旧版 1/2/3 三分列编码（1->8, 2->16, 3->24）与 24 栅格编码
      if (v >= 1 && v <= 3) return v * 8;
      return v.clamp(1, 24);
    }
    final String s = raw.toString().trim();
    if (s.isEmpty) return null;
    if (s == '1/3') return 8;
    if (s == '1/2') return 12;
    if (s == '2/3') return 16;
    if (s == '100%') return 24;
    final int? parsed = int.tryParse(s);
    if (parsed != null) {
      if (parsed <= 0) return null;
      if (parsed >= 1 && parsed <= 3) return parsed * 8;
      return parsed.clamp(1, 24);
    }
    return null;
  }

  PrintBorderRegions _decodeBorderList(Object? raw) {
    if (raw is! List) {
      return const PrintBorderRegions();
    }
    final Set<String> tokens = raw
        .where((Object? e) => e != null)
        .map((Object? e) => e.toString().trim().toLowerCase())
        .toSet();
    return PrintBorderRegions(
      main:
          tokens.contains('01') ||
          tokens.contains('1') ||
          tokens.contains('main') ||
          tokens.contains('master'),
      table:
          tokens.contains('02') ||
          tokens.contains('2') ||
          tokens.contains('table') ||
          tokens.contains('list') ||
          tokens.contains('detail'),
      approval:
          tokens.contains('03') ||
          tokens.contains('3') ||
          tokens.contains('approval') ||
          tokens.contains('audit'),
      footer:
          tokens.contains('04') ||
          tokens.contains('4') ||
          tokens.contains('footer'),
    );
  }

  Map<String, dynamic> _asMap(Object? raw) {
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return const <String, dynamic>{};
  }

  List<Map<String, dynamic>> _asMapList(Object? raw) {
    if (raw is! List) return const <Map<String, dynamic>>[];
    final List<Map<String, dynamic>> result = <Map<String, dynamic>>[];
    for (final Object? item in raw) {
      if (item is Map<String, dynamic>) {
        result.add(item);
      } else if (item is Map) {
        result.add(Map<String, dynamic>.from(item));
      }
    }
    return result;
  }

  bool _parseBool(Object? raw, {required bool fallback}) {
    if (raw == null) return fallback;
    if (raw is bool) return raw;
    if (raw is num) return raw != 0;
    final String lower = raw.toString().trim().toLowerCase();
    if (lower == 'true' || lower == '1' || lower == 'yes') return true;
    if (lower == 'false' || lower == '0' || lower == 'no') return false;
    return fallback;
  }

  double? _parseDouble(Object? raw) {
    if (raw is num) return raw.toDouble();
    if (raw is String) {
      return double.tryParse(raw.replaceAll('%', '').replaceAll('px', '').trim());
    }
    return null;
  }
}
