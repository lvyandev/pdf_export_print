import '../ir/print_block.dart';
import '../ir/print_document.dart';
import '../ir/print_page_setup.dart';
import 'print_layout_preset.dart';

/// 施企云 `web_framework` 打印模板（`/basic/print/model/*` 的 `printContent` JSON）双向编解码器。
///
/// 完整兼容：
/// - `printing.{isPortrait, borderList}`（纸张方向与分区域边框开关）
/// - `printMainList` / `masterDataList`（主表字段显隐、顺序与栅格宽）
/// - `list`（多子表数组，每个子表按独立 `id`/`tableCode`/`key` 隔离，彻底消除串表）
/// - `approvalRecordList`（审批记录表列显隐、顺序与列宽）
/// - `printFooterList`（单据末尾页脚栏显隐、顺序与栅格宽）
class WebFrameworkTemplateCodec {
  const WebFrameworkTemplateCodec();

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

    final List<PrintBlockPreset> blockPresets = <PrintBlockPreset>[];
    int blockOrder = 0;

    // 1. 主表字段（兼容 printMainList 与 masterDataList）
    final List<Map<String, dynamic>> mainItems = _asMapList(
      printContent['printMainList'] ?? printContent['masterDataList'],
    );
    if (mainItems.isNotEmpty) {
      blockPresets.add(
        _decodeFieldBlock(
          id: mainBlockId,
          order: blockOrder++,
          items: mainItems,
          showBorder: borderRegions.main,
        ),
      );
    }

    // 2. 多子表（每张子表独立 id，避免覆盖）
    final List<Map<String, dynamic>> subtables = _asMapList(
      printContent['list'],
    );
    for (int i = 0; i < subtables.length; i++) {
      final Map<String, dynamic> sub = subtables[i];
      final String subId =
          (sub['id'] ?? sub['tableCode'] ?? sub['key'] ?? 'subtable_$i')
              .toString();
      final bool subVisible = _parseBool(
        sub['show'] ?? sub['visible'] ?? sub['checked'],
        fallback: true,
      );
      final List<Map<String, dynamic>> cols = _asMapList(
        sub['columns'] ?? sub['columnList'] ?? sub['children'] ?? sub['fields'],
      );
      final List<String> colOrder = <String>[];
      final Set<String> hiddenCols = <String>{};
      final Map<String, double> colWidths = <String, double>{};

      for (final Map<String, dynamic> col in cols) {
        final String key =
            (col['prop'] ?? col['code'] ?? col['key'] ?? col['field'] ?? '')
                .toString();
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
          id: subId,
          visible: subVisible,
          order: blockOrder++,
          showBorder: borderRegions.table,
          columnOrder: colOrder.isEmpty ? null : colOrder,
          hiddenColumns: hiddenCols,
          columnWidthFlex: colWidths,
        ),
      );
    }

    // 3. 审批记录列
    final List<Map<String, dynamic>> approvalCols = _asMapList(
      printContent['approvalRecordList'],
    );
    if (approvalCols.isNotEmpty) {
      final List<String> colOrder = <String>[];
      final Set<String> hiddenCols = <String>{};
      final Map<String, double> colWidths = <String, double>{};
      for (final Map<String, dynamic> col in approvalCols) {
        final String key =
            (col['prop'] ?? col['code'] ?? col['key'] ?? col['field'] ?? '')
                .toString();
        if (key.isEmpty) continue;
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
      blockPresets.add(
        PrintBlockPreset(
          id: approvalBlockId,
          visible: colOrder.length > hiddenCols.length,
          order: blockOrder++,
          showBorder: borderRegions.approval,
          columnOrder: colOrder,
          hiddenColumns: hiddenCols,
          columnWidthFlex: colWidths,
        ),
      );
    }

    // 4. 页脚栏
    final List<Map<String, dynamic>> footerItems = _asMapList(
      printContent['printFooterList'],
    );
    if (footerItems.isNotEmpty) {
      blockPresets.add(
        _decodeFieldBlock(
          id: footerBlockId,
          order: blockOrder++,
          items: footerItems,
          showBorder: borderRegions.footer,
        ),
      );
    }

    return PrintLayoutPreset(
      id: id,
      name: name,
      pageSetup: PrintPageSetup.a4(
        orientation:
            isPortrait ? PrintOrientation.portrait : PrintOrientation.landscape,
      ),
      borderRegions: borderRegions,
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
      if (regions.main) 'main',
      if (regions.table) 'table',
      if (regions.approval) 'approval',
      if (regions.footer) 'footer',
    ];

    final bool isPortrait =
        (preset.pageSetup?.orientation ?? PrintOrientation.portrait) ==
        PrintOrientation.portrait;

    final Map<String, PrintBlock> docBlocks = <String, PrintBlock>{
      if (sourceDocument != null)
        for (final PrintBlock b in sourceDocument.blocks) b.id: b,
    };

    final List<Map<String, dynamic>> printMainList = <Map<String, dynamic>>[];
    final List<Map<String, dynamic>> subtables = <Map<String, dynamic>>[];
    final List<Map<String, dynamic>> approvalRecordList =
        <Map<String, dynamic>>[];
    final List<Map<String, dynamic>> printFooterList = <Map<String, dynamic>>[];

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
        for (int i = 0; i < bp.fieldOrder!.length; i++) {
          final String key = bp.fieldOrder![i];
          printMainList.add(<String, dynamic>{
            'prop': key,
            'show': !bp.hiddenFields.contains(key),
            'span': bp.fieldSpans[key] ?? 12,
            'sort': i,
          });
        }
      } else if (isTable) {
        final List<String> cols = bp.columnOrder ?? const <String>[];
        subtables.add(<String, dynamic>{
          'id': bp.id,
          'show': bp.visible,
          'columns': <Map<String, dynamic>>[
            for (int i = 0; i < cols.length; i++)
              <String, dynamic>{
                'prop': cols[i],
                'show': !bp.hiddenColumns.contains(cols[i]),
                if (bp.columnWidthFlex[cols[i]] != null)
                  'width': bp.columnWidthFlex[cols[i]],
                'sort': i,
              },
          ],
        });
      } else if (isApproval && bp.columnOrder != null) {
        for (int i = 0; i < bp.columnOrder!.length; i++) {
          final String key = bp.columnOrder![i];
          approvalRecordList.add(<String, dynamic>{
            'prop': key,
            'show': !bp.hiddenColumns.contains(key),
            if (bp.columnWidthFlex[key] != null)
              'width': bp.columnWidthFlex[key],
            'sort': i,
          });
        }
      } else if (isFooter && bp.fieldOrder != null) {
        for (int i = 0; i < bp.fieldOrder!.length; i++) {
          final String key = bp.fieldOrder![i];
          printFooterList.add(<String, dynamic>{
            'prop': key,
            'show': !bp.hiddenFields.contains(key),
            'span': bp.fieldSpans[key] ?? 8,
            'sort': i,
          });
        }
      }
    }

    return <String, dynamic>{
      'printing': <String, dynamic>{
        'isPortrait': isPortrait,
        'borderList': borderList,
      },
      'printMainList': printMainList,
      'masterDataList': printMainList,
      'list': subtables,
      'approvalRecordList': approvalRecordList,
      'printFooterList': printFooterList,
    };
  }

  PrintBlockPreset _decodeFieldBlock({
    required String id,
    required int order,
    required List<Map<String, dynamic>> items,
    required bool showBorder,
  }) {
    final List<String> fieldOrder = <String>[];
    final Set<String> hidden = <String>{};
    final Map<String, int> spans = <String, int>{};

    for (final Map<String, dynamic> item in items) {
      final String key =
          (item['prop'] ?? item['code'] ?? item['key'] ?? item['field'] ?? '')
              .toString();
      if (key.isEmpty) continue;
      fieldOrder.add(key);
      final bool visible = _parseBool(
        item['show'] ?? item['visible'] ?? item['checked'],
        fallback: true,
      );
      if (!visible) hidden.add(key);

      final int? span = _parseSpan(item['span'] ?? item['colSpan'] ?? item['size']);
      if (span != null) {
        spans[key] = span;
      }
    }

    return PrintBlockPreset(
      id: id,
      visible: true,
      order: order,
      showBorder: showBorder,
      fieldOrder: fieldOrder,
      hiddenFields: hidden,
      fieldSpans: spans,
    );
  }

  int? _parseSpan(Object? raw) {
    if (raw == null) return null;
    if (raw is num) {
      final int v = raw.toInt();
      // 兼容旧版 1/2/3 三分列编码（1->8, 2->16, 3->24）与 24 栅格编码
      if (v >= 1 && v <= 3) return v * 8;
      return v.clamp(1, 24);
    }
    final String s = raw.toString().trim();
    if (s == '1/3') return 8;
    if (s == '1/2') return 12;
    if (s == '2/3') return 16;
    if (s == '1' || s == '100%') return 24;
    final int? parsed = int.tryParse(s);
    if (parsed != null) {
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
      main: tokens.contains('main') ||
          tokens.contains('master') ||
          tokens.contains('1'),
      table: tokens.contains('table') ||
          tokens.contains('list') ||
          tokens.contains('detail') ||
          tokens.contains('2'),
      approval: tokens.contains('approval') ||
          tokens.contains('audit') ||
          tokens.contains('3'),
      footer: tokens.contains('footer') || tokens.contains('4'),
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
