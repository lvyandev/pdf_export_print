part of 'html_template_compiler.dart';

extension _HtmlTemplateCompilerBlocks on HtmlTemplateCompiler {
  List<PrintBlock> _compileNodes(
    List<dom.Node> nodes,
    _CompileState state, {
    required _RowScope? rowScope,
    required bool insideTableCell,
    int depth = 0,
  }) {
    if (depth >= HtmlTemplateCompiler.maxNestingDepth) {
      final String flattened = _evaluateRawText(
        _extractPlainTextIterative(nodes),
        state,
        rowScope,
      ).trim();
      if (flattened.isEmpty) {
        return const <PrintBlock>[];
      }
      return <PrintBlock>[
        PrintParagraphBlock(
          id: state.nextId('p_flat'),
          spans: <PrintRichSpan>[PrintRichSpan(text: flattened)],
        ),
      ];
    }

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
      if (HtmlTemplateCompiler._ignoredNonContentTags.contains(tag)) {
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
            depth: depth + 1,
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
            depth: depth + 1,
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
          depth: depth + 1,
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

      if (tag == 'p' ||
          tag == 'div' ||
          tag == 'section' ||
          tag == 'header' ||
          tag == 'footer') {
        flushLooseSpans();
        if (_hasBlockChildren(node)) {
          blocks.addAll(
            _compileNodes(
              node.nodes,
              state,
              rowScope: rowScope,
              insideTableCell: insideTableCell,
              depth: depth + 1,
            ),
          );
        } else {
          final PrintBlock? single = _compileLeafBlockElement(
            node,
            state,
            rowScope,
            style,
            depth: depth + 1,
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
            depth: depth + 1,
          ),
        );
        continue;
      }

      // 其余内联节点（span/strong/em/u/br 等）累积成段落
      final _InlineResult inline = _compileInlineContainer(
        node,
        state,
        rowScope,
        depth: depth + 1,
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
    Map<String, String> style, {
    int depth = 0,
  }) {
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
      depth: depth,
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
    int depth = 0,
  }) {
    if (depth >= HtmlTemplateCompiler.maxNestingDepth) {
      final String flattened = _evaluateRawText(
        _extractPlainTextIterative(tableElement.nodes),
        state,
        parentScope,
      ).trim();
      return PrintSpanGridBlock(
        id: state.nextId('table_flat'),
        columnWeights: const <double>[1.0],
        showBorder: false,
        rows: flattened.isEmpty
            ? const <PrintSpanGridRow>[]
            : <PrintSpanGridRow>[
                PrintSpanGridRow(
                  cells: <PrintSpanGridCell>[
                    PrintSpanGridCell(
                      value: PrintTextCell(flattened),
                      hasBorder: false,
                    ),
                  ],
                ),
              ],
      );
    }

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
        depth: depth,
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
        final bool isTemplateRow = _rowContainsTemplatePlaceholder(tr);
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
      (int i) => (i < colWeightHints.length &&
              colWeightHints[i] != null &&
              colWeightHints[i]! > 0)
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
    int depth = 0,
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

      final bool cellHasNestedTable = _containsElementTagIterative(
        cellEl,
        'table',
      );

      if (cellHasNestedTable) {
        if (depth + 1 >= HtmlTemplateCompiler.maxNestingDepth) {
          final String flatText = _evaluateRawText(
            _extractPlainTextIterative(cellEl.nodes),
            state,
            scope,
          ).trim();
          cells.add(
            PrintSpanGridCell(
              value: PrintTextCell(
                flatText,
                alignment: alignment,
                bold: isHeaderCell,
                colorHex: cellStyle['color'],
              ),
              colSpan: colSpan,
              rowSpan: rowSpan,
              backgroundColorHex:
                  cellStyle['background-color'] ?? trStyle['background-color'],
              textColorHex: cellStyle['color'],
              hasBorder: tableShowBorder,
              alignment: alignment,
              verticalAlignment: vAlign,
              isHeader: isHeaderCell,
            ),
          );
          continue;
        }

        final List<PrintBlock> nested = _compileNodes(
          cellEl.nodes,
          state,
          rowScope: scope,
          insideTableCell: true,
          depth: depth + 1,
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
        depth: depth + 1,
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
    int depth = 0,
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
      depth: depth,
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

  String? _detectTableKey(dom.Element tableElement) {
    // 使用显式迭代栈检测当前 table 下的 span[data-tag]，免疫超深嵌套栈溢出
    final List<dom.Element> stack = <dom.Element>[];
    for (int i = tableElement.children.length - 1; i >= 0; i--) {
      stack.add(tableElement.children[i]);
    }
    while (stack.isNotEmpty) {
      final dom.Element el = stack.removeLast();
      final String tag = (el.localName ?? '').toLowerCase();
      if (HtmlTemplateCompiler._ignoredNonContentTags.contains(tag)) {
        continue;
      }
      if (tag == 'span') {
        final String? dataTag = el.attributes['data-tag'];
        if (dataTag != null && dataTag.isNotEmpty) {
          if (!HtmlTemplateCompiler._wrapperFunctionTags.contains(dataTag)) {
            final String prefix = dataTag.split('.').first.trim();
            if (prefix.isNotEmpty &&
                prefix != 'headTable' &&
                !HtmlTemplateCompiler._wrapperFunctionTags.contains(prefix)) {
              return prefix;
            }
          }
        }
      }
      for (int i = el.children.length - 1; i >= 0; i--) {
        stack.add(el.children[i]);
      }
    }
    return null;
  }

  bool _rowContainsTemplatePlaceholder(dom.Element tr) {
    final List<dom.Node> stack = <dom.Node>[];
    for (int i = tr.nodes.length - 1; i >= 0; i--) {
      stack.add(tr.nodes[i]);
    }
    while (stack.isNotEmpty) {
      final dom.Node node = stack.removeLast();
      if (node is dom.Text) {
        if (node.text.contains('{')) return true;
      } else if (node is dom.Element) {
        if (node.attributes.containsKey('data-tag')) return true;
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

  bool _containsElementTagIterative(dom.Element root, String targetTagLower) {
    final List<dom.Element> stack = <dom.Element>[];
    for (int i = root.children.length - 1; i >= 0; i--) {
      stack.add(root.children[i]);
    }
    while (stack.isNotEmpty) {
      final dom.Element el = stack.removeLast();
      final String tag = (el.localName ?? '').toLowerCase();
      if (HtmlTemplateCompiler._ignoredNonContentTags.contains(tag)) {
        continue;
      }
      if (tag == targetTagLower) return true;
      for (int i = el.children.length - 1; i >= 0; i--) {
        stack.add(el.children[i]);
      }
    }
    return false;
  }

  List<dom.Element> _collectElementsByTagIterative(
    dom.Element root,
    String targetTagLower,
  ) {
    final List<dom.Element> found = <dom.Element>[];
    final List<dom.Element> stack = <dom.Element>[];
    for (int i = root.children.length - 1; i >= 0; i--) {
      stack.add(root.children[i]);
    }
    while (stack.isNotEmpty) {
      final dom.Element el = stack.removeLast();
      final String tag = (el.localName ?? '').toLowerCase();
      if (HtmlTemplateCompiler._ignoredNonContentTags.contains(tag)) {
        continue;
      }
      if (tag == targetTagLower) {
        found.add(el);
      }
      for (int i = el.children.length - 1; i >= 0; i--) {
        stack.add(el.children[i]);
      }
    }
    return found;
  }

  /// 显式迭代栈提取纯文本（跳过非内容标签），杜绝超深 DOM 节点树触发 `StackOverflowError`。
  String _extractPlainTextIterative(List<dom.Node> roots) {
    final StringBuffer sb = StringBuffer();
    final List<dom.Node> stack = <dom.Node>[];
    for (int i = roots.length - 1; i >= 0; i--) {
      stack.add(roots[i]);
    }
    while (stack.isNotEmpty) {
      final dom.Node node = stack.removeLast();
      if (node is dom.Text) {
        sb.write(node.text.replaceAll('\u00A0', ' '));
      } else if (node is dom.Element) {
        final String tag = (node.localName ?? '').toLowerCase();
        if (HtmlTemplateCompiler._ignoredNonContentTags.contains(tag)) {
          continue;
        }
        if (tag == 'br') {
          sb.write('\n');
          continue;
        }
        for (int i = node.nodes.length - 1; i >= 0; i--) {
          stack.add(node.nodes[i]);
        }
      }
    }
    return sb.toString();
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
}
