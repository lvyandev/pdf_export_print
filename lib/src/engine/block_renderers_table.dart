part of 'block_renderers.dart';

/// 子表与定点合计渲染助手（从 `block_renderers.dart` 拆分以保持单文件简洁）。
class _TableBlockRenderer {
  const _TableBlockRenderer._();

  static List<pw.Widget> _renderTable(
    PrintTableBlock block,
    PrintRenderContext ctx, {
    required bool allowPageSplit,
    int depth = 0,
    pw.Context? measureContext,
  }) {
    final List<PrintTableColumn> visibleCols =
        block.columns.where((PrintTableColumn c) => c.effectiveVisible).toList();
    if (visibleCols.isEmpty) return const <pw.Widget>[];

    final bool hasEffectiveGroups = block.headerGroups.any(
      (PrintTableHeaderGroup g) => g.columnKeys.any(
        (String k) => visibleCols.any((PrintTableColumn c) => c.key == k),
      ),
    );

    final double contentWidth = ctx.pageSetup.toPdfPageFormat().availableWidth;
    final double indexReserve = block.showIndexColumn ? 30.0 : 0.0;
    final int maxDataCols = math.max(
      5,
      ((contentWidth - indexReserve) / 50.0).floor(),
    );

    // 默认 `PrintTableOverflowMode.autoFit` 始终输出单张完整子表与唯一表头（绝不拆出多个堆叠表头）；
    // 仅当显式选择 `splitBands` 且列数超纸宽时才按列水平分带。
    final List<List<PrintTableColumn>> colBands = <List<PrintTableColumn>>[];
    final bool shouldSplitBands =
        block.overflowMode == PrintTableOverflowMode.splitBands &&
        visibleCols.length > maxDataCols &&
        !hasEffectiveGroups;
    if (!shouldSplitBands) {
      colBands.add(visibleCols);
    } else {
      final PrintTableColumn anchorCol = visibleCols.first;
      colBands.add(visibleCols.sublist(0, maxDataCols));
      int cursor = maxDataCols;
      final int restPerBand = math.max(1, maxDataCols - 1);
      while (cursor < visibleCols.length) {
        final int end = math.min(cursor + restPerBand, visibleCols.length);
        colBands.add(<PrintTableColumn>[
          anchorCol,
          ...visibleCols.sublist(cursor, end),
        ]);
        cursor = end;
      }
    }

    final List<pw.Widget> allOut = <pw.Widget>[];
    for (int bandIndex = 0; bandIndex < colBands.length; bandIndex++) {
      if (bandIndex > 0) {
        allOut.add(pw.SizedBox(height: ctx.theme.blockSpacing * 0.75));
      }
      final String? bandTitle =
          (block.showTitle &&
                  block.title != null &&
                  block.title!.trim().isNotEmpty)
              ? (colBands.length > 1
                  ? '${block.title!}（${bandIndex + 1}/${colBands.length}）'
                  : block.title!)
              : null;
      allOut.addAll(
        _renderTableBand(
          block: block,
          visibleCols: colBands[bandIndex],
          bandTitle: bandTitle,
          bandIdSuffix: colBands.length > 1 ? '_b$bandIndex' : '',
          hasEffectiveGroups: hasEffectiveGroups && colBands.length == 1,
          contentWidth: contentWidth,
          ctx: ctx,
          allowPageSplit: allowPageSplit,
          depth: depth,
          measureContext: measureContext,
        ),
      );
    }
    return allOut;
  }

  static List<double> _resolveSmartColumnWeights(
    List<PrintTableColumn> visibleCols,
    List<PrintTableRow> rows,
  ) {
    final bool hasCustomFlex = visibleCols.any(
      (PrintTableColumn c) => c.widthFlex > 0 && (c.widthFlex - 1.0).abs() > 0.01,
    );
    if (hasCustomFlex) {
      return visibleCols
          .map((PrintTableColumn c) => c.widthFlex > 0 ? c.widthFlex : 1.0)
          .toList();
    }

    double visualLen(String text) {
      double len = 0;
      for (final int rune in text.runes) {
        len += rune > 0x7F ? 1.55 : 0.85;
      }
      return len;
    }

    final int sampleCount = math.min(rows.length, 30);
    return visibleCols.map((PrintTableColumn col) {
      final double titleW = visualLen(col.title.trim());
      double maxCellW = 0;
      for (int i = 0; i < sampleCount; i++) {
        final String txt = rows[i].cells[col.key]?.plainText.trim() ?? '';
        if (txt.isEmpty) continue;
        final double w = visualLen(txt.length > 24 ? txt.substring(0, 24) : txt);
        if (w > maxCellW) maxCellW = w;
      }
      final double effective = math.max(titleW * 0.65, maxCellW);
      return (0.65 + (effective / 10.0)).clamp(0.7, 2.3);
    }).toList();
  }

  static List<pw.Widget> _renderTableBand({
    required PrintTableBlock block,
    required List<PrintTableColumn> visibleCols,
    required String? bandTitle,
    required String bandIdSuffix,
    required bool hasEffectiveGroups,
    required double contentWidth,
    required PrintRenderContext ctx,
    required bool allowPageSplit,
    int depth = 0,
    pw.Context? measureContext,
  }) {
    final int totalColCount = visibleCols.length + (block.showIndexColumn ? 1 : 0);
    final double avgColPt = contentWidth / math.max(1, totalColCount);

    // 超宽单表自动紧凑字号与内边距，避免文字挤出边框
    final double effectiveTableFont;
    final double? compactPadH;
    if (avgColPt >= 44.0) {
      effectiveTableFont = ctx.theme.tableFontSize;
      compactPadH = null;
    } else if (avgColPt >= 32.0) {
      effectiveTableFont = math.min(ctx.theme.tableFontSize, 7.2);
      compactPadH = 2.4;
    } else if (avgColPt >= 23.0) {
      effectiveTableFont = math.min(ctx.theme.tableFontSize, 6.2);
      compactPadH = 1.6;
    } else {
      effectiveTableFont = math.min(ctx.theme.tableFontSize, 5.4);
      compactPadH = 1.0;
    }

    final List<double> smartDataWeights = _resolveSmartColumnWeights(
      visibleCols,
      block.rows,
    );
    final double dataFlexSum = smartDataWeights.fold<double>(
      0.0,
      (double acc, double w) => acc + w,
    );
    final double effectivePadH = compactPadH ?? ctx.theme.cellPaddingHorizontal;
    final double indexPadH = math.min(effectivePadH, 2.5);
    final double scaledHeaderFont = ctx.scaledFont(effectiveTableFont);
    // 确保「序号」表头与 3 位序号在纵向/横向宽表中始终单行不竖折
    final double minIndexPt = math.max(
      26.0,
      scaledHeaderFont * 2.5 + indexPadH * 2 + 6.0,
    );
    final double minIndexRatio =
        (minIndexPt / math.max(120.0, contentWidth)).clamp(0.038, 0.16);
    final double safeIndexFlex = math.max(
      block.indexColumnWidthFlex,
      (dataFlexSum * minIndexRatio) / (1.0 - minIndexRatio),
    );

    final List<double> weights = <double>[
      if (block.showIndexColumn) safeIndexFlex,
      ...smartDataWeights,
    ];
    final double totalWeight = weights.fold<double>(
      0.0,
      (double acc, double w) => acc + w,
    );

    // 推导每列的实际对齐方式（纯数值/金额/百分比列自动右对齐，纯日期列自动居中）
    final List<PrintTextAlignment> effectiveAlignments = visibleCols
        .map((PrintTableColumn col) => _inferTableColumnAlignment(col, block.rows))
        .toList();

    String formatHeaderForCol(PrintTableColumn col, int visibleColIndex) {
      final int weightIdx = visibleColIndex + (block.showIndexColumn ? 1 : 0);
      final double colTotalPt =
          contentWidth * (weights[weightIdx] / (totalWeight > 0 ? totalWeight : 1.0));
      final double innerPt = math.max(14.0, colTotalPt - effectivePadH * 2);
      return PrintFormatters.smartWrapHeader(
        col.title,
        availablePt: innerPt,
        fontSize: scaledHeaderFont,
      );
    }

    final double availH = ctx.pageSetup.toPdfPageFormat().availableHeight;
    final double maxKeepBlockHeight = PrintBlockRenderers._resolveMaxKeepBlockHeight(ctx);
    final double maxSingleBandHeight = PrintBlockRenderers._resolveMaxSingleBandHeight(ctx);
    final int maxKeepTableRows = availH < 460 ? 3 : 5;
    bool keepBandTogether =
        !allowPageSplit || block.rows.length <= maxKeepTableRows;

    final String? headerBgHex = PrintBlockRenderers._pdfColorToHex(ctx.theme.tableHeaderBgColor);
    final String? stripeBgHex = PrintBlockRenderers._pdfColorToHex(ctx.theme.tableStripeColor);
    final String? summaryBgHex = PrintBlockRenderers._pdfColorToHex(ctx.theme.tableSummaryBgColor);

    List<PrintSpanGridRow> buildGridRows({required bool embedTitleInHeader}) {
      final List<PrintSpanGridRow> gridRows = <PrintSpanGridRow>[];

      // 跨页大表（或实测超高小表）将子表标题纳入 repeat 表头带首行，
      // 既杜绝页底孤立标题，又让后续每页清晰展示当前子表名与列头。
      if (embedTitleInHeader && bandTitle != null) {
        gridRows.add(
          PrintSpanGridRow(
            isHeader: true,
            cells: <PrintSpanGridCell>[
              PrintSpanGridCell(
                value: const PrintTextCell(''),
                colSpan: weights.length,
                isHeader: true,
                hasBorder: false,
                paddingHorizontal: 0,
                paddingVertical: 2,
                nestedBlocks: <PrintBlock>[
                  PrintSectionBlock(
                    id: '${block.id}${bandIdSuffix}_embedded_title',
                    title: bandTitle,
                  ),
                ],
              ),
            ],
          ),
        );
      }

      // 1. 构建单层或双层分组表头（支持 colspan / rowspan）
      if (hasEffectiveGroups) {
        final List<PrintSpanGridCell> topRowCells = <PrintSpanGridCell>[];
        final List<PrintSpanGridCell> subRowCells = <PrintSpanGridCell>[];

        if (block.showIndexColumn) {
          topRowCells.add(
            PrintSpanGridCell(
              value: PrintTextCell(
                block.indexColumnTitle,
                bold: true,
                alignment: PrintTextAlignment.center,
              ),
              rowSpan: 2,
              isHeader: true,
              backgroundColorHex: headerBgHex,
              alignment: PrintTextAlignment.center,
              hasBorder: block.showBorder,
            ),
          );
        }

        // 将列按连续所属分组归并
        int idx = 0;
        while (idx < visibleCols.length) {
          final PrintTableColumn col = visibleCols[idx];
          final PrintTableHeaderGroup? group = _findHeaderGroup(
            col.key,
            block.headerGroups,
          );
          if (group == null) {
            topRowCells.add(
              PrintSpanGridCell(
                value: PrintTextCell(
                  col.title,
                  bold: true,
                  alignment: PrintTextAlignment.center,
                ),
                rowSpan: 2,
                isHeader: true,
                backgroundColorHex: headerBgHex,
                alignment: PrintTextAlignment.center,
                hasBorder: block.showBorder,
              ),
            );
            idx++;
          } else {
            int spanCount = 0;
            while (idx + spanCount < visibleCols.length &&
                identical(
                  _findHeaderGroup(
                    visibleCols[idx + spanCount].key,
                    block.headerGroups,
                  ),
                  group,
                )) {
              final PrintTableColumn childCol = visibleCols[idx + spanCount];
              subRowCells.add(
                PrintSpanGridCell(
                  value: PrintTextCell(
                    childCol.title,
                    bold: true,
                    alignment: PrintTextAlignment.center,
                  ),
                  isHeader: true,
                  backgroundColorHex: headerBgHex,
                  alignment: PrintTextAlignment.center,
                  hasBorder: block.showBorder,
                ),
              );
              spanCount++;
            }
            topRowCells.add(
              PrintSpanGridCell(
                value: PrintTextCell(
                  group.title,
                  bold: true,
                  alignment: group.alignment,
                ),
                colSpan: spanCount,
                isHeader: true,
                backgroundColorHex: headerBgHex,
                alignment: group.alignment,
                hasBorder: block.showBorder,
              ),
            );
            idx += spanCount;
          }
        }

        gridRows.add(PrintSpanGridRow(cells: topRowCells, isHeader: true));
        gridRows.add(PrintSpanGridRow(cells: subRowCells, isHeader: true));
      } else {
        gridRows.add(
          PrintSpanGridRow(
            isHeader: true,
            cells: <PrintSpanGridCell>[
              if (block.showIndexColumn)
                PrintSpanGridCell(
                  value: PrintTextCell(
                    block.indexColumnTitle,
                    bold: true,
                    alignment: PrintTextAlignment.center,
                  ),
                  isHeader: true,
                  backgroundColorHex: headerBgHex,
                  alignment: PrintTextAlignment.center,
                  hasBorder: block.showBorder,
                  paddingHorizontal: indexPadH,
                ),
              for (int ci = 0; ci < visibleCols.length; ci++)
                PrintSpanGridCell(
                  value: PrintTextCell(
                    formatHeaderForCol(visibleCols[ci], ci),
                    bold: true,
                    alignment: PrintTextAlignment.center,
                  ),
                  isHeader: true,
                  backgroundColorHex: headerBgHex,
                  alignment: PrintTextAlignment.center,
                  hasBorder: block.showBorder,
                  paddingHorizontal: compactPadH,
                ),
            ],
          ),
        );
      }

      // 2. 数据行或空态行
      if (block.rows.isEmpty) {
        gridRows.add(
          PrintSpanGridRow(
            cells: <PrintSpanGridCell>[
              PrintSpanGridCell(
                value: PrintTextCell(
                  block.emptyText,
                  alignment: PrintTextAlignment.center,
                  colorHex: PrintBlockRenderers._pdfColorToHex(ctx.theme.mutedTextColor),
                ),
                colSpan: weights.length,
                alignment: PrintTextAlignment.center,
                hasBorder: block.showBorder,
              ),
            ],
          ),
        );
      } else {
        for (int r = 0; r < block.rows.length; r++) {
          final PrintTableRow row = block.rows[r];
          final String? rowBg =
              (block.striped && r.isOdd) ? stripeBgHex : null;
          gridRows.add(
            PrintSpanGridRow(
              cells: <PrintSpanGridCell>[
                if (block.showIndexColumn)
                  PrintSpanGridCell(
                    value: PrintTextCell(
                      '${r + 1}',
                      alignment: PrintTextAlignment.center,
                    ),
                    backgroundColorHex: rowBg,
                    alignment: PrintTextAlignment.center,
                    hasBorder: block.showBorder,
                    paddingHorizontal: indexPadH,
                  ),
                for (int ci = 0; ci < visibleCols.length; ci++)
                  (() {
                    final PrintTableColumn col = visibleCols[ci];
                    final PrintTextAlignment colAlign = effectiveAlignments[ci];
                    final PrintCellValue rawCell =
                        row.cells[col.key] ?? const PrintTextCell('');
                    final PrintCellValue displayCell = _normalizeTableCell(
                      rawCell,
                      colAlign,
                    );
                    return PrintSpanGridCell(
                      value: displayCell,
                      backgroundColorHex: rowBg,
                      alignment: colAlign,
                      hasBorder: block.showBorder,
                      paddingHorizontal: compactPadH,
                    );
                  })(),
              ],
            ),
          );
        }
      }

      // 3. 合计行（使用定点 BigInt 缩放算术彻底杜绝浮点误差；抽样预览时仍按全量行统计）
      final List<PrintTableRow> summaryRows =
          block.summarySourceRows ?? block.rows;
      final bool hasPrecomputedSummary = visibleCols.any(
        (PrintTableColumn c) =>
            c.enableSummary &&
            c.summaryMode == PrintSummaryMode.custom &&
            c.customSummaryText != null &&
            c.customSummaryText!.trim().isNotEmpty,
      );
      if (block.showSummaryRow &&
          (summaryRows.isNotEmpty || hasPrecomputedSummary)) {
        final List<PrintSpanGridCell> summaryCells = <PrintSpanGridCell>[];
        if (block.showIndexColumn) {
          summaryCells.add(
            PrintSpanGridCell(
              value: PrintTextCell(
                block.summaryRowTitle,
                bold: true,
                alignment: PrintTextAlignment.center,
              ),
              backgroundColorHex: summaryBgHex,
              alignment: PrintTextAlignment.center,
              hasBorder: block.showBorder,
              paddingHorizontal: indexPadH,
            ),
          );
        }
        for (int c = 0; c < visibleCols.length; c++) {
          final PrintTableColumn col = visibleCols[c];
          final PrintTextAlignment colAlign = effectiveAlignments[c];
          String text = '';
          if (!block.showIndexColumn && c == 0 && !col.enableSummary) {
            text = block.summaryRowTitle;
          } else if (col.enableSummary) {
            text = computeFixedPointSummary(col, summaryRows);
          }
          summaryCells.add(
            PrintSpanGridCell(
              value: PrintTextCell(text, bold: true, alignment: colAlign),
              backgroundColorHex: summaryBgHex,
              alignment: colAlign,
              hasBorder: block.showBorder,
              paddingHorizontal: compactPadH,
            ),
          );
        }
        gridRows.add(PrintSpanGridRow(cells: summaryCells));
      }

      return gridRows;
    }

    pw.Widget buildTableWidget({
      required bool embedTitleInHeader,
      required bool split,
    }) {
      final PrintSpanGridBlock spanBlock = PrintSpanGridBlock(
        id: '${block.id}${bandIdSuffix}_span',
        columnWeights: weights,
        rows: buildGridRows(embedTitleInHeader: embedTitleInHeader),
        showBorder: block.showBorder,
        repeatHeader: block.repeatHeader,
        roundedOuterBorder:
            ctx.theme.tableRoundedOuterBorder && !embedTitleInHeader,
      );
      return SpanGridRenderer.render(
        block: spanBlock,
        renderContext: ctx,
        nestedBlocksBuilder: (List<PrintBlock> nested, bool nestedSplit) =>
            PrintBlockRenderers.renderBlocks(
              nested,
              ctx,
              allowPageSplit: nestedSplit,
              depth: depth + 1,
            ),
        allowPageSplit: split,
        defaultFontSize: effectiveTableFont,
        depth: depth,
        measureContext: split ? measureContext : null,
        maxBandHeight: split && measureContext != null
            ? maxSingleBandHeight
            : null,
      );
    }

    pw.Widget? measuredKeepContent;
    if (allowPageSplit && keepBandTogether && measureContext != null) {
      final pw.Widget unsplitTable = buildTableWidget(
        embedTitleInHeader: false,
        split: false,
      );
      final pw.Widget candidate = pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        mainAxisSize: pw.MainAxisSize.min,
        children: <pw.Widget>[
          if (bandTitle != null) ...<pw.Widget>[
            PrintBlockRenderers._renderSection(
              PrintSectionBlock(
                id: '${block.id}${bandIdSuffix}_title',
                title: bandTitle,
              ),
              ctx,
            ),
            pw.SizedBox(height: 4),
          ],
          unsplitTable,
        ],
      );
      final double measuredH = SpanGridRenderer.measureWidgetHeight(
        candidate,
        measureContext,
        contentWidth,
      );
      if (measuredH > maxKeepBlockHeight) {
        keepBandTogether = false;
      } else {
        measuredKeepContent = candidate;
      }
    }

    if (keepBandTogether) {
      return <pw.Widget>[
        _KeepTogether(
          child:
              measuredKeepContent ??
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                mainAxisSize: pw.MainAxisSize.min,
                children: <pw.Widget>[
                  if (bandTitle != null) ...<pw.Widget>[
                    PrintBlockRenderers._renderSection(
                      PrintSectionBlock(
                        id: '${block.id}${bandIdSuffix}_title',
                        title: bandTitle,
                      ),
                      ctx,
                    ),
                    pw.SizedBox(height: 4),
                  ],
                  buildTableWidget(embedTitleInHeader: false, split: false),
                ],
              ),
        ),
      ];
    }

    final bool embedTitleInHeader = bandTitle != null;
    final pw.Widget tableWidget = buildTableWidget(
      embedTitleInHeader: embedTitleInHeader,
      split: true,
    );
    final List<pw.Widget> out = <pw.Widget>[];
    if (bandTitle != null && !embedTitleInHeader) {
      out.add(
        PrintBlockRenderers._renderSection(
          PrintSectionBlock(
            id: '${block.id}${bandIdSuffix}_title',
            title: bandTitle,
          ),
          ctx,
        ),
      );
      out.add(pw.SizedBox(height: 4));
    }
    out.add(tableWidget);
    return out;
  }

  static PrintTextAlignment _inferTableColumnAlignment(
    PrintTableColumn col,
    List<PrintTableRow> rows,
  ) {
    if (col.alignment != PrintTextAlignment.left) {
      return col.alignment;
    }
    if (rows.isEmpty) {
      return col.alignment;
    }
    final int sampleCount = math.min(rows.length, 30);
    int nonEmpty = 0;
    bool allNumeric = true;
    bool allDate = true;
    for (int i = 0; i < sampleCount; i++) {
      final String txt = rows[i].cells[col.key]?.plainText.trim() ?? '';
      if (txt.isEmpty) continue;
      nonEmpty++;
      if (!PrintFormatters.isNumericDisplayText(txt)) {
        allNumeric = false;
      }
      if (!PrintFormatters.isDateDisplayText(txt)) {
        allDate = false;
      }
    }
    if (nonEmpty == 0) return col.alignment;
    if (allDate) return PrintTextAlignment.center;
    if (allNumeric &&
        !PrintFormatters.isIdentifierColumnTitle(col.title) &&
        !PrintFormatters.isTextualColumnTitle(col.title)) {
      return PrintTextAlignment.right;
    }
    return col.alignment;
  }

  static PrintCellValue _normalizeTableCell(
    PrintCellValue cell,
    PrintTextAlignment effectiveAlign,
  ) {
    if (cell is PrintTextCell) {
      final String cleaned = PrintFormatters.cleanDateDisplay(cell.text);
      if (cleaned != cell.text || cell.alignment == null) {
        return PrintTextCell(
          cleaned,
          alignment: cell.alignment ?? effectiveAlign,
          bold: cell.bold,
          colorHex: cell.colorHex,
        );
      }
    }
    return cell;
  }

  static PrintTableHeaderGroup? _findHeaderGroup(
    String colKey,
    List<PrintTableHeaderGroup> groups,
  ) {
    for (final PrintTableHeaderGroup g in groups) {
      if (g.columnKeys.contains(colKey)) return g;
    }
    return null;
  }

  /// 使用定点 `BigInt`（精度 `10^6`）计算子表合计，彻底消除 IEEE-754 浮点舍入误差（如 `0.1 + 0.2 == 0.30`）。
  static String computeFixedPointSummary(
    PrintTableColumn col,
    List<PrintTableRow> rows,
  ) {
    if (col.summaryMode == PrintSummaryMode.custom) {
      return col.customSummaryText ?? '';
    }
    if (col.summaryMode == PrintSummaryMode.count) {
      return '${col.summaryPrefix ?? ''}${rows.length}${col.summarySuffix ?? ''}';
    }

    const int internalScale = 6;
    final List<BigInt> scaledValues = <BigInt>[];
    for (final PrintTableRow row in rows) {
      Object? raw = row.rawValues[col.key];
      if (raw == null) {
        final PrintCellValue? cell = row.cells[col.key];
        if (cell is PrintNumberCell) {
          raw = cell.value ?? cell.plainText;
        } else if (cell != null) {
          raw = cell.plainText;
        }
      }
      final BigInt? scaled = _parseDecimalToScaledBigInt(raw, internalScale);
      if (scaled != null) {
        scaledValues.add(scaled);
      }
    }

    if (scaledValues.isEmpty) return '';

    BigInt resultScaled;
    switch (col.summaryMode) {
      case PrintSummaryMode.sum:
        resultScaled = scaledValues.fold<BigInt>(
          BigInt.zero,
          (BigInt a, BigInt b) => a + b,
        );
      case PrintSummaryMode.average:
        final BigInt sum = scaledValues.fold<BigInt>(
          BigInt.zero,
          (BigInt a, BigInt b) => a + b,
        );
        resultScaled = _divideRoundHalfUp(sum, BigInt.from(scaledValues.length));
      case PrintSummaryMode.min:
        resultScaled = scaledValues.reduce((BigInt a, BigInt b) => a < b ? a : b);
      case PrintSummaryMode.max:
        resultScaled = scaledValues.reduce((BigInt a, BigInt b) => a > b ? a : b);
      case PrintSummaryMode.count:
      case PrintSummaryMode.custom:
        resultScaled = BigInt.zero;
    }

    final BigInt unitFactor = _pow10(internalScale);
    final bool allWholeIntegers =
        scaledValues.every((BigInt v) => v % unitFactor == BigInt.zero);
    final int effectivePrecision =
        (col.summaryPrecision == 2 &&
                allWholeIntegers &&
                PrintFormatters.isQuantityColumnTitle(col.title))
            ? 0
            : col.summaryPrecision.clamp(0, 6);

    final String decimalStr = _formatScaledBigInt(
      resultScaled,
      internalScale: internalScale,
      precision: effectivePrecision,
      useThousands: col.useThousandsInSummary,
    );
    return '${col.summaryPrefix ?? ''}$decimalStr${col.summarySuffix ?? ''}';
  }

  static BigInt? _parseDecimalToScaledBigInt(Object? raw, int scale) {
    if (raw == null) return null;
    String s;
    if (raw is int) {
      return BigInt.from(raw) * _pow10(scale);
    } else if (raw is num) {
      if (!raw.isFinite) return null;
      s = raw.toString();
    } else {
      s = raw.toString().trim().replaceAll(',', '');
      // 去掉常见货币前缀符号
      s = s.replaceAll(RegExp(r'^[¥￥$€£]+'), '').trim();
    }
    if (s.isEmpty) return null;

    final RegExpMatch? m = RegExp(r'^([+-]?)(\d+)(?:\.(\d+))?$').firstMatch(s);
    if (m == null) {
      final num? parsed = num.tryParse(s);
      if (parsed == null || !parsed.isFinite) return null;
      return _parseDecimalToScaledBigInt(parsed.toStringAsFixed(scale), scale);
    }

    final bool neg = m.group(1) == '-';
    final BigInt intPart = BigInt.parse(m.group(2)!);
    final String fracRaw = m.group(3) ?? '';
    BigInt fracPart;
    BigInt carry = BigInt.zero;
    if (fracRaw.length <= scale) {
      fracPart = BigInt.parse(fracRaw.padRight(scale, '0'));
    } else {
      fracPart = BigInt.parse(fracRaw.substring(0, scale));
      final int nextDigit = int.parse(fracRaw.substring(scale, scale + 1));
      if (nextDigit >= 5) {
        fracPart += BigInt.one;
        final BigInt factor = _pow10(scale);
        if (fracPart >= factor) {
          fracPart -= factor;
          carry = BigInt.one;
        }
      }
    }

    final BigInt total = (intPart + carry) * _pow10(scale) + fracPart;
    return neg ? -total : total;
  }

  static BigInt _divideRoundHalfUp(BigInt numerator, BigInt divisor) {
    final bool negative = numerator.isNegative != divisor.isNegative;
    final BigInt a = numerator.abs();
    final BigInt b = divisor.abs();
    BigInt q = a ~/ b;
    final BigInt rem = a % b;
    if (rem * BigInt.two >= b) {
      q += BigInt.one;
    }
    return negative ? -q : q;
  }

  static String _formatScaledBigInt(
    BigInt value, {
    required int internalScale,
    required int precision,
    required bool useThousands,
  }) {
    final int shift = internalScale - precision;
    final BigInt rounded =
        shift > 0 ? _divideRoundHalfUp(value, _pow10(shift)) : value * _pow10(-shift);
    final bool negative = rounded.isNegative;
    final BigInt absVal = rounded.abs();
    final BigInt factor = _pow10(precision);
    final BigInt intPart = precision == 0 ? absVal : absVal ~/ factor;
    final BigInt fracPart = precision == 0 ? BigInt.zero : absVal % factor;

    String intStr = intPart.toString();
    if (useThousands) {
      intStr = intStr.replaceAllMapped(
        RegExp(r'\B(?=(\d{3})+(?!\d))'),
        (Match _) => ',',
      );
    }
    final String sign = (negative && absVal > BigInt.zero) ? '-' : '';
    if (precision == 0) {
      return '$sign$intStr';
    }
    final String fracStr = fracPart.toString().padLeft(precision, '0');
    return '$sign$intStr.$fracStr';
  }

  static BigInt _pow10(int exp) {
    BigInt result = BigInt.one;
    final BigInt ten = BigInt.from(10);
    for (int i = 0; i < exp; i++) {
      result *= ten;
    }
    return result;
  }

}
