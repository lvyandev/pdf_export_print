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

part 'html_template_compiler_blocks.dart';
part 'html_template_compiler_inline.dart';
part 'html_template_compiler_utils.dart';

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
/// - 系统变量（`{systemPrinter}`、`{systemPrintTime}`、`{systemApprovalContent}`），
///   其中 `{systemPrinter}` / `{systemPrintTime}` 仅在文本求值阶段注入，彻底阻断 HTML/标签注入；
/// - 主表占位符 `<span data-tag="headTable.xxx">{xxx}</span>` 与子表循环 `T1.*`/`T2.*`；
/// - 5 大内置函数：`千位分隔符`、`大写金额`、`数据字典`（`id`+`enCode` 双匹配）、`静态选项`、`日期选择`（平衡括号扫描，支持含括号参数）；
/// - 富媒体与条码：`&lt;img&gt;`、`&lt;qrCode&gt;`、`&lt;barCode&gt;`（线性无回溯扫描）、`<!-- pagebreak -->`；
/// - `table` 的 `colspan`/`rowspan`/嵌套表 `collapseBorder`/列宽百分比/边框/对齐/背景色，
///   全链路内置 [maxNestingDepth] 深度保护杜绝栈溢出 DoS。
class HtmlTemplateCompiler {
  const HtmlTemplateCompiler();

  /// DOM / 表格 / 内联样式树的最大安全递归深度（超限时安全展平为纯文本防 StackOverflowError）。
  static const int maxNestingDepth = 32;

  static const Set<String> _wrapperFunctionTags = <String>{
    'thousands',
    'isAmountChinese',
    'junnyDictionary',
    'junnyDate',
    'staticOption',
  };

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
    'svg',
    'math',
    'textarea',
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

    // 仅替换内部哨兵标签；{systemPrinter} / {systemPrintTime} 留至 DOM 文本求值阶段注入，
    // 彻底阻断通过 printerName/printTime 注入 <img>、<span data-tag=...>、&lt;img&gt; 或 {secret}。
    final String prepared = htmlTemplate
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
      systemPrinter: printerStr,
      systemPrintTime: printTimeStr,
    );

    final List<PrintBlock> compiledBlocks = _compileNodes(
      fragment.nodes,
      state,
      rowScope: null,
      insideTableCell: false,
      depth: 0,
    );

    return PrintRichHtmlBlock(
      id: id,
      blocks: compiledBlocks,
      sourceHtml: htmlTemplate,
      pageSetupOverride: pageSetupOverride,
    );
  }
}

class _CompileState {
  _CompileState({
    required this.data,
    required this.context,
    required this.systemPrinter,
    required this.systemPrintTime,
  });

  final Map<String, dynamic> data;
  final HtmlTemplateCompileContext context;
  final String systemPrinter;
  final String systemPrintTime;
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
