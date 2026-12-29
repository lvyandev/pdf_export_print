import '../ir/print_page_setup.dart';
import 'print_layout_preset.dart';

/// 兼容 `jmc` 旧版租户打印模板（`/print/tenant/model/*` 的 `sort` + `detailShow`）转换器。
///
/// 通过显式 [subtableKey] 或嵌套子表映射隔离多子表配置，杜绝旧版单 Map 串表覆盖问题。
class LegacyTenantTemplateCodec {
  const LegacyTenantTemplateCodec();

  /// 将旧版 `sort`（主表排序/显隐）与 `detailShow`（明细列显隐）转换为统一 [PrintLayoutPreset]。
  PrintLayoutPreset decode({
    List<Map<String, dynamic>>? sort,
    Map<String, dynamic>? detailShow,
    String mainBlockId = 'main_grid',
    String? subtableKey,
    bool isPortrait = true,
    PrintBorderRegions? borderRegions,
    String id = 'legacy_tenant',
    String name = '租户模板',
  }) {
    final List<PrintBlockPreset> blocks = <PrintBlockPreset>[];
    int blockOrder = 0;

    // 1. 解析主表 sort 列表
    if (sort != null && sort.isNotEmpty) {
      final List<Map<String, dynamic>> sortedList =
          List<Map<String, dynamic>>.of(sort)..sort((a, b) {
            final int sa = (a['sort'] as num?)?.toInt() ??
                (a['order'] as num?)?.toInt() ??
                0;
            final int sb = (b['sort'] as num?)?.toInt() ??
                (b['order'] as num?)?.toInt() ??
                0;
            return sa.compareTo(sb);
          });

      final List<String> fieldOrder = <String>[];
      final Set<String> hiddenFields = <String>{};
      final Map<String, int> fieldSpans = <String, int>{};

      for (final Map<String, dynamic> entry in sortedList) {
        final String key =
            (entry['code'] ?? entry['key'] ?? entry['field'] ?? entry['prop'] ?? '')
                .toString();
        if (key.isEmpty) continue;
        fieldOrder.add(key);
        final bool visible = _parseBool(
          entry['show'] ?? entry['visible'] ?? entry['checked'],
          fallback: true,
        );
        if (!visible) {
          hiddenFields.add(key);
        }
        final Object? rawSpan = entry['span'] ?? entry['colSpan'];
        if (rawSpan is num) {
          final int v = rawSpan.toInt();
          fieldSpans[key] = (v >= 1 && v <= 3) ? v * 8 : v.clamp(1, 24);
        }
      }

      blocks.add(
        PrintBlockPreset(
          id: mainBlockId,
          visible: true,
          order: blockOrder++,
          showBorder: borderRegions?.main,
          fieldOrder: fieldOrder,
          hiddenFields: hiddenFields,
          fieldSpans: fieldSpans,
        ),
      );
    }

    // 2. 解析 detailShow（支持按 subtableKey 隔离，也支持多子表嵌套 Map）
    if (detailShow != null && detailShow.isNotEmpty) {
      final bool isMultiTableMap = detailShow.values.any((Object? v) => v is Map);
      if (isMultiTableMap) {
        for (final MapEntry<String, dynamic> tableEntry in detailShow.entries) {
          if (tableEntry.value is! Map) continue;
          final Map<String, dynamic> colMap = Map<String, dynamic>.from(
            tableEntry.value as Map,
          );
          blocks.add(
            _buildSubtablePreset(
              id: tableEntry.key,
              order: blockOrder++,
              colMap: colMap,
              showBorder: borderRegions?.table,
            ),
          );
        }
      } else {
        final String targetSubId =
            (subtableKey != null && subtableKey.trim().isNotEmpty)
                ? subtableKey.trim()
                : 'subtable_0';
        blocks.add(
          _buildSubtablePreset(
            id: targetSubId,
            order: blockOrder++,
            colMap: detailShow,
            showBorder: borderRegions?.table,
          ),
        );
      }
    }

    return PrintLayoutPreset(
      id: id,
      name: name,
      pageSetup: PrintPageSetup.a4(
        orientation:
            isPortrait ? PrintOrientation.portrait : PrintOrientation.landscape,
      ),
      borderRegions: borderRegions,
      blocks: blocks,
    );
  }

  PrintBlockPreset _buildSubtablePreset({
    required String id,
    required int order,
    required Map<String, dynamic> colMap,
    bool? showBorder,
  }) {
    final List<String> colOrder = <String>[];
    final Set<String> hiddenCols = <String>{};
    for (final MapEntry<String, dynamic> entry in colMap.entries) {
      colOrder.add(entry.key);
      if (!_parseBool(entry.value, fallback: true)) {
        hiddenCols.add(entry.key);
      }
    }
    return PrintBlockPreset(
      id: id,
      visible: true,
      order: order,
      showBorder: showBorder,
      columnOrder: colOrder,
      hiddenColumns: hiddenCols,
    );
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
}
