part of 'html_template_compiler.dart';

extension _HtmlTemplateCompilerInline on HtmlTemplateCompiler {
  /// 检测并编译单元格或段落内的 `&lt;img&gt;` / `&lt;qrCode&gt;` / `&lt;barCode&gt;` / `<img>` 富媒体元素。
  PrintCellValue? _tryCompileSpecialCell(
    dom.Element element,
    _CompileState state,
    _RowScope? scope, {
    required PrintTextAlignment alignment,
  }) {
    // 1. 直接 <img> 子元素（例如审批签名或模板内嵌图，迭代扫描防深嵌套栈溢出）
    final List<dom.Element> imgTags = _collectElementsByTagIterative(
      element,
      'img',
    );
    if (imgTags.isNotEmpty && _extractPlainTextIterative(element.nodes).trim().isEmpty) {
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

    // 快速迭代预检：仅当节点纯文本包含逃逸富媒体标记且深度安全时才序列化 innerHtml
    if (!_hasEscapedSpecialTagHint(element) ||
        _exceedsDepthIterative(element, HtmlTemplateCompiler.maxNestingDepth)) {
      return null;
    }

    final String innerHtml = element.innerHtml;

    // 2. &lt;qrCode width="80" height="80"&gt;...&lt;/qrCode&gt;（线性扫描，杜绝未闭合 O(N^2) 回溯）
    final ({String attrs, String body})? qrMatch = _extractEscapedTag(
      innerHtml,
      'qrCode',
    );
    if (qrMatch != null) {
      final String resolved = _resolveFragmentValue(
        qrMatch.body,
        state,
        scope,
      ).trim();
      if (resolved.isEmpty) {
        return PrintTextCell('', alignment: alignment);
      }
      final double width = _extractAttrDouble(qrMatch.attrs, 'width') ?? 72;
      final double height = _extractAttrDouble(qrMatch.attrs, 'height') ?? width;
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
    final ({String attrs, String body})? barMatch = _extractEscapedTag(
      innerHtml,
      'barCode',
    );
    if (barMatch != null) {
      final String resolved = _resolveFragmentValue(
        barMatch.body,
        state,
        scope,
      ).trim();
      if (resolved.isEmpty) {
        return PrintTextCell('', alignment: alignment);
      }
      final double width = _extractAttrDouble(barMatch.attrs, 'width') ?? 120;
      final double height = _extractAttrDouble(barMatch.attrs, 'height') ?? 40;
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
    final ({String attrs, String body})? imgMatch = _extractEscapedTag(
      innerHtml,
      'img',
    );
    if (imgMatch != null) {
      final String resolved = _resolveFragmentValue(
        imgMatch.body,
        state,
        scope,
      ).trim();
      final double? width = _extractAttrDouble(imgMatch.attrs, 'width');
      final double? height = _extractAttrDouble(imgMatch.attrs, 'height');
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

  bool _hasEscapedSpecialTagHint(dom.Element element) {
    final List<dom.Node> stack = <dom.Node>[];
    for (int i = element.nodes.length - 1; i >= 0; i--) {
      stack.add(element.nodes[i]);
    }
    while (stack.isNotEmpty) {
      final dom.Node node = stack.removeLast();
      if (node is dom.Text) {
        final String lower = node.text.toLowerCase();
        if (lower.contains('<qrcode') ||
            lower.contains('<barcode') ||
            lower.contains('<img')) {
          return true;
        }
      } else if (node is dom.Element) {
        final String tag = (node.localName ?? '').toLowerCase();
        if (HtmlTemplateCompiler._ignoredNonContentTags.contains(tag)) {
          continue;
        }
        for (int i = node.nodes.length - 1; i >= 0; i--) {
          stack.add(node.nodes[i]);
        }
      }
    }
    return false;
  }

  /// 线性 O(N) 提取 `&lt;tagName attrs&gt;body&lt;/tagName&gt;`，彻底消除正则回溯。
  ({String attrs, String body})? _extractEscapedTag(
    String innerHtml,
    String tagName,
  ) {
    final String lower = innerHtml.toLowerCase();
    final String lowerTag = tagName.toLowerCase();
    final String openPrefix = '&lt;$lowerTag';
    final String closeTag = '&lt;/$lowerTag&gt;';

    final int closeIdx = lower.indexOf(closeTag);
    if (closeIdx == -1) return null;

    int searchPos = 0;
    while (searchPos < closeIdx) {
      final int openIdx = lower.indexOf(openPrefix, searchPos);
      if (openIdx == -1 || openIdx >= closeIdx) return null;

      final int afterName = openIdx + openPrefix.length;
      final int gtIdx = lower.indexOf('&gt;', afterName);
      if (gtIdx == -1 || gtIdx > closeIdx) return null;

      if (gtIdx == afterName) {
        return (
          attrs: '',
          body: innerHtml.substring(gtIdx + 4, closeIdx),
        );
      }

      final int nextChar = lower.codeUnitAt(afterName);
      final bool isBoundary = nextChar == 0x20 ||
          nextChar == 0x09 ||
          nextChar == 0x0A ||
          nextChar == 0x0D;
      if (isBoundary) {
        return (
          attrs: innerHtml.substring(afterName, gtIdx),
          body: innerHtml.substring(gtIdx + 4, closeIdx),
        );
      }
      searchPos = afterName;
    }
    return null;
  }

  bool _exceedsDepthIterative(dom.Element root, int maxDepth) {
    final List<({dom.Element el, int depth})> stack =
        <({dom.Element el, int depth})>[(el: root, depth: 0)];
    while (stack.isNotEmpty) {
      final ({dom.Element el, int depth}) current = stack.removeLast();
      if (current.depth >= maxDepth) return true;
      for (final dom.Element child in current.el.children) {
        final String tag = (child.localName ?? '').toLowerCase();
        if (HtmlTemplateCompiler._ignoredNonContentTags.contains(tag)) {
          continue;
        }
        stack.add((el: child, depth: current.depth + 1));
      }
    }
    return false;
  }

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
    int depth = 0,
  }) {
    final String rootTag = (element.localName ?? '').toLowerCase();
    if (HtmlTemplateCompiler._ignoredNonContentTags.contains(rootTag)) {
      return const _InlineResult(<PrintRichSpan>[]);
    }

    final Map<String, String> selfStyle = _parseInlineStyle(
      element.attributes['style'],
    );
    final bool baseBold =
        inheritedBold ||
        rootTag == 'strong' ||
        rootTag == 'b' ||
        _isBoldStyle(selfStyle);
    final bool baseItalic =
        inheritedItalic ||
        rootTag == 'em' ||
        rootTag == 'i' ||
        _isItalicStyle(selfStyle);
    final bool baseUnderline =
        inheritedUnderline || rootTag == 'u' || _isUnderlineStyle(selfStyle);
    final bool baseLineThrough =
        inheritedLineThrough ||
        rootTag == 's' ||
        rootTag == 'del' ||
        _isLineThroughStyle(selfStyle);
    final double? baseFontSize =
        _parseCssSizePt(selfStyle['font-size']) ?? inheritedFontSize;
    final String? baseColor = selfStyle['color'] ?? inheritedColorHex;
    final String? baseBg = selfStyle['background-color'] ?? inheritedBgHex;

    // 深度保护：超深内联嵌套直接迭代展平为纯文本，避免 innerHtml 序列化或递归 walk 栈溢出
    if (depth >= HtmlTemplateCompiler.maxNestingDepth ||
        _exceedsDepthIterative(
          element,
          HtmlTemplateCompiler.maxNestingDepth - depth,
        )) {
      final String flattened = _evaluateRawText(
        _extractPlainTextIterative(element.nodes),
        state,
        scope,
      );
      if (flattened.isEmpty) {
        return const _InlineResult(<PrintRichSpan>[]);
      }
      return _InlineResult(<PrintRichSpan>[
        PrintRichSpan(
          text: flattened,
          bold: baseBold,
          italic: baseItalic,
          underline: baseUnderline,
          lineThrough: baseLineThrough,
          fontSize: baseFontSize,
          colorHex: baseColor,
          backgroundColorHex: baseBg,
        ),
      ]);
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

    void walk(
      List<dom.Node> nodes, {
      required bool bold,
      required bool italic,
      required bool underline,
      required bool lineThrough,
      required double? fontSize,
      required String? colorHex,
      required String? bgHex,
      required int walkDepth,
    }) {
      if (walkDepth >= HtmlTemplateCompiler.maxNestingDepth) {
        final String flat = _extractPlainTextIterative(nodes);
        if (flat.isNotEmpty) {
          spans.add(
            PrintRichSpan(
              text: flat,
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
        return;
      }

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
        if (HtmlTemplateCompiler._ignoredNonContentTags.contains(tag)) {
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
              lineThrough ||
              tag == 's' ||
              tag == 'del' ||
              _isLineThroughStyle(st),
          fontSize: _parseCssSizePt(st['font-size']) ?? fontSize,
          colorHex: st['color'] ?? colorHex,
          bgHex: st['background-color'] ?? bgHex,
          walkDepth: walkDepth + 1,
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
      walkDepth: depth,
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

    // 1. 优先求值 5 大内置函数（采用平衡括号扫描，支持含括号参数如 "1:正常(A)"）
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
        if (HtmlTemplateCompiler._wrapperFunctionTags.contains(dataTag)) {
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

    // 3. 替换无 data-tag 的裸 {field}（含 {systemPrinter}/{systemPrintTime}）占位符，单趟无二次求值
    out = _evaluateRawText(out, state, scope, escapeHtml: true);
    return out;
  }

  /// 基于线性平衡括号扫描匹配并替换 `fnName(arg1)` 或 `fnName(arg1, arg2)`。
  ///
  /// 完整支持：
  /// - 第一个参数为 `<span data-tag="...">{...}</span>`、裸 `{field}` 或字面值；
  /// - 第二个参数包含括号（如 `"1:正常(A),2:异常(B)"`、`1:正常(A)`）、单/双引号及 `&quot;`/`&#39;` 实体引号；
  /// - 未闭合括号安全跳过，严格 O(N) 无正则回溯。
  String _replaceFunctionCall(
    String input,
    String fnName,
    String Function(String firstArg, String? secondArg) evaluator,
  ) {
    if (!input.contains(fnName)) return input;

    final StringBuffer out = StringBuffer();
    final int len = input.length;
    int pos = 0;

    while (pos < len) {
      final int matchStart = input.indexOf(fnName, pos);
      if (matchStart == -1) {
        out.write(input.substring(pos));
        break;
      }

      int cursor = matchStart + fnName.length;
      while (cursor < len && _isAsciiWhitespace(input.codeUnitAt(cursor))) {
        cursor++;
      }

      if (cursor >= len || input.codeUnitAt(cursor) != 0x28 /* ( */) {
        out.write(input.substring(pos, matchStart + fnName.length));
        pos = matchStart + fnName.length;
        continue;
      }

      final int openParen = cursor;
      int parenDepth = 1;
      bool inTag = false;
      int? tagQuote;
      int? argQuote;
      bool inHtmlQuot = false;
      bool inHtmlApos = false;
      int? topLevelComma;
      int closeParen = -1;

      int i = openParen + 1;
      while (i < len) {
        final int ch = input.codeUnitAt(i);

        // 在 HTML 标签（如 <span data-tag="...">）内部：仅维护标签自身引号与 '>' 结束
        if (inTag) {
          if (tagQuote != null) {
            if (ch == tagQuote) {
              tagQuote = null;
            }
          } else if (ch == 0x22 /* " */ || ch == 0x27 /* ' */) {
            tagQuote = ch;
          } else if (ch == 0x3E /* > */) {
            inTag = false;
          }
          i++;
          continue;
        }

        // 在 HTML 实体引号 &quot;...&quot; 内
        if (inHtmlQuot) {
          if (ch == 0x26 /* & */ && input.startsWith('&quot;', i)) {
            inHtmlQuot = false;
            i += 6;
            continue;
          }
          i++;
          continue;
        }

        // 在 HTML 实体单引号 &#39;...&#39; 内
        if (inHtmlApos) {
          if (ch == 0x26 /* & */ && input.startsWith('&#39;', i)) {
            inHtmlApos = false;
            i += 5;
            continue;
          }
          i++;
          continue;
        }

        // 在常规引号 "..." 或 '...' 内（跳过转义字符）
        if (argQuote != null) {
          if (ch == 0x5C /* \ */ && i + 1 < len) {
            i += 2;
            continue;
          }
          if (ch == argQuote) {
            argQuote = null;
          }
          i++;
          continue;
        }

        // 识别进入内联 HTML 标签（如 <span ...> / </span>）
        if (ch == 0x3C /* < */ && i + 1 < len) {
          final int next = input.codeUnitAt(i + 1);
          if (next == 0x2F /* / */ ||
              (next >= 0x41 && next <= 0x5A) ||
              (next >= 0x61 && next <= 0x7A)) {
            inTag = true;
            i++;
            continue;
          }
        }

        // 识别进入参数引号
        if (ch == 0x22 /* " */ || ch == 0x27 /* ' */) {
          argQuote = ch;
          i++;
          continue;
        }
        if (ch == 0x26 /* & */) {
          if (input.startsWith('&quot;', i)) {
            inHtmlQuot = true;
            i += 6;
            continue;
          }
          if (input.startsWith('&#39;', i)) {
            inHtmlApos = true;
            i += 5;
            continue;
          }
        }

        if (ch == 0x28 /* ( */) {
          parenDepth++;
        } else if (ch == 0x29 /* ) */) {
          parenDepth--;
          if (parenDepth == 0) {
            closeParen = i;
            break;
          }
        } else if (ch == 0x2C /* , */ && parenDepth == 1 && topLevelComma == null) {
          topLevelComma = i;
        }
        i++;
      }

      if (closeParen == -1) {
        // 未闭合括号：原样输出并向后推进，避免卡死或误截断
        out.write(input.substring(pos, openParen + 1));
        pos = openParen + 1;
        continue;
      }

      out.write(input.substring(pos, matchStart));
      final String firstArg;
      final String? secondArg;
      if (topLevelComma == null) {
        firstArg = input.substring(openParen + 1, closeParen).trim();
        secondArg = null;
      } else {
        firstArg = input.substring(openParen + 1, topLevelComma).trim();
        secondArg = _stripQuotes(
          input.substring(topLevelComma + 1, closeParen).trim(),
        );
      }
      out.write(evaluator(firstArg, secondArg));
      pos = closeParen + 1;
    }

    return out.toString();
  }

  bool _isAsciiWhitespace(int codeUnit) {
    return codeUnit == 0x20 ||
        codeUnit == 0x09 ||
        codeUnit == 0x0A ||
        codeUnit == 0x0D;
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

    final RegExpMatch? braceMatch = RegExp(
      r'^\{([^}]+)\}$',
    ).firstMatch(rawArg.trim());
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
    final RegExpMatch? braceMatch = RegExp(
      r'\{([^}]+)\}',
    ).firstMatch(innerText);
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
    if (explicitTableKey == null ||
        explicitTableKey.isEmpty ||
        explicitTableKey == 'headTable') {
      if (fieldName == 'systemPrinter') {
        return state.systemPrinter;
      }
      if (fieldName == 'systemPrintTime') {
        return state.systemPrintTime;
      }
    }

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
            final String s = _formatScalarPreservingZeroAndFalse(
              item[fieldName],
            );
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
    final String evaluated = _evaluateHtmlExpressions(
      fragmentHtml,
      state,
      scope,
    );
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
}
