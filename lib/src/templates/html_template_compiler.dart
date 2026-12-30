import 'dart:convert';

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import '../formatters/print_formatters.dart';
import '../ir/print_block.dart';
import '../ir/print_cell.dart';
import '../ir/print_document.dart';
import '../ir/print_page_chrome.dart';
import '../ir/print_page_setup.dart';
import '../theme/print_theme.dart';

/// 按字典 ID 获取字典项列表的回调。
typedef PrintDictionaryLookup =
    List<PrintDictionaryEntry> Function(String dictionaryId);

/// WJC `junny-low-code` HTML 模板编译上下文。
class HtmlTemplateCompileContext {
  const HtmlTemplateCompileContext({
    this.printData = const <String, dynamic>{},
    this.changeData,
    this.approvalRecords = const <PrintApprovalRecord>[],
    this.pageParam,
    this.printerName,
    this.printTime,
    this.baseUrl,
    this.dictionaries = const <String, List<PrintDictionaryEntry>>{},
    this.dictionaryLookup,
    this.documentId = 'html_template_doc',
    this.documentTitle = '打印单据',
    this.theme,
    this.chrome,
  });

  /// 模板 SQL 原始打印数据（主表字段 + `T1`/`T2`... 子表数组）。
  final Map<String, dynamic> printData;

  /// `getDataChange` 接口返回的显示文本转换数据（可选；自动按 `mergeChangeData` 合并）。
  final Map<String, dynamic>? changeData;

  /// 流程审批记录列表（展开 `{systemApprovalContent}`）。
  final List<PrintApprovalRecord> approvalRecords;

  /// 页面参数（JSON 字符串或 Map：`width`/`height`/`mt`/`mb`/`ml`/`mr`/`direction`）。
  final Object? pageParam;

  /// 系统打印人（替换 `{systemPrinter}`）。
  final String? printerName;

  /// 系统打印时间（替换 `{systemPrintTime}`）。
  final DateTime? printTime;

  /// 相对路径图片自动补全的基础地址（如 `https://api.example.com`）。
  final String? baseUrl;

  /// 预置字典表（`dictId -> entries`）。
  final Map<String, List<PrintDictionaryEntry>> dictionaries;

  /// 按需查询字典项的回调（优先于 [dictionaries]）。
  final PrintDictionaryLookup? dictionaryLookup;

  final String documentId;
  final String documentTitle;
  final PrintThemeData? theme;
  final PrintPageChrome? chrome;

  List<PrintDictionaryEntry> lookupDictionary(String dictionaryId) {
    final String key = dictionaryId.trim();
    if (key.isEmpty) return const <PrintDictionaryEntry>[];
    if (dictionaryLookup != null) {
      final List<PrintDictionaryEntry> found = dictionaryLookup!(key);
      if (found.isNotEmpty) return found;
    }
    return dictionaries[key] ?? const <PrintDictionaryEntry>[];
  }
}

/// 全面兼容 WJC（`junny-low-code`）TinyMCE 富文本 HTML + `data-tag` 打印模板的纯 Dart 矢量编译器。
///
/// 零 WebView、100% 离线、Wasm 兼容，支持：
/// - `mergeChangeData`（保护 `isFileJson` 不破坏图片/附件数组，子表按字段重合度匹配）；
/// - `parsePageParam`（真正生效 mm 纸张尺寸、四边距与纵横向）；
/// - 系统变量（`{systemPrinter}`、`{systemPrintTime}`、`{systemApprovalContent}`）；
/// - 主表占位符 `<span data-tag="headTable.xxx">{xxx}</span>` 与子表循环 `T1.*`/`T2.*`；
/// - 5 大内置函数：`千位分隔符`、`大写金额`、`数据字典`（`id`+`enCode` 双匹配）、`静态选项`、`日期选择`；
/// - 富媒体与条码：`&lt;img&gt;`、`&lt;qrCode&gt;`、`&lt;barCode&gt;`、`<!-- pagebreak -->`；
/// - `table` 的 `colspan`/`rowspan`/嵌套表 `collapseBorder`/列宽百分比/边框/对齐/背景色。
class HtmlTemplateCompiler {
  const HtmlTemplateCompiler();

  static const Set<String> _wrapperFunctionTags = <String>{
    'thousands',
    'isAmountChinese',
    'junnyDictionary',
    'junnyDate',
    'staticOption',
  };

  /// 判断值是否为文件/图片 JSON 数组字符串（元素含 `fileId` 或 `url`），防止 `mergeChangeData` 误覆盖。
  static bool isFileJson(Object? value) {
    if (value is! String) return false;
    final String trimmed = value.trimLeft();
    if (!trimmed.startsWith('[')) return false;
    try {
      final Object? decoded = jsonDecode(trimmed);
      if (decoded is! List || decoded.isEmpty) return false;
      final Object? first = decoded.first;
      return first is Map &&
          (first.containsKey('fileId') || first.containsKey('url'));
    } catch (_) {
      return false;
    }
  }

  /// 将 `getDataChange` 显示文本合并进 `printData`（完整对齐 WJC `mergeChangeData` 且免疫 IO-03）。
  ///
  /// - 严格保护 `isFileJson` 原始图片/附件 JSON 数组不被覆盖；
  /// - 严格保全 `0` 与 `false`（仅跳过 `null` 与空串 `''`）；
  /// - 子表数组（`T1`/`T2`...）按字段名重合度匹配 [changeData] 中的对象数组并逐行合并。
  static Map<String, dynamic> mergeChangeData(
    Map<String, dynamic> printData,
    Map<String, dynamic> changeData,
  ) {
    final Map<String, dynamic> result = Map<String, dynamic>.of(printData);
    final List<List<Map<String, dynamic>>> changeTables =
        <List<Map<String, dynamic>>>[];

    for (final MapEntry<String, dynamic> entry in changeData.entries) {
      final String key = entry.key;
      final Object? val = entry.value;
      if (val is List) {
        if (val.isNotEmpty && val.first is Map) {
          changeTables.add(
            val
                .whereType<Map<Object?, Object?>>()
                .map((Map<Object?, Object?> m) => Map<String, dynamic>.from(m))
                .toList(),
          );
        } else if (val.isNotEmpty) {
          result[key] = val.map((Object? e) => e?.toString() ?? '').join(',');
        }
        continue;
      }
      if (val == null || (val is String && val.isEmpty)) {
        continue;
      }
      if (isFileJson(result[key])) {
        continue;
      }
      result[key] = val;
    }

    for (final String key in result.keys.toList()) {
      final Object? rawRows = result[key];
      if (rawRows is! List || rawRows.isEmpty || rawRows.first is! Map) {
        continue;
      }
      final List<Map<String, dynamic>> rows = rawRows
          .whereType<Map<Object?, Object?>>()
          .map((Map<Object?, Object?> m) => Map<String, dynamic>.from(m))
          .toList();
      final List<Map<String, dynamic>>? matched = matchChangeTable(
        rows,
        changeTables,
      );
      if (matched == null) continue;

      final List<Map<String, dynamic>> mergedRows = <Map<String, dynamic>>[];
      for (int i = 0; i < rows.length; i++) {
        final Map<String, dynamic> baseRow = Map<String, dynamic>.of(rows[i]);
        if (i < matched.length) {
          for (final MapEntry<String, dynamic> cell in matched[i].entries) {
            final Object? v = cell.value;
            if (v == null || (v is String && v.isEmpty)) continue;
            if (isFileJson(baseRow[cell.key])) continue;
            baseRow[cell.key] = v;
          }
        }
        mergedRows.add(baseRow);
      }
      result[key] = mergedRows;
    }

    return result;
  }

  /// 按行字段名重合度在 [changeTables] 中匹配对应子表数组。
  static List<Map<String, dynamic>>? matchChangeTable(
    List<Map<String, dynamic>> rawRows,
    List<List<Map<String, dynamic>>> changeTables,
  ) {
    final Set<String> rawKeys = <String>{};
    for (final Map<String, dynamic> row in rawRows) {
      rawKeys.addAll(row.keys);
    }
    List<Map<String, dynamic>>? best;
    int bestScore = 0;
    for (final List<Map<String, dynamic>> candidate in changeTables) {
      final Set<String> keys = <String>{};
      for (final Map<String, dynamic> row in candidate) {
        keys.addAll(row.keys);
      }
      int score = 0;
      for (final String k in keys) {
        if (rawKeys.contains(k)) score++;
      }
      if (score > bestScore) {
        bestScore = score;
        best = candidate;
      }
    }
    return best;
  }

  /// 解析 WJC `pageParam`（JSON 字符串或 Map）为真实 [PrintPageSetup]。
  static PrintPageSetup parsePageParam(
    Object? pageParam, {
    PrintPageSetup fallback = const PrintPageSetup.a4(),
  }) {
    Map<String, dynamic>? map;
    if (pageParam is Map<String, dynamic>) {
      map = pageParam;
    } else if (pageParam is Map) {
      map = Map<String, dynamic>.from(pageParam);
    } else if (pageParam is String && pageParam.trim().isNotEmpty) {
      try {
        final Object? decoded = jsonDecode(pageParam.trim());
        if (decoded is Map) {
          map = Map<String, dynamic>.from(decoded);
        }
      } catch (_) {
        return fallback;
      }
    }
    if (map == null || map.isEmpty) return fallback;

    double? parseMm(Object? v) {
      if (v is num) return v.toDouble();
      if (v is String) {
        return double.tryParse(v.replaceAll('mm', '').trim());
      }
      return null;
    }

    final double widthMm =
        parseMm(map['width']) ?? fallback.baseSizeMm.$1;
    final double heightMm =
        parseMm(map['height']) ?? fallback.baseSizeMm.$2;
    final PrintPageMargins margins = PrintPageMargins(
      topMm: (parseMm(map['mt'] ?? map['marginTop']) ?? fallback.margins.topMm)
          .clamp(0.0, 100.0),
      bottomMm: (parseMm(map['mb'] ?? map['marginBottom']) ??
              fallback.margins.bottomMm)
          .clamp(0.0, 100.0),
      leftMm: (parseMm(map['ml'] ?? map['marginLeft']) ??
              fallback.margins.leftMm)
          .clamp(0.0, 100.0),
      rightMm: (parseMm(map['mr'] ?? map['marginRight']) ??
              fallback.margins.rightMm)
          .clamp(0.0, 100.0),
    );

    final String dirRaw =
        (map['direction'] ?? map['orientation'] ?? '').toString().trim().toLowerCase();
    final PrintOrientation orientation;
    if (dirRaw == '横向' || dirRaw == 'landscape' || dirRaw == '2') {
      orientation = PrintOrientation.landscape;
    } else if (dirRaw == '纵向' || dirRaw == 'portrait' || dirRaw == '1') {
      orientation = PrintOrientation.portrait;
    } else {
      orientation = fallback.orientation;
    }

    final bool isStandardA4 =
        (widthMm - 210).abs() < 0.5 && (heightMm - 297).abs() < 0.5;
    if (isStandardA4) {
      return PrintPageSetup.a4(
        orientation: orientation,
        margins: margins,
        scale: fallback.scale,
        fontScale: fallback.fontScale,
        maxPages: fallback.maxPages,
      );
    }

    return PrintPageSetup.custom(
      widthMm: widthMm,
      heightMm: heightMm,
      orientation: orientation,
      margins: margins,
      scale: fallback.scale,
      fontScale: fallback.fontScale,
      maxPages: fallback.maxPages,
    );
  }

  /// 将 TinyMCE HTML 模板编译为完整的 [PrintDocument]（含解析后的 [PrintPageSetup]）。
  PrintDocument compileDocument(
    String htmlTemplate,
    HtmlTemplateCompileContext context,
  ) {
    final PrintPageSetup pageSetup = parsePageParam(context.pageParam);
    final PrintRichHtmlBlock richBlock = compileBlock(
      htmlTemplate,
      context,
      id: 'html_root',
    );
    return PrintDocument(
      id: context.documentId,
      title: context.documentTitle,
      blocks: <PrintBlock>[richBlock],
      pageSetup: pageSetup,
      chrome: context.chrome ?? const PrintPageChrome(),
      theme: context.theme ?? PrintThemeData.erpGrid(),
    );
  }

  /// 将 HTML 模板片段编译为强类型矢量 [PrintRichHtmlBlock]。
  PrintRichHtmlBlock compileBlock(
    String htmlTemplate,
    HtmlTemplateCompileContext context, {
    String id = 'rich_html',
  }) {
    final Map<String, dynamic> mergedData = context.changeData != null
        ? mergeChangeData(context.printData, context.changeData!)
        : Map<String, dynamic>.of(context.printData);

    final PrintPageSetup? pageSetupOverride =
        context.pageParam != null ? parsePageParam(context.pageParam) : null;

    final String printTimeStr = PrintFormatters.formatDate(
      context.printTime ?? DateTime.now(),
      pattern: 'yyyy-MM-dd HH:mm:ss',
    );
    final String printerStr = context.printerName ?? '';

    String prepared = htmlTemplate
        .replaceAll('{systemPrinter}', printerStr)
        .replaceAll('{systemPrintTime}', printTimeStr)
        .replaceAll('{systemApprovalContent}', '<junny-approval></junny-approval>')
        .replaceAll(
          RegExp(r'<p[^>]*>\s*<!--\s*pagebreak\s*-->\s*</p>', caseSensitive: false),
          '<junny-pagebreak></junny-pagebreak>',
        )
        .replaceAll(
          RegExp(r'<!--\s*pagebreak\s*-->', caseSensitive: false),
          '<junny-pagebreak></junny-pagebreak>',
        );

    final dom.DocumentFragment fragment = html_parser.parseFragment(prepared);
    final _CompileState state = _CompileState(
      data: mergedData,
      context: context,
    );

    final List<PrintBlock> compiledBlocks = _compileNodes(
      fragment.nodes,
      state,
      rowScope: null,
      insideTableCell: false,
    );

    return PrintRichHtmlBlock(
      id: id,
      blocks: compiledBlocks,
      sourceHtml: htmlTemplate,
      pageSetupOverride: pageSetupOverride,
    );
  }

  List<PrintBlock> _compileNodes(
    List<dom.Node> nodes,
    _CompileState state, {
    required _RowScope? rowScope,
    required bool insideTableCell,
  }) {
    final List<PrintBlock> blocks = <PrintBlock>[];
    final List<PrintRichSpan> looseSpans = <PrintRichSpan>[];

    void flushLooseSpans() {
      final String combined =
          looseSpans.map((PrintRichSpan s) => s.text).join().trim();
      if (combined.isNotEmpty) {
        blocks.add(
          PrintParagraphBlock(
            id: state.nextId('p'),
            spans: List<PrintRichSpan>.of(looseSpans),
          ),
        );
      }
      looseSpans.clear();
    }

    for (final dom.Node node in nodes) {
      if (node is dom.Text) {
        final String resolved = _evaluateRawText(node.text, state, rowScope);
        if (resolved.trim().isNotEmpty) {
          looseSpans.add(PrintRichSpan(text: resolved));
        }
        continue;
      }
      if (node is! dom.Element) continue;

      final String tag = (node.localName ?? '').toLowerCase();
      if (_ignoredNonContentTags.contains(tag)) {
        continue;
      }
      final Map<String, String> style = _parseInlineStyle(
        node.attributes['style'],
      );

      if (tag == 'junny-pagebreak' ||
          style['page-break-after'] == 'always' ||
          style['page-break-before'] == 'always') {
        flushLooseSpans();
        blocks.add(PrintPageBreakBlock(id: state.nextId('pagebreak')));
        continue;
      }

      if (tag == 'junny-approval') {
        flushLooseSpans();
        if (state.context.approvalRecords.isNotEmpty) {
          blocks.add(
            PrintApprovalBlock(
              id: state.nextId('approval'),
              showTitle: false,
              records: state.context.approvalRecords,
            ),
          );
        }
        continue;
      }

      if (tag == 'hr') {
        flushLooseSpans();
        blocks.add(PrintDividerBlock(id: state.nextId('hr')));
        continue;
      }

      if (tag == 'table') {
        flushLooseSpans();
        blocks.add(
          _compileTable(
            node,
            state,
            parentScope: rowScope,
            insideTableCell: insideTableCell,
          ),
        );
        continue;
      }

      if (tag == 'ul' || tag == 'ol') {
        flushLooseSpans();
        final bool ordered = tag == 'ol';
        int itemIndex = 1;
        for (final dom.Element child in node.children) {
          if ((child.localName ?? '').toLowerCase() != 'li') continue;
          final _InlineResult inline = _compileInlineContainer(
            child,
            state,
            rowScope,
          );
          if (inline.spans.isNotEmpty) {
            blocks.add(
              PrintParagraphBlock(
                id: state.nextId('li'),
                spans: inline.spans,
                alignment: _parseAlignment(child, style),
                indentLeft: 14,
                bulletText: ordered ? '${itemIndex++}.' : '•',
                marginTop: 1.5,
                marginBottom: 2,
              ),
            );
          }
        }
        continue;
      }

      if (RegExp(r'^h[1-6]$').hasMatch(tag)) {
        flushLooseSpans();
        final int level = int.parse(tag.substring(1));
        final _InlineResult inline = _compileInlineContainer(
          node,
          state,
          rowScope,
        );
        if (inline.spans.isNotEmpty) {
          blocks.add(
            PrintParagraphBlock(
              id: state.nextId(tag),
              spans: inline.spans,
              alignment: _parseAlignment(node, style),
              headingLevel: level,
              marginTop: 4,
              marginBottom: 5,
            ),
          );
        }
        continue;
      }

      if (tag == 'p' || tag == 'div' || tag == 'section' || tag == 'header' || tag == 'footer') {
        flushLooseSpans();
        if (_hasBlockChildren(node)) {
          blocks.addAll(
            _compileNodes(
              node.nodes,
              state,
              rowScope: rowScope,
              insideTableCell: insideTableCell,
            ),
          );
        } else {
          final PrintBlock? single = _compileLeafBlockElement(
            node,
            state,
            rowScope,
            style,
          );
          if (single != null) {
            blocks.add(single);
          }
        }
        continue;
      }

      if (tag == 'img') {
        flushLooseSpans();
        final PrintImageSource? img = _parseImgElement(node, state.context);
        if (img != null) {
          blocks.add(
            PrintSpanGridBlock(
              id: state.nextId('img_block'),
              columnWeights: const <double>[1],
              showBorder: false,
              rows: <PrintSpanGridRow>[
                PrintSpanGridRow(
                  cells: <PrintSpanGridCell>[
                    PrintSpanGridCell(
                      value: PrintImageCell(
                        <PrintImageSource>[img],
                        maxWidth: img.width,
                        maxHeight: img.height ?? 120,
                      ),
                      hasBorder: false,
                      paddingHorizontal: 0,
                      paddingVertical: 2,
                    ),
                  ],
                ),
              ],
            ),
          );
        }
        continue;
      }

      if (_hasBlockChildren(node)) {
        flushLooseSpans();
        blocks.addAll(
          _compileNodes(
            node.nodes,
            state,
            rowScope: rowScope,
            insideTableCell: insideTableCell,
          ),
        );
        continue;
      }

      // 其余内联节点（span/strong/em/u/br 等）累积成段落
      final _InlineResult inline = _compileInlineContainer(
        node,
        state,
        rowScope,
      );
      looseSpans.addAll(inline.spans);
    }

    flushLooseSpans();
    return blocks;
  }

  PrintBlock? _compileLeafBlockElement(
    dom.Element element,
    _CompileState state,
    _RowScope? rowScope,
    Map<String, String> style,
  ) {
    final PrintTextAlignment alignment = _parseAlignment(element, style);
    final PrintCellValue? special = _tryCompileSpecialCell(
      element,
      state,
      rowScope,
      alignment: alignment,
    );
    if (special != null) {
      return PrintSpanGridBlock(
        id: state.nextId('media'),
        columnWeights: const <double>[1],
        showBorder: false,
        rows: <PrintSpanGridRow>[
          PrintSpanGridRow(
            cells: <PrintSpanGridCell>[
              PrintSpanGridCell(
                value: special,
                hasBorder: false,
                alignment: alignment,
                paddingHorizontal: 0,
                paddingVertical: 2,
              ),
            ],
          ),
        ],
      );
    }

    final _InlineResult inline = _compileInlineContainer(
      element,
      state,
      rowScope,
    );
    if (inline.spans.isEmpty) {
      return null;
    }
    return PrintParagraphBlock(
      id: state.nextId('p'),
      spans: inline.spans,
      alignment: alignment,
      marginTop: 2,
      marginBottom: 4,
    );
  }

  bool _hasBlockChildren(dom.Element element) {
    const Set<String> blockTags = <String>{
      'table',
      'div',
      'p',
      'section',
      'ul',
      'ol',
      'hr',
      'h1',
      'h2',
      'h3',
      'h4',
      'h5',
      'h6',
      'junny-pagebreak',
      'junny-approval',
    };
    for (final dom.Element child in element.children) {
      if (blockTags.contains((child.localName ?? '').toLowerCase())) {
        return true;
      }
    }
    return false;
  }

  PrintSpanGridBlock _compileTable(
    dom.Element tableElement,
    _CompileState state, {
    required _RowScope? parentScope,
    required bool insideTableCell,
  }) {
    final Map<String, String> tableStyle = _parseInlineStyle(
      tableElement.attributes['style'],
    );
    final bool hasBorderAttr = tableElement.attributes['border'] != '0';
    final bool borderHidden =
        tableStyle['border-style']?.contains('hidden') == true ||
        tableStyle['border'] == 'none' ||
        tableStyle['border'] == '0';
    final bool showBorder = hasBorderAttr && !borderHidden;
    final bool collapseOuterBorder =
        insideTableCell &&
        (borderHidden || tableStyle['width']?.contains('100%') == true);

    final String? tableKey = _detectTableKey(tableElement);
    final Object? rawTableData =
        (tableKey != null && tableKey.isNotEmpty && tableKey != 'headTable')
            ? state.data[tableKey]
            : null;
    final List<Map<String, dynamic>>? subRows = rawTableData is List
        ? rawTableData
            .whereType<Map<Object?, Object?>>()
            .map((Map<Object?, Object?> m) => Map<String, dynamic>.from(m))
            .toList()
        : null;

    final List<dom.Element> theadRows = <dom.Element>[];
    final List<dom.Element> tbodyRows = <dom.Element>[];
    for (final dom.Element child in tableElement.children) {
      final String childTag = (child.localName ?? '').toLowerCase();
      if (childTag == 'thead') {
        theadRows.addAll(
          child.children.where(
            (dom.Element e) => (e.localName ?? '').toLowerCase() == 'tr',
          ),
        );
      } else if (childTag == 'tbody' || childTag == 'tfoot') {
        tbodyRows.addAll(
          child.children.where(
            (dom.Element e) => (e.localName ?? '').toLowerCase() == 'tr',
          ),
        );
      } else if (childTag == 'tr') {
        tbodyRows.add(child);
      }
    }

    final List<PrintSpanGridRow> builtRows = <PrintSpanGridRow>[];
    final List<double?> colWeightHints = <double?>[];

    void recordRow(
      dom.Element tr, {
      required bool isHeader,
      required _RowScope? scope,
    }) {
      final PrintSpanGridRow row = _compileTableRow(
        tr,
        state,
        isHeader: isHeader,
        scope: scope,
        tableShowBorder: showBorder,
        colWeightHints: colWeightHints,
      );
      if (row.cells.isNotEmpty) {
        builtRows.add(row);
      }
    }

    // 1. 编译 thead 行（跨页重复表头）
    for (final dom.Element tr in theadRows) {
      recordRow(tr, isHeader: true, scope: parentScope);
    }

    // 2. 编译 tbody 行（若是子表数组 T1/T2... 则展开循环）
    if (subRows != null && tableKey != null) {
      final List<dom.Element> titleRows = <dom.Element>[];
      final List<dom.Element> templateRows = <dom.Element>[];
      for (final dom.Element tr in tbodyRows) {
        final bool isTemplateRow =
            tr.innerHtml.contains('{') || tr.innerHtml.contains('data-tag');
        if (isTemplateRow) {
          templateRows.add(tr);
        } else if (templateRows.isEmpty) {
          titleRows.add(tr);
        }
      }

      for (final dom.Element tr in titleRows) {
        recordRow(tr, isHeader: true, scope: parentScope);
      }

      for (int idx = 0; idx < subRows.length; idx++) {
        final _RowScope itemScope = _RowScope(
          tableKey: tableKey,
          rowIndex: idx,
          rowData: subRows[idx],
        );
        for (final dom.Element tr in templateRows) {
          recordRow(tr, isHeader: false, scope: itemScope);
        }
      }
    } else {
      for (final dom.Element tr in tbodyRows) {
        final bool allTh = tr.children.isNotEmpty &&
            tr.children.every(
              (dom.Element e) => (e.localName ?? '').toLowerCase() == 'th',
            );
        recordRow(tr, isHeader: allTh, scope: parentScope);
      }
    }

    final int colCount = _computeGridColumnCount(builtRows);
    final List<double> weights = List<double>.generate(
      colCount > 0 ? colCount : 1,
      (int i) =>
          (i < colWeightHints.length && colWeightHints[i] != null && colWeightHints[i]! > 0)
              ? colWeightHints[i]!
              : 1.0,
    );

    return PrintSpanGridBlock(
      id: state.nextId('table'),
      columnWeights: weights,
      rows: builtRows,
      showBorder: showBorder,
      collapseOuterBorder: collapseOuterBorder,
      borderColorHex: tableStyle['border-color'],
      repeatHeader: true,
    );
  }

  PrintSpanGridRow _compileTableRow(
    dom.Element tr,
    _CompileState state, {
    required bool isHeader,
    required _RowScope? scope,
    required bool tableShowBorder,
    required List<double?> colWeightHints,
  }) {
    final Map<String, String> trStyle = _parseInlineStyle(
      tr.attributes['style'],
    );
    final double? minHeight = _parseCssSizePt(trStyle['height']);
    final List<PrintSpanGridCell> cells = <PrintSpanGridCell>[];

    int colCursor = 0;
    for (final dom.Element cellEl in tr.children) {
      final String cellTag = (cellEl.localName ?? '').toLowerCase();
      if (cellTag != 'td' && cellTag != 'th') continue;

      final int colSpan =
          (int.tryParse(cellEl.attributes['colspan'] ?? '1') ?? 1).clamp(1, 64);
      final int rowSpan =
          (int.tryParse(cellEl.attributes['rowspan'] ?? '1') ?? 1).clamp(1, 64);
      final Map<String, String> cellStyle = _parseInlineStyle(
        cellEl.attributes['style'],
      );
      final bool isHeaderCell = isHeader || cellTag == 'th';
      final PrintTextAlignment alignment = _parseAlignment(
        cellEl,
        cellStyle,
        fallback: isHeaderCell
            ? PrintTextAlignment.center
            : PrintTextAlignment.left,
      );
      final PrintVerticalAlignment vAlign = _parseVerticalAlignment(
        cellEl.attributes['valign'] ?? cellStyle['vertical-align'],
      );

      // 解析列宽百分比 / 像素提示（仅当 colSpan == 1 时记录）
      if (colSpan == 1) {
        final double? widthHint = _parseColumnWeightHint(
          cellStyle['width'] ?? cellEl.attributes['width'],
        );
        if (widthHint != null && widthHint > 0) {
          while (colWeightHints.length <= colCursor) {
            colWeightHints.add(null);
          }
          colWeightHints[colCursor] ??= widthHint;
        }
      }
      colCursor += colSpan;

      final bool cellHasNestedTable = cellEl.querySelector('table') != null;

      if (cellHasNestedTable) {
        final List<PrintBlock> nested = _compileNodes(
          cellEl.nodes,
          state,
          rowScope: scope,
          insideTableCell: true,
        );
        cells.add(
          PrintSpanGridCell(
            value: const PrintTextCell(''),
            colSpan: colSpan,
            rowSpan: rowSpan,
            nestedBlocks: nested,
            backgroundColorHex:
                cellStyle['background-color'] ?? trStyle['background-color'],
            textColorHex: cellStyle['color'],
            hasBorder: tableShowBorder,
            paddingHorizontal: 0,
            paddingVertical: 0,
            alignment: alignment,
            verticalAlignment: vAlign,
            isHeader: isHeaderCell,
          ),
        );
        continue;
      }

      final PrintCellValue cellValue = _compileTableCellValue(
        cellEl,
        state,
        scope,
        alignment: alignment,
        forceBold: isHeaderCell,
        inheritedColorHex: cellStyle['color'],
      );

      cells.add(
        PrintSpanGridCell(
          value: cellValue,
          colSpan: colSpan,
          rowSpan: rowSpan,
          backgroundColorHex:
              cellStyle['background-color'] ?? trStyle['background-color'],
          textColorHex: cellStyle['color'],
          hasBorder: tableShowBorder &&
              cellStyle['border-style']?.contains('hidden') != true,
          alignment: alignment,
          verticalAlignment: vAlign,
          isHeader: isHeaderCell,
        ),
      );
    }

    return PrintSpanGridRow(
      cells: cells,
      isHeader: isHeader,
      minHeight: minHeight,
      backgroundColorHex: trStyle['background-color'],
    );
  }

  PrintCellValue _compileTableCellValue(
    dom.Element cellEl,
    _CompileState state,
    _RowScope? scope, {
    required PrintTextAlignment alignment,
    required bool forceBold,
    String? inheritedColorHex,
  }) {
    final PrintCellValue? special = _tryCompileSpecialCell(
      cellEl,
      state,
      scope,
      alignment: alignment,
    );
    if (special != null) return special;

    final _InlineResult inline = _compileInlineContainer(
      cellEl,
      state,
      scope,
      inheritedBold: forceBold,
      inheritedColorHex: inheritedColorHex,
    );

    if (inline.spans.isEmpty) {
      return PrintTextCell('', alignment: alignment, bold: forceBold);
    }
    if (inline.spans.length == 1 &&
        !inline.spans.first.italic &&
        !inline.spans.first.underline &&
        !inline.spans.first.lineThrough &&
        inline.spans.first.fontSize == null &&
        inline.spans.first.backgroundColorHex == null) {
      final PrintRichSpan single = inline.spans.first;
      return PrintTextCell(
        single.text,
        alignment: alignment,
        bold: single.bold || forceBold,
        colorHex: single.colorHex ?? inheritedColorHex,
      );
    }
    return PrintRichSpanCell(inline.spans, alignment: alignment);
  }

  /// 检测并编译单元格或段落内的 `&lt;img&gt;` / `&lt;qrCode&gt;` / `&lt;barCode&gt;` / `<img>` 富媒体元素。
  PrintCellValue? _tryCompileSpecialCell(
    dom.Element element,
    _CompileState state,
    _RowScope? scope, {
    required PrintTextAlignment alignment,
  }) {
    // 1. 直接 <img> 子元素（例如审批签名或模板内嵌图）
    final List<dom.Element> imgTags = element.querySelectorAll('img');
    if (imgTags.isNotEmpty && element.text.trim().isEmpty) {
      final List<PrintImageSource> imgs = <PrintImageSource>[];
      for (final dom.Element imgEl in imgTags) {
        final PrintImageSource? parsed = _parseImgElement(imgEl, state.context);
        if (parsed != null) imgs.add(parsed);
      }
      if (imgs.isNotEmpty) {
        return PrintImageCell(
          imgs,
          maxWidth: imgs.first.width,
          maxHeight: imgs.first.height ?? 80,
          alignment: alignment,
        );
      }
    }

    final String innerHtml = element.innerHtml;

    // 2. &lt;qrCode width="80" height="80"&gt;...&lt;/qrCode&gt;
    final RegExpMatch? qrMatch = RegExp(
      r'&lt;qrCode([\s\S]*?)&gt;([\s\S]*?)&lt;/qrCode&gt;',
      caseSensitive: false,
    ).firstMatch(innerHtml);
    if (qrMatch != null) {
      final String attrs = qrMatch.group(1) ?? '';
      final String bodyHtml = qrMatch.group(2) ?? '';
      final String resolved = _resolveFragmentValue(bodyHtml, state, scope).trim();
      if (resolved.isEmpty) {
        return PrintTextCell('', alignment: alignment);
      }
      final double width = _extractAttrDouble(attrs, 'width') ?? 72;
      final double height = _extractAttrDouble(attrs, 'height') ?? width;
      return PrintBarcodeCell(
        PrintBarcodeSpec(
          type: PrintBarcodeType.qrCode,
          data: resolved,
          width: width,
          height: height,
        ),
        alignment: alignment,
      );
    }

    // 3. &lt;barCode width="120" height="40"&gt;...&lt;/barCode&gt;
    final RegExpMatch? barMatch = RegExp(
      r'&lt;barCode([\s\S]*?)&gt;([\s\S]*?)&lt;/barCode&gt;',
      caseSensitive: false,
    ).firstMatch(innerHtml);
    if (barMatch != null) {
      final String attrs = barMatch.group(1) ?? '';
      final String bodyHtml = barMatch.group(2) ?? '';
      final String resolved = _resolveFragmentValue(bodyHtml, state, scope).trim();
      if (resolved.isEmpty) {
        return PrintTextCell('', alignment: alignment);
      }
      final double width = _extractAttrDouble(attrs, 'width') ?? 120;
      final double height = _extractAttrDouble(attrs, 'height') ?? 40;
      return PrintBarcodeCell(
        PrintBarcodeSpec(
          type: PrintBarcodeType.code128,
          data: resolved,
          width: width,
          height: height,
        ),
        alignment: alignment,
      );
    }

    // 4. &lt;img width="80" height="80"&gt;...&lt;/img&gt;
    final RegExpMatch? imgMatch = RegExp(
      r'&lt;img([\s\S]*?)&gt;([\s\S]*?)&lt;/img&gt;',
      caseSensitive: false,
    ).firstMatch(innerHtml);
    if (imgMatch != null) {
      final String attrs = imgMatch.group(1) ?? '';
      final String bodyHtml = imgMatch.group(2) ?? '';
      final String resolved = _resolveFragmentValue(bodyHtml, state, scope).trim();
      final double? width = _extractAttrDouble(attrs, 'width');
      final double? height = _extractAttrDouble(attrs, 'height');
      final List<PrintImageSource> images = _parseImageValueList(
        resolved,
        baseUrl: state.context.baseUrl,
        width: width,
        height: height,
      );
      if (images.isEmpty) {
        return PrintTextCell('', alignment: alignment);
      }
      return PrintImageCell(
        images,
        maxWidth: width,
        maxHeight: height ?? 80,
        alignment: alignment,
      );
    }

    return null;
  }

  static const Set<String> _ignoredNonContentTags = <String>{
    'script',
    'style',
    'head',
    'meta',
    'link',
    'title',
    'noscript',
    'template',
    'iframe',
    'object',
    'embed',
  };

  /// 对内联容器（p/h1..h6/td/th/li/span）完成函数求值、占位符替换和富文本 span 提取。
  _InlineResult _compileInlineContainer(
    dom.Element element,
    _CompileState state,
    _RowScope? scope, {
    bool inheritedBold = false,
    bool inheritedItalic = false,
    bool inheritedUnderline = false,
    bool inheritedLineThrough = false,
    double? inheritedFontSize,
    String? inheritedColorHex,
    String? inheritedBgHex,
  }) {
    final String rootTag = (element.localName ?? '').toLowerCase();
    if (_ignoredNonContentTags.contains(rootTag)) {
      return const _InlineResult(<PrintRichSpan>[]);
    }

    // 先把本节点 HTML 内的 5 大函数和 <span data-tag="..."> 替换成求值后的文本，再遍历内联样式树
    final String evaluatedHtml = _evaluateHtmlExpressions(
      element.innerHtml,
      state,
      scope,
    );
    final dom.DocumentFragment evaluatedFragment =
        html_parser.parseFragment(evaluatedHtml);

    final List<PrintRichSpan> spans = <PrintRichSpan>[];
    final Map<String, String> selfStyle = _parseInlineStyle(
      element.attributes['style'],
    );
    final bool baseBold = inheritedBold || _isBoldStyle(selfStyle);
    final bool baseItalic = inheritedItalic || _isItalicStyle(selfStyle);
    final bool baseUnderline =
        inheritedUnderline || _isUnderlineStyle(selfStyle);
    final bool baseLineThrough =
        inheritedLineThrough || _isLineThroughStyle(selfStyle);
    final double? baseFontSize =
        _parseCssSizePt(selfStyle['font-size']) ?? inheritedFontSize;
    final String? baseColor = selfStyle['color'] ?? inheritedColorHex;
    final String? baseBg = selfStyle['background-color'] ?? inheritedBgHex;

    void walk(
      List<dom.Node> nodes, {
      required bool bold,
      required bool italic,
      required bool underline,
      required bool lineThrough,
      required double? fontSize,
      required String? colorHex,
      required String? bgHex,
    }) {
      for (final dom.Node node in nodes) {
        if (node is dom.Text) {
          final String text = node.text.replaceAll('\u00A0', ' ');
          if (text.isNotEmpty) {
            spans.add(
              PrintRichSpan(
                text: text,
                bold: bold,
                italic: italic,
                underline: underline,
                lineThrough: lineThrough,
                fontSize: fontSize,
                colorHex: colorHex,
                backgroundColorHex: bgHex,
              ),
            );
          }
          continue;
        }
        if (node is! dom.Element) continue;
        final String tag = (node.localName ?? '').toLowerCase();
        if (_ignoredNonContentTags.contains(tag)) {
          continue;
        }
        if (tag == 'br') {
          spans.add(const PrintRichSpan(text: '\n'));
          continue;
        }
        final Map<String, String> st = _parseInlineStyle(
          node.attributes['style'],
        );
        walk(
          node.nodes,
          bold: bold || tag == 'strong' || tag == 'b' || _isBoldStyle(st),
          italic: italic || tag == 'em' || tag == 'i' || _isItalicStyle(st),
          underline: underline || tag == 'u' || _isUnderlineStyle(st),
          lineThrough:
              lineThrough || tag == 's' || tag == 'del' || _isLineThroughStyle(st),
          fontSize: _parseCssSizePt(st['font-size']) ?? fontSize,
          colorHex: st['color'] ?? colorHex,
          bgHex: st['background-color'] ?? bgHex,
        );
      }
    }

    walk(
      evaluatedFragment.nodes,
      bold: baseBold,
      italic: baseItalic,
      underline: baseUnderline,
      lineThrough: baseLineThrough,
      fontSize: baseFontSize,
      colorHex: baseColor,
      bgHex: baseBg,
    );

    // 合并相邻样式完全相同的 span，保持轻量化
    final List<PrintRichSpan> merged = <PrintRichSpan>[];
    for (final PrintRichSpan span in spans) {
      if (merged.isNotEmpty) {
        final PrintRichSpan prev = merged.last;
        if (prev.bold == span.bold &&
            prev.italic == span.italic &&
            prev.underline == span.underline &&
            prev.lineThrough == span.lineThrough &&
            prev.fontSize == span.fontSize &&
            prev.colorHex == span.colorHex &&
            prev.backgroundColorHex == span.backgroundColorHex) {
          merged[merged.length - 1] = prev.copyWith(text: prev.text + span.text);
          continue;
        }
      }
      merged.add(span);
    }

    return _InlineResult(merged);
  }

  /// 求值 HTML 片段中的 5 大内置函数及 `<span data-tag="...">` 占位符。
  String _evaluateHtmlExpressions(
    String html,
    _CompileState state,
    _RowScope? scope,
  ) {
    String out = html;

    // 1. 剥离外层函数包裹 span（例如 <span data-tag="thousands">千位分隔符(...)</span>）
    //    并优先求值 5 大内置函数
    out = _replaceFunctionCall(
      out,
      '千位分隔符',
      (String rawArg, String? secondArg) {
        final Object? val = _resolveArgumentRawValue(rawArg, state, scope);
        final int? place = secondArg != null && secondArg.isNotEmpty
            ? int.tryParse(secondArg)
            : null;
        return _escapeHtmlText(
          PrintFormatters.thousands(val, decimals: place),
        );
      },
    );

    out = _replaceFunctionCall(
      out,
      '大写金额',
      (String rawArg, String? _) {
        final Object? val = _resolveArgumentRawValue(rawArg, state, scope);
        return _escapeHtmlText(PrintFormatters.amountInWords(val));
      },
    );

    out = _replaceFunctionCall(
      out,
      '数据字典',
      (String rawArg, String? dictId) {
        final Object? val = _resolveArgumentRawValue(rawArg, state, scope);
        final List<PrintDictionaryEntry> entries =
            state.context.lookupDictionary(dictId ?? '');
        return _escapeHtmlText(PrintFormatters.resolveDictionary(val, entries));
      },
    );

    out = _replaceFunctionCall(
      out,
      '静态选项',
      (String rawArg, String? mapping) {
        final Object? val = _resolveArgumentRawValue(rawArg, state, scope);
        return _escapeHtmlText(
          PrintFormatters.resolveStaticOptions(val, mapping ?? ''),
        );
      },
    );

    out = _replaceFunctionCall(
      out,
      '日期选择',
      (String rawArg, String? format) {
        final Object? val = _resolveArgumentRawValue(rawArg, state, scope);
        final String pattern =
            (format == null || format.isEmpty) ? 'yyyy-MM-dd HH:mm:ss' : format;
        return _escapeHtmlText(PrintFormatters.formatDate(val, pattern: pattern));
      },
    );

    // 2. 替换剩余普通 <span ... data-tag="headTable.xxx">{xxx}</span> 或 <span data-tag="T1.xxx">{xxx}</span>
    out = out.replaceAllMapped(
      RegExp(
        r'''<span\b([^>]*\bdata-tag\s*=\s*["']([^"']+)["'][^>]*)>([\s\S]*?)</span>''',
        caseSensitive: false,
      ),
      (Match m) {
        final String attrs = m.group(1) ?? '';
        final String dataTag = m.group(2) ?? '';
        final String body = m.group(3) ?? '';
        if (_wrapperFunctionTags.contains(dataTag)) {
          return '<span$attrs>$body</span>';
        }
        final Object? rawVal = _resolveDataTagValue(
          dataTag: dataTag,
          innerText: body,
          state: state,
          scope: scope,
        );
        final String strVal = _formatScalarPreservingZeroAndFalse(rawVal);
        // 保留 span 外壳以继承颜色/字体样式，只替换内部 {xxx}
        final String replacedBody = body.contains('{')
            ? body.replaceAll(RegExp(r'\{[^}]*\}'), _escapeHtmlText(strVal))
            : _escapeHtmlText(strVal);
        return '<span$attrs>$replacedBody</span>';
      },
    );

    // 3. 替换无 data-tag 的裸 {field} 占位符
    out = _evaluateRawText(out, state, scope, escapeHtml: true);
    return out;
  }

  /// 匹配并替换 `fnName(arg1)` 或 `fnName(arg1, arg2)`，支持第一个参数为 `<span data-tag="...">{...}</span>` 或字面值。
  String _replaceFunctionCall(
    String input,
    String fnName,
    String Function(String firstArg, String? secondArg) evaluator,
  ) {
    final RegExp spanArgPattern = RegExp(
      '${RegExp.escape(fnName)}\\s*\\(\\s*(<span\\b[^>]*>[\\s\\S]*?</span>)(?:\\s*,\\s*([^)]*))?\\s*\\)',
      caseSensitive: false,
    );
    String result = input.replaceAllMapped(spanArgPattern, (Match m) {
      final String first = m.group(1) ?? '';
      final String? second = _stripQuotes(m.group(2));
      return evaluator(first, second);
    });

    final RegExp plainArgPattern = RegExp(
      '${RegExp.escape(fnName)}\\s*\\(([^()<>]+?)\\)',
      caseSensitive: false,
    );
    result = result.replaceAllMapped(plainArgPattern, (Match m) {
      final String rawInside = m.group(1) ?? '';
      final int comma = rawInside.indexOf(',');
      if (comma == -1) {
        return evaluator(rawInside.trim(), null);
      }
      final String first = rawInside.substring(0, comma).trim();
      final String second =
          _stripQuotes(rawInside.substring(comma + 1).trim()) ?? '';
      return evaluator(first, second);
    });

    return result;
  }

  Object? _resolveArgumentRawValue(
    String rawArg,
    _CompileState state,
    _RowScope? scope,
  ) {
    final RegExpMatch? spanMatch = RegExp(
      r'''data-tag\s*=\s*["']([^"']+)["'][^>]*>([\s\S]*?)</span>''',
      caseSensitive: false,
    ).firstMatch(rawArg);
    if (spanMatch != null) {
      return _resolveDataTagValue(
        dataTag: spanMatch.group(1) ?? '',
        innerText: spanMatch.group(2) ?? '',
        state: state,
        scope: scope,
      );
    }

    final RegExpMatch? braceMatch = RegExp(r'^\{([^}]+)\}$').firstMatch(rawArg.trim());
    if (braceMatch != null) {
      return _lookupField(braceMatch.group(1)!.trim(), null, state, scope);
    }

    return _stripQuotes(rawArg) ?? rawArg.trim();
  }

  Object? _resolveDataTagValue({
    required String dataTag,
    required String innerText,
    required _CompileState state,
    required _RowScope? scope,
  }) {
    final List<String> tagParts = dataTag.split('.');
    final String tableKey = tagParts.first.trim();
    String? fieldName;
    final RegExpMatch? braceMatch = RegExp(r'\{([^}]+)\}').firstMatch(innerText);
    if (braceMatch != null) {
      fieldName = braceMatch.group(1)!.trim();
    } else if (tagParts.length >= 2) {
      fieldName = tagParts.sublist(1).join('.').trim();
    }
    if (fieldName == null || fieldName.isEmpty) return '';
    return _lookupField(fieldName, tableKey, state, scope);
  }

  Object? _lookupField(
    String fieldName,
    String? explicitTableKey,
    _CompileState state,
    _RowScope? scope,
  ) {
    if (explicitTableKey != null &&
        explicitTableKey.isNotEmpty &&
        explicitTableKey != 'headTable') {
      if (scope != null && scope.tableKey == explicitTableKey) {
        if (scope.rowData.containsKey(fieldName)) {
          return scope.rowData[fieldName];
        }
      }
      final Object? tableData = state.data[explicitTableKey];
      if (tableData is List) {
        final List<String> joined = <String>[];
        for (final Object? item in tableData) {
          if (item is Map && item.containsKey(fieldName)) {
            final String s = _formatScalarPreservingZeroAndFalse(item[fieldName]);
            if (s.isNotEmpty) joined.add(s);
          }
        }
        return joined.join('-');
      }
    }

    if (scope != null && scope.rowData.containsKey(fieldName)) {
      return scope.rowData[fieldName];
    }
    if (state.data.containsKey(fieldName)) {
      return state.data[fieldName];
    }
    return '';
  }

  String _resolveFragmentValue(
    String fragmentHtml,
    _CompileState state,
    _RowScope? scope,
  ) {
    final String evaluated = _evaluateHtmlExpressions(fragmentHtml, state, scope);
    return html_parser.parseFragment(evaluated).text ?? '';
  }

  String _evaluateRawText(
    String text,
    _CompileState state,
    _RowScope? scope, {
    bool escapeHtml = false,
  }) {
    if (!text.contains('{')) return text;
    return text.replaceAllMapped(RegExp(r'\{([a-zA-Z0-9_.-]+)\}'), (Match m) {
      final String token = m.group(1)!;
      String? tableKey;
      String field = token;
      if (token.contains('.')) {
        final int dot = token.indexOf('.');
        tableKey = token.substring(0, dot);
        field = token.substring(dot + 1);
      }
      final Object? val = _lookupField(field, tableKey, state, scope);
      final String str = _formatScalarPreservingZeroAndFalse(val);
      return escapeHtml ? _escapeHtmlText(str) : str;
    });
  }

  String _formatScalarPreservingZeroAndFalse(Object? value) {
    if (value == null) return '';
    if (value is bool) return value ? 'true' : 'false';
    if (value is num) return value == 0 ? '0' : value.toString();
    return value.toString();
  }

  String? _detectTableKey(dom.Element tableElement) {
    // 仅检测直接归属当前 table（优先 tbody）的 span[data-tag]，排除 headTable
    for (final dom.Element span in tableElement.querySelectorAll('span[data-tag]')) {
      String? dataTag = span.attributes['data-tag'];
      if (dataTag == null || dataTag.isEmpty) continue;
      if (_wrapperFunctionTags.contains(dataTag)) {
        final dom.Element? inner = span.querySelector('span[data-tag]');
        dataTag = inner?.attributes['data-tag'];
      }
      if (dataTag == null || dataTag.isEmpty) continue;
      final String prefix = dataTag.split('.').first.trim();
      if (prefix.isNotEmpty &&
          prefix != 'headTable' &&
          !_wrapperFunctionTags.contains(prefix)) {
        return prefix;
      }
    }
    return null;
  }

  List<PrintImageSource> _parseImageValueList(
    String rawValue, {
    String? baseUrl,
    double? width,
    double? height,
  }) {
    if (rawValue.trim().isEmpty) return const <PrintImageSource>[];
    final List<PrintImageSource> images = <PrintImageSource>[];

    void addUrl(String rawUrl, {String? name}) {
      final String trimmed = rawUrl.trim();
      if (trimmed.isEmpty || !_isAllowedImageSrc(trimmed)) return;
      final String resolvedUrl = _resolveUrl(trimmed, baseUrl);
      images.add(
        PrintImageSource.url(
          resolvedUrl,
          name: name,
          width: width,
          height: height,
        ),
      );
    }

    final String trimmed = rawValue.trim();
    if (trimmed.startsWith('[')) {
      try {
        final Object? decoded = jsonDecode(trimmed);
        if (decoded is List) {
          for (final Object? item in decoded) {
            if (item is Map) {
              final String? url =
                  (item['url'] ?? item['fileUrl'] ?? item['src'])?.toString();
              if (url != null) {
                addUrl(
                  url,
                  name: (item['name'] ?? item['fileName'])?.toString(),
                );
              }
            } else if (item is String) {
              addUrl(item);
            }
          }
          return images;
        }
      } catch (_) {
        // 非 JSON 回退为单链接
      }
    }
    addUrl(trimmed);
    return images;
  }

  PrintImageSource? _parseImgElement(
    dom.Element img,
    HtmlTemplateCompileContext context,
  ) {
    final String? src = img.attributes['src']?.trim();
    if (src == null || src.isEmpty || !_isAllowedImageSrc(src)) return null;
    final Map<String, String> st = _parseInlineStyle(img.attributes['style']);
    final double? width = _parseCssSizePt(st['width'] ?? img.attributes['width']);
    final double? height =
        _parseCssSizePt(st['height'] ?? img.attributes['height']);
    return PrintImageSource.url(
      _resolveUrl(src, context.baseUrl),
      width: width,
      height: height,
      altText: img.attributes['alt'],
    );
  }

  static final RegExp _uriSchemePattern = RegExp(r'^[a-z][a-z0-9+.-]*:');

  static bool _isAllowedImageSrc(String rawSrc) {
    final String cleaned =
        rawSrc.replaceAll(RegExp(r'[\x00-\x20]+'), '').toLowerCase();
    if (cleaned.isEmpty) return false;
    if (cleaned.startsWith('http://') ||
        cleaned.startsWith('https://') ||
        cleaned.startsWith('data:image/') ||
        cleaned.startsWith('assets/') ||
        cleaned.startsWith('packages/')) {
      return true;
    }
    if (cleaned.startsWith('javascript:') ||
        cleaned.startsWith('vbscript:') ||
        cleaned.startsWith('file:') ||
        cleaned.startsWith('data:')) {
      return false;
    }
    // 阻断其他未知显式 URI scheme（遵循 RFC 3986），允许相对路径
    if (_uriSchemePattern.hasMatch(cleaned)) {
      return false;
    }
    return true;
  }

  String _resolveUrl(String url, String? baseUrl) {
    final String lower = url.toLowerCase();
    if (lower.startsWith('http://') ||
        lower.startsWith('https://') ||
        lower.startsWith('data:image/') ||
        lower.startsWith('assets/') ||
        lower.startsWith('packages/')) {
      return url;
    }
    if (baseUrl == null || baseUrl.trim().isEmpty) return url;
    final String cleanBase = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    final String cleanPath = url.startsWith('/') ? url : '/$url';
    return '$cleanBase$cleanPath';
  }

  int _computeGridColumnCount(List<PrintSpanGridRow> rows) {
    int maxCols = 0;
    final List<int> activeRowSpans = <int>[];
    for (final PrintSpanGridRow row in rows) {
      int col = 0;
      for (final PrintSpanGridCell cell in row.cells) {
        while (col < activeRowSpans.length && activeRowSpans[col] > 0) {
          col++;
        }
        final int endCol = col + cell.colSpan;
        while (activeRowSpans.length < endCol) {
          activeRowSpans.add(0);
        }
        for (int c = col; c < endCol; c++) {
          activeRowSpans[c] = cell.rowSpan;
        }
        col = endCol;
      }
      if (activeRowSpans.length > maxCols) {
        maxCols = activeRowSpans.length;
      }
      for (int i = 0; i < activeRowSpans.length; i++) {
        if (activeRowSpans[i] > 0) activeRowSpans[i]--;
      }
    }
    return maxCols;
  }

  Map<String, String> _parseInlineStyle(String? styleAttr) {
    final Map<String, String> map = <String, String>{};
    if (styleAttr == null || styleAttr.trim().isEmpty) return map;
    for (final String part in styleAttr.split(';')) {
      final int colon = part.indexOf(':');
      if (colon <= 0) continue;
      final String k = part.substring(0, colon).trim().toLowerCase();
      final String v = part.substring(colon + 1).trim();
      if (k.isNotEmpty && v.isNotEmpty) {
        map[k] = v;
      }
    }
    return map;
  }

  PrintTextAlignment _parseAlignment(
    dom.Element el,
    Map<String, String> style, {
    PrintTextAlignment fallback = PrintTextAlignment.left,
  }) {
    final String raw =
        (style['text-align'] ?? el.attributes['align'] ?? '').toLowerCase();
    if (raw.contains('center')) return PrintTextAlignment.center;
    if (raw.contains('right')) return PrintTextAlignment.right;
    if (raw.contains('left')) return PrintTextAlignment.left;
    return fallback;
  }

  PrintVerticalAlignment _parseVerticalAlignment(String? raw) {
    final String lower = (raw ?? '').toLowerCase();
    if (lower.contains('top')) return PrintVerticalAlignment.top;
    if (lower.contains('bottom')) return PrintVerticalAlignment.bottom;
    return PrintVerticalAlignment.middle;
  }

  bool _isBoldStyle(Map<String, String> st) {
    final String? w = st['font-weight']?.toLowerCase();
    if (w == null) return false;
    if (w.contains('bold')) return true;
    final int? numWeight = int.tryParse(w);
    return numWeight != null && numWeight >= 600;
  }

  bool _isItalicStyle(Map<String, String> st) =>
      st['font-style']?.toLowerCase().contains('italic') == true;

  bool _isUnderlineStyle(Map<String, String> st) =>
      st['text-decoration']?.toLowerCase().contains('underline') == true;

  bool _isLineThroughStyle(Map<String, String> st) =>
      st['text-decoration']?.toLowerCase().contains('line-through') == true;

  double? _parseColumnWeightHint(String? raw) {
    if (raw == null) return null;
    final String cleaned = raw.trim().toLowerCase();
    if (cleaned.endsWith('%')) {
      return double.tryParse(cleaned.substring(0, cleaned.length - 1).trim());
    }
    if (cleaned.endsWith('px')) {
      final double? px =
          double.tryParse(cleaned.substring(0, cleaned.length - 2).trim());
      return px != null ? px / 8.0 : null;
    }
    return double.tryParse(cleaned);
  }

  double? _parseCssSizePt(String? raw) {
    if (raw == null) return null;
    final String cleaned = raw.trim().toLowerCase();
    if (cleaned.endsWith('pt')) {
      return double.tryParse(cleaned.substring(0, cleaned.length - 2).trim());
    }
    if (cleaned.endsWith('px')) {
      final double? px =
          double.tryParse(cleaned.substring(0, cleaned.length - 2).trim());
      return px != null ? px * 0.75 : null;
    }
    return double.tryParse(cleaned);
  }

  double? _extractAttrDouble(String attrs, String name) {
    final RegExpMatch? match = RegExp(
      '$name\\s*=\\s*["\']?([\\d.]+)',
      caseSensitive: false,
    ).firstMatch(attrs);
    if (match == null) return null;
    return double.tryParse(match.group(1)!);
  }

  String? _stripQuotes(String? raw) {
    if (raw == null) return null;
    String s = raw.trim();
    if ((s.startsWith('"') && s.endsWith('"')) ||
        (s.startsWith("'") && s.endsWith("'"))) {
      s = s.substring(1, s.length - 1);
    }
    return s;
  }

  String _escapeHtmlText(String text) {
    return text
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;');
  }
}

class _CompileState {
  _CompileState({
    required this.data,
    required this.context,
  });

  final Map<String, dynamic> data;
  final HtmlTemplateCompileContext context;
  int _counter = 0;

  String nextId(String prefix) => '${prefix}_${_counter++}';
}

class _RowScope {
  const _RowScope({
    required this.tableKey,
    required this.rowIndex,
    required this.rowData,
  });

  final String tableKey;
  final int rowIndex;
  final Map<String, dynamic> rowData;
}

class _InlineResult {
  const _InlineResult(this.spans);

  final List<PrintRichSpan> spans;
}
