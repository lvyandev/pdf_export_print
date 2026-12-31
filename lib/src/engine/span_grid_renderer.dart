import 'dart:math' as math;

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../ir/print_block.dart';
import '../ir/print_cell.dart';
import '../ir/print_page_chrome.dart';
import '../ir/print_page_setup.dart';
import '../theme/print_theme.dart';
import 'render_context.dart';

/// 合并单元格网格内部解析出的已定位格子。
class SpanGridPlacedCell {
  const SpanGridPlacedCell({
    required this.row,
    required this.col,
    required this.colSpan,
    required this.rowSpan,
    required this.cell,
  });

  final int row;
  final int col;
  final int colSpan;
  final int rowSpan;
  final PrintSpanGridCell cell;

  int get endRow => row + rowSpan - 1;
  int get endCol => col + colSpan - 1;
}

/// 原子化垂直分组带（同一带内不存在跨带 `rowSpan`，从而保证可安全在带间自动分页）。
class SpanGridBand {
  const SpanGridBand({
    required this.startRow,
    required this.endRow,
    required this.isHeader,
    required this.minRowHeights,
    required this.placedCells,
  });

  final int startRow;
  final int endRow;
  final bool isHeader;
  final List<double> minRowHeights;
  final List<SpanGridPlacedCell> placedCells;

  int get rowCount => endRow - startRow + 1;
}

/// 支持任意 `colspan` / `rowspan` / 嵌套表边框合并 / 跨页重复表头的核心矢量网格渲染器。
///
/// 由 [PrintGridBlock]、[PrintTableBlock]（含双层表头）、[PrintApprovalBlock] 以及
/// [HtmlTemplateCompiler] 编译产出的 [PrintSpanGridBlock] 共用。
class SpanGridRenderer {
  const SpanGridRenderer._();

  /// 嵌套网格最大安全递归深度（防 StackOverflowError DoS）。
  static const int maxNestingDepth = 32;

  /// 将行列表解析为精确二维坐标并切分为可跨页的原子垂直带 [SpanGridBand]。
  static ({int columnCount, List<SpanGridBand> bands}) layoutBands(
    List<PrintSpanGridRow> rows, {
    int? declaredColumns,
  }) {
    if (rows.isEmpty) {
      return (columnCount: declaredColumns ?? 1, bands: const <SpanGridBand>[]);
    }

    final int rowCount = rows.length;
    final List<List<bool>> occupied = List<List<bool>>.generate(
      rowCount,
      (_) => <bool>[],
    );
    // 按起始行分桶存储，确保后续切带为 O(N) 线性复杂度（杜绝 500+ 行 O(N^2) 退化）
    final List<List<SpanGridPlacedCell>> placedByRow =
        List<List<SpanGridPlacedCell>>.generate(
      rowCount,
      (_) => <SpanGridPlacedCell>[],
    );
    final List<int> rowReach = List<int>.generate(rowCount, (int i) => i);
    int maxCol = declaredColumns ?? 0;

    void ensureCols(int r, int needed) {
      final List<bool> rowOcc = occupied[r];
      while (rowOcc.length < needed) {
        rowOcc.add(false);
      }
    }

    for (int r = 0; r < rowCount; r++) {
      int c = 0;
      for (final PrintSpanGridCell cell in rows[r].cells) {
        ensureCols(r, c + 1);
        while (c < occupied[r].length && occupied[r][c]) {
          c++;
          ensureCols(r, c + 1);
        }
        final int colSpan = cell.colSpan.clamp(1, 64);
        final int rowSpan = math.min(cell.rowSpan.clamp(1, 64), rowCount - r);
        final int endCol = c + colSpan;
        if (endCol > maxCol) maxCol = endCol;

        for (int rr = r; rr < r + rowSpan; rr++) {
          ensureCols(rr, endCol);
          for (int cc = c; cc < endCol; cc++) {
            occupied[rr][cc] = true;
          }
        }

        final SpanGridPlacedCell placedCell = SpanGridPlacedCell(
          row: r,
          col: c,
          colSpan: colSpan,
          rowSpan: rowSpan,
          cell: cell,
        );
        placedByRow[r].add(placedCell);
        if (placedCell.endRow > rowReach[r]) {
          rowReach[r] = placedCell.endRow;
        }
        c = endCol;
      }
    }

    final int totalCols = maxCol > 0 ? maxCol : 1;

    final List<SpanGridBand> bands = <SpanGridBand>[];
    int cursor = 0;
    while (cursor < rowCount) {
      int bandEnd = rowReach[cursor];
      int probe = cursor;
      while (probe <= bandEnd) {
        if (rowReach[probe] > bandEnd) {
          bandEnd = rowReach[probe];
        }
        probe++;
      }

      // 合并连续的 header 行（即使内部无 rowSpan 也合成统一 header 带以便跨页重复）
      if (rows[cursor].isHeader) {
        while (bandEnd + 1 < rowCount && rows[bandEnd + 1].isHeader) {
          bandEnd++;
          while (probe <= bandEnd) {
            if (rowReach[probe] > bandEnd) {
              bandEnd = rowReach[probe];
            }
            probe++;
          }
        }
      }

      final bool isHeaderBand = rows[cursor].isHeader;
      final List<double> minHeights = <double>[
        for (int r = cursor; r <= bandEnd; r++) rows[r].minHeight ?? 0.0,
      ];
      final List<SpanGridPlacedCell> bandCells = <SpanGridPlacedCell>[];
      for (int r = cursor; r <= bandEnd; r++) {
        for (final SpanGridPlacedCell p in placedByRow[r]) {
          bandCells.add(
            SpanGridPlacedCell(
              row: p.row - cursor,
              col: p.col,
              colSpan: p.colSpan,
              rowSpan: p.rowSpan,
              cell: p.cell,
            ),
          );
        }
      }

      bands.add(
        SpanGridBand(
          startRow: cursor,
          endRow: bandEnd,
          isHeader: isHeaderBand,
          minRowHeights: minHeights,
          placedCells: bandCells,
        ),
      );
      cursor = bandEnd + 1;
    }

    return (columnCount: totalCols, bands: bands);
  }

  /// 在给定 [context] 与确定宽度 [maxWidth] 下测量组件自然高度（仅用于排版决策，不绘制）。
  static double measureWidgetHeight(
    pw.Widget widget,
    pw.Context context,
    double maxWidth,
  ) {
    final double safeWidth = maxWidth.isFinite && maxWidth > 0 ? maxWidth : 500.0;
    widget.layout(
      context,
      pw.BoxConstraints(minWidth: safeWidth, maxWidth: safeWidth),
      parentUsesSize: true,
    );
    return widget.box?.height ?? 0.0;
  }

  /// 渲染 [PrintSpanGridBlock] 为可跨页（或嵌套内联）的 `package:pdf` 组件。
  static pw.Widget render({
    required PrintSpanGridBlock block,
    required PrintRenderContext renderContext,
    required List<pw.Widget> Function(
      List<PrintBlock> nestedBlocks,
      bool allowPageSplit,
    )
    nestedBlocksBuilder,
    bool allowPageSplit = true,
    double? defaultFontSize,
    bool drawVerticalLines = true,
    bool drawHorizontalLines = true,
    bool drawOuterBorder = true,
    int depth = 0,
    pw.Context? measureContext,
    double? maxBandHeight,
  }) {
    if (depth >= maxNestingDepth) {
      return pw.SizedBox();
    }
    final ({int columnCount, List<SpanGridBand> bands}) plan = layoutBands(
      block.rows,
      declaredColumns:
          block.columnWeights.isEmpty ? null : block.columnWeights.length,
    );
    if (plan.bands.isEmpty) {
      return pw.SizedBox();
    }

    final List<double> weights = List<double>.generate(
      plan.columnCount,
      (int i) =>
          (i < block.columnWeights.length && block.columnWeights[i] > 0)
              ? block.columnWeights[i]
              : 1.0,
    );

    final PdfColor borderColor =
        PrintThemeData.parseCssColor(block.borderColorHex) ??
        renderContext.theme.borderColor;
    final double borderWidth = renderContext.theme.borderWidth;
    final bool wrapRoundedFrame =
        block.roundedOuterBorder &&
        block.showBorder &&
        !block.collapseOuterBorder;
    final double effectiveFontSize =
        defaultFontSize ?? renderContext.theme.tableFontSize;

    // 当开启跨页且具备测高上下文时，自动将单行超高（如数千字备注/审批意见）的纯文本带拆分为多段续行，
    // 防止 pw.Table 单行超出页高引发 PdfTooBigPageException 或死循环。
    final List<SpanGridBand> effectiveBands =
        (allowPageSplit &&
                measureContext != null &&
                maxBandHeight != null &&
                maxBandHeight > 0)
            ? _splitOversizedRowBands(
                bands: plan.bands,
                columnWeights: weights,
                block: block,
                renderContext: renderContext,
                nestedBlocksBuilder: nestedBlocksBuilder,
                defaultFontSize: effectiveFontSize,
                borderColor: borderColor,
                borderWidth: borderWidth,
                collapseOuterBorder:
                    block.collapseOuterBorder || wrapRoundedFrame,
                drawVerticalLines: drawVerticalLines,
                drawHorizontalLines: drawHorizontalLines,
                drawOuterBorder: drawOuterBorder,
                depth: depth,
                measureContext: measureContext,
                maxBandHeight: maxBandHeight,
              )
            : plan.bands;

    final List<({SpanGridBand band, pw.Widget widget})> bandWidgets =
        <({SpanGridBand band, pw.Widget widget})>[];

    for (int i = 0; i < effectiveBands.length; i++) {
      final SpanGridBand band = effectiveBands[i];
      final bool isFirstBand = i == 0;
      final bool isLastBand = i == effectiveBands.length - 1;
      final pw.Widget bandWidget = _buildBandWidget(
        band: band,
        columnWeights: weights,
        block: block,
        renderContext: renderContext,
        nestedBlocksBuilder: nestedBlocksBuilder,
        defaultFontSize: effectiveFontSize,
        borderColor: borderColor,
        borderWidth: borderWidth,
        collapseOuterBorder: block.collapseOuterBorder || wrapRoundedFrame,
        isFirstBand: isFirstBand,
        isLastBand: isLastBand,
        drawVerticalLines: drawVerticalLines,
        drawHorizontalLines: drawHorizontalLines,
        drawOuterBorder: drawOuterBorder,
        depth: depth,
      );
      bandWidgets.add((band: band, widget: bandWidget));
    }

    if (!allowPageSplit) {
      final pw.Widget col = pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        mainAxisSize: pw.MainAxisSize.min,
        children: bandWidgets.map((e) => e.widget).toList(),
      );
      if (wrapRoundedFrame) {
        return pw.Container(
          decoration: pw.BoxDecoration(
            border: pw.Border.all(color: borderColor, width: borderWidth),
            borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
          ),
          child: col,
        );
      }
      return col;
    }

    // 使用单列 pw.Table 承载各原子带：天然支持 MultiPage 自动分页与跨页重复表头（repeat: true）！
    final pw.Table table = pw.Table(
      columnWidths: const <int, pw.TableColumnWidth>{
        0: pw.FlexColumnWidth(1),
      },
      children: bandWidgets.map((entry) {
        return pw.TableRow(
          repeat: block.repeatHeader && entry.band.isHeader,
          children: <pw.Widget>[entry.widget],
        );
      }).toList(),
    );

    if (wrapRoundedFrame) {
      return pw.Container(
        decoration: pw.BoxDecoration(
          border: pw.Border.all(color: borderColor, width: borderWidth),
          borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
        ),
        child: table,
      );
    }

    return table;
  }

  static _SpanGridBandWidget _buildBandWidget({
    required SpanGridBand band,
    required List<double> columnWeights,
    required PrintSpanGridBlock block,
    required PrintRenderContext renderContext,
    required List<pw.Widget> Function(
      List<PrintBlock> nestedBlocks,
      bool allowPageSplit,
    )
    nestedBlocksBuilder,
    required double defaultFontSize,
    required PdfColor borderColor,
    required double borderWidth,
    required bool collapseOuterBorder,
    required bool isFirstBand,
    required bool isLastBand,
    required bool drawVerticalLines,
    required bool drawHorizontalLines,
    required bool drawOuterBorder,
    required int depth,
  }) {
    final List<_BandCellItem> items = <_BandCellItem>[];
    for (final SpanGridPlacedCell p in band.placedCells) {
      final PrintSpanGridCell cell = p.cell;
      final double padH =
          cell.paddingHorizontal ?? renderContext.theme.cellPaddingHorizontal;
      final double padL = cell.paddingLeft ?? padH;
      final double padR = cell.paddingRight ?? padH;
      final double padV =
          cell.paddingVertical ??
          (renderContext.pageSetup.fontScale == PrintFontScale.compact
              ? renderContext.theme.cellPaddingVertical * 0.85
              : renderContext.theme.cellPaddingVertical);

      pw.Widget content;
      if (cell.nestedBlocks != null &&
          cell.nestedBlocks!.isNotEmpty &&
          depth + 1 < maxNestingDepth) {
        final List<pw.Widget> nestedWidgets = nestedBlocksBuilder(
          cell.nestedBlocks!,
          false,
        );
        content = pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          mainAxisSize: pw.MainAxisSize.min,
          children: nestedWidgets,
        );
      } else {
        content = renderContext.buildCellWidget(
          cell.value,
          fontSize: defaultFontSize,
          defaultAlignment:
              cell.alignment ??
              (cell.isHeader
                  ? PrintTextAlignment.center
                  : PrintTextAlignment.left),
          forceBold: cell.isHeader,
          defaultColor:
              PrintThemeData.parseCssColor(cell.textColorHex) ??
              (cell.isHeader
                  ? renderContext.theme.tableHeaderTextColor
                  : renderContext.theme.textColor),
        );
      }

      final pw.Widget padded = pw.Container(
        alignment: renderContext.toPdfAlignment(
          cell.alignment ??
              (cell.isHeader
                  ? PrintTextAlignment.center
                  : PrintTextAlignment.left),
          cell.verticalAlignment,
        ),
        padding: pw.EdgeInsets.fromLTRB(padL, padV, padR, padV),
        child: content,
      );

      final PdfColor? bgColor =
          PrintThemeData.parseCssColor(cell.backgroundColorHex) ??
          (cell.isHeader ? renderContext.theme.tableHeaderBgColor : null);

      items.add(
        _BandCellItem(
          placed: p,
          widget: padded,
          backgroundColor: bgColor,
          hasBorder: block.showBorder && cell.hasBorder,
          borderColor:
              PrintThemeData.parseCssColor(cell.borderColorHex) ?? borderColor,
        ),
      );
    }

    return _SpanGridBandWidget(
      columnWeights: columnWeights,
      rowCount: band.rowCount,
      minRowHeights: band.minRowHeights,
      items: items,
      defaultBorderColor: borderColor,
      borderWidth: borderWidth,
      showBorder: block.showBorder,
      collapseOuterBorder: collapseOuterBorder,
      isFirstBand: isFirstBand,
      isLastBand: isLastBand,
      drawVerticalLines: drawVerticalLines,
      drawHorizontalLines: drawHorizontalLines,
      drawOuterBorder: drawOuterBorder,
    );
  }

  static List<SpanGridBand> _splitOversizedRowBands({
    required List<SpanGridBand> bands,
    required List<double> columnWeights,
    required PrintSpanGridBlock block,
    required PrintRenderContext renderContext,
    required List<pw.Widget> Function(
      List<PrintBlock> nestedBlocks,
      bool allowPageSplit,
    )
    nestedBlocksBuilder,
    required double defaultFontSize,
    required PdfColor borderColor,
    required double borderWidth,
    required bool collapseOuterBorder,
    required bool drawVerticalLines,
    required bool drawHorizontalLines,
    required bool drawOuterBorder,
    required int depth,
    required pw.Context measureContext,
    required double maxBandHeight,
  }) {
    final double contentWidth =
        renderContext.pageSetup.toPdfPageFormat().availableWidth;
    final double weightSum = columnWeights.fold<double>(
      0.0,
      (double a, double b) => a + b,
    );
    final double safeWeightSum = weightSum > 0 ? weightSum : 1.0;

    // 预扣重复表头高度，确保拆出的每一段续行连同重复表头都能稳稳放进单页可用空间。
    double headerHeight = 0.0;
    if (block.repeatHeader) {
      for (int i = 0; i < bands.length; i++) {
        if (!bands[i].isHeader) continue;
        final _SpanGridBandWidget headerWidget = _buildBandWidget(
          band: bands[i],
          columnWeights: columnWeights,
          block: block,
          renderContext: renderContext,
          nestedBlocksBuilder: nestedBlocksBuilder,
          defaultFontSize: defaultFontSize,
          borderColor: borderColor,
          borderWidth: borderWidth,
          collapseOuterBorder: collapseOuterBorder,
          isFirstBand: i == 0,
          isLastBand: i == bands.length - 1,
          drawVerticalLines: drawVerticalLines,
          drawHorizontalLines: drawHorizontalLines,
          drawOuterBorder: drawOuterBorder,
          depth: depth,
        );
        headerHeight += measureWidgetHeight(
          headerWidget,
          measureContext,
          contentWidth,
        );
      }
    }

    final double maxDataBandHeight = math.max(96.0, maxBandHeight - headerHeight);
    final List<SpanGridBand> result = <SpanGridBand>[];

    for (int i = 0; i < bands.length; i++) {
      final SpanGridBand band = bands[i];
      if (band.isHeader || band.rowCount != 1) {
        result.add(band);
        continue;
      }

      final _SpanGridBandWidget candidate = _buildBandWidget(
        band: band,
        columnWeights: columnWeights,
        block: block,
        renderContext: renderContext,
        nestedBlocksBuilder: nestedBlocksBuilder,
        defaultFontSize: defaultFontSize,
        borderColor: borderColor,
        borderWidth: borderWidth,
        collapseOuterBorder: collapseOuterBorder,
        isFirstBand: i == 0,
        isLastBand: i == bands.length - 1,
        drawVerticalLines: drawVerticalLines,
        drawHorizontalLines: drawHorizontalLines,
        drawOuterBorder: drawOuterBorder,
        depth: depth,
      );
      final double measuredH = measureWidgetHeight(
        candidate,
        measureContext,
        contentWidth,
      );
      if (measuredH <= maxDataBandHeight) {
        result.add(band);
        continue;
      }

      final List<SpanGridBand> splitBands = _splitSingleOversizedBand(
        band: band,
        columnWeights: columnWeights,
        safeWeightSum: safeWeightSum,
        contentWidth: contentWidth,
        renderContext: renderContext,
        defaultFontSize: defaultFontSize,
        measureContext: measureContext,
        maxDataBandHeight: maxDataBandHeight,
      );
      result.addAll(splitBands);
    }
    return result;
  }

  static List<SpanGridBand> _splitSingleOversizedBand({
    required SpanGridBand band,
    required List<double> columnWeights,
    required double safeWeightSum,
    required double contentWidth,
    required PrintRenderContext renderContext,
    required double defaultFontSize,
    required pw.Context measureContext,
    required double maxDataBandHeight,
  }) {
    final int colCount = columnWeights.length;
    final List<double> colOffsets = List<double>.filled(colCount + 1, 0.0);
    for (int c = 0; c < colCount; c++) {
      colOffsets[c + 1] =
          colOffsets[c] + contentWidth * (columnWeights[c] / safeWeightSum);
    }

    // 检查各单元格是否含可拆分长文本；记录每个单元格的剩余文本指针。
    final List<String?> remainingText = List<String?>.filled(
      band.placedCells.length,
      null,
    );
    bool hasSplittableText = false;
    for (int i = 0; i < band.placedCells.length; i++) {
      final PrintSpanGridCell cell = band.placedCells[i].cell;
      if ((cell.nestedBlocks == null || cell.nestedBlocks!.isEmpty) &&
          cell.value is PrintTextCell) {
        final String raw = (cell.value as PrintTextCell).text;
        if (raw.length > 1) {
          remainingText[i] = raw;
          hasSplittableText = true;
        }
      }
    }
    if (!hasSplittableText) {
      return <SpanGridBand>[band];
    }

    double measureTextCellHeight(
      SpanGridPlacedCell placed,
      PrintTextCell textCell,
      String text,
    ) {
      final PrintSpanGridCell cell = placed.cell;
      final double padH =
          cell.paddingHorizontal ?? renderContext.theme.cellPaddingHorizontal;
      final double padL = cell.paddingLeft ?? padH;
      final double padR = cell.paddingRight ?? padH;
      final double padV =
          cell.paddingVertical ??
          (renderContext.pageSetup.fontScale == PrintFontScale.compact
              ? renderContext.theme.cellPaddingVertical * 0.85
              : renderContext.theme.cellPaddingVertical);
      final int startCol = placed.col.clamp(0, colCount - 1);
      final int endCol = (placed.col + placed.colSpan).clamp(
        startCol + 1,
        colCount,
      );
      final double cellWidth = colOffsets[endCol] - colOffsets[startCol];
      final pw.Widget probe = pw.Container(
        padding: pw.EdgeInsets.fromLTRB(padL, padV, padR, padV),
        child: renderContext.buildCellWidget(
          PrintTextCell(
            text,
            alignment: textCell.alignment,
            bold: textCell.bold,
            colorHex: textCell.colorHex,
          ),
          fontSize: defaultFontSize,
          defaultAlignment: cell.alignment ?? PrintTextAlignment.left,
          forceBold: cell.isHeader,
          defaultColor:
              PrintThemeData.parseCssColor(cell.textColorHex) ??
              renderContext.theme.textColor,
        ),
      );
      return measureWidgetHeight(probe, measureContext, cellWidth);
    }

    String takeFittingPrefix(
      SpanGridPlacedCell placed,
      PrintTextCell textCell,
      String source,
      double maxHeight,
    ) {
      if (source.isEmpty ||
          measureTextCellHeight(placed, textCell, source) <= maxHeight) {
        return source;
      }
      // 使用 rune 索引二分查找，杜绝拆分 Emoji / 增补字符代理对。
      final List<int> runeEndOffsets = <int>[];
      int offset = 0;
      for (final int rune in source.runes) {
        offset += rune > 0xFFFF ? 2 : 1;
        runeEndOffsets.add(offset);
      }
      int lo = 1;
      int hi = runeEndOffsets.length;
      int best = 1;
      while (lo <= hi) {
        final int mid = (lo + hi) >> 1;
        final String candidate = source.substring(0, runeEndOffsets[mid - 1]);
        final double h = measureTextCellHeight(placed, textCell, candidate);
        if (h <= maxHeight) {
          best = mid;
          lo = mid + 1;
        } else {
          hi = mid - 1;
        }
      }
      int cutIdx = runeEndOffsets[best - 1];
      if (best < runeEndOffsets.length) {
        // 优先在末段换行符或句号/逗号/空白处优雅断段，避免硬切断单词或短语。
        final int minPreferred = (cutIdx * 0.6).floor();
        final String window = source.substring(minPreferred, cutIdx);
        int preferredOffset = window.lastIndexOf('\n');
        if (preferredOffset < 0) {
          for (int k = window.length - 1; k >= 0; k--) {
            final String ch = window[k];
            if (ch == '。' ||
                ch == '；' ||
                ch == '！' ||
                ch == '？' ||
                ch == '，' ||
                ch == '、' ||
                ch == ' ') {
              preferredOffset = k;
              break;
            }
          }
        }
        if (preferredOffset >= 0) {
          cutIdx = minPreferred + preferredOffset + 1;
        }
      }
      return source.substring(0, cutIdx);
    }

    final List<SpanGridBand> chunks = <SpanGridBand>[];
    const int maxChunks = 200;
    final double targetHeight = math.max(48.0, maxDataBandHeight - 4.0);

    for (int chunkIdx = 0; chunkIdx < maxChunks; chunkIdx++) {
      bool anyLeft = false;
      final List<SpanGridPlacedCell> chunkCells = <SpanGridPlacedCell>[];

      for (int i = 0; i < band.placedCells.length; i++) {
        final SpanGridPlacedCell placed = band.placedCells[i];
        final PrintSpanGridCell cell = placed.cell;
        final String? left = remainingText[i];

        if (left != null) {
          final PrintTextCell originalText = cell.value as PrintTextCell;
          if (left.isEmpty) {
            chunkCells.add(
              SpanGridPlacedCell(
                row: 0,
                col: placed.col,
                colSpan: placed.colSpan,
                rowSpan: 1,
                cell: _copyCellWithValue(cell, const PrintTextCell('')),
              ),
            );
          } else {
            final double fullH = measureTextCellHeight(
              placed,
              originalText,
              left,
            );
            if (fullH <= targetHeight && chunkIdx == 0) {
              // 正常短文本列仅在第 0 段完整显示，续行留空。
              chunkCells.add(placed);
              remainingText[i] = '';
            } else {
              final String piece = takeFittingPrefix(
                placed,
                originalText,
                left,
                targetHeight,
              );
              final String nextLeft = left.substring(piece.length);
              remainingText[i] = nextLeft;
              if (nextLeft.isNotEmpty) {
                anyLeft = true;
              }
              chunkCells.add(
                SpanGridPlacedCell(
                  row: 0,
                  col: placed.col,
                  colSpan: placed.colSpan,
                  rowSpan: 1,
                  cell: _copyCellWithValue(
                    cell,
                    PrintTextCell(
                      piece,
                      alignment: originalText.alignment,
                      bold: originalText.bold,
                      colorHex: originalText.colorHex,
                    ),
                  ),
                ),
              );
            }
          }
        } else if (chunkIdx == 0) {
          chunkCells.add(placed);
        } else {
          chunkCells.add(
            SpanGridPlacedCell(
              row: 0,
              col: placed.col,
              colSpan: placed.colSpan,
              rowSpan: 1,
              cell: _copyCellWithValue(cell, const PrintTextCell('')),
            ),
          );
        }
      }

      chunks.add(
        SpanGridBand(
          startRow: band.startRow,
          endRow: band.startRow,
          isHeader: false,
          minRowHeights: chunkIdx == 0 ? band.minRowHeights : const <double>[0],
          placedCells: chunkCells,
        ),
      );

      if (!anyLeft) {
        break;
      }
    }

    return chunks;
  }

  static PrintSpanGridCell _copyCellWithValue(
    PrintSpanGridCell source,
    PrintCellValue value,
  ) {
    return PrintSpanGridCell(
      value: value,
      colSpan: source.colSpan,
      rowSpan: source.rowSpan,
      backgroundColorHex: source.backgroundColorHex,
      textColorHex: source.textColorHex,
      borderColorHex: source.borderColorHex,
      hasBorder: source.hasBorder,
      alignment: source.alignment,
      verticalAlignment: source.verticalAlignment,
      paddingHorizontal: source.paddingHorizontal,
      paddingLeft: source.paddingLeft,
      paddingRight: source.paddingRight,
      paddingVertical: source.paddingVertical,
      isHeader: source.isHeader,
      nestedBlocks: source.nestedBlocks,
    );
  }
}

class _BandCellItem {
  const _BandCellItem({
    required this.placed,
    required this.widget,
    required this.backgroundColor,
    required this.hasBorder,
    required this.borderColor,
  });

  final SpanGridPlacedCell placed;
  final pw.Widget widget;
  final PdfColor? backgroundColor;
  final bool hasBorder;
  final PdfColor borderColor;
}

class _ComputedCellRect {
  const _ComputedCellRect({
    required this.item,
    required this.left,
    required this.topFromBandTop,
    required this.width,
    required this.height,
  });

  final _BandCellItem item;
  final double left;
  final double topFromBandTop;
  final double width;
  final double height;
}

/// 精确执行 2D `colspan`/`rowspan` 尺寸求解与矢量绘制的自定义 PDF 组件。
class _SpanGridBandWidget extends pw.Widget {
  _SpanGridBandWidget({
    required this.columnWeights,
    required this.rowCount,
    required this.minRowHeights,
    required this.items,
    required this.defaultBorderColor,
    required this.borderWidth,
    required this.showBorder,
    required this.collapseOuterBorder,
    required this.isFirstBand,
    required this.isLastBand,
    required this.drawVerticalLines,
    required this.drawHorizontalLines,
    required this.drawOuterBorder,
  });

  final List<double> columnWeights;
  final int rowCount;
  final List<double> minRowHeights;
  final List<_BandCellItem> items;
  final PdfColor defaultBorderColor;
  final double borderWidth;
  final bool showBorder;
  final bool collapseOuterBorder;
  final bool isFirstBand;
  final bool isLastBand;
  final bool drawVerticalLines;
  final bool drawHorizontalLines;
  final bool drawOuterBorder;

  List<_ComputedCellRect> _rects = const <_ComputedCellRect>[];
  double _totalHeight = 0;
  double? _cachedLayoutWidth;

  @override
  void layout(
    pw.Context context,
    pw.BoxConstraints constraints, {
    bool parentUsesSize = false,
  }) {
    final double totalWidth = constraints.maxWidth.isFinite
        ? constraints.maxWidth
        : 500.0;
    // 嵌套表格在同一宽度下会被外层两趟测量（自然高度测量 + 紧约束定高），
    // 按宽度短路缓存可彻底消除深层嵌套表格 2^D 指数级 layout 爆炸。
    if (_cachedLayoutWidth != null &&
        (_cachedLayoutWidth! - totalWidth).abs() < 0.01) {
      box = PdfRect(0, 0, totalWidth, _totalHeight);
      return;
    }
    _cachedLayoutWidth = totalWidth;
    final double weightSum = columnWeights.fold<double>(
      0.0,
      (double a, double b) => a + b,
    );
    final double safeSum = weightSum > 0 ? weightSum : 1.0;

    final List<double> colWidths = columnWeights
        .map((double w) => totalWidth * (w / safeSum))
        .toList();
    final List<double> colOffsets = List<double>.filled(colWidths.length + 1, 0);
    for (int i = 0; i < colWidths.length; i++) {
      colOffsets[i + 1] = colOffsets[i] + colWidths[i];
    }

    // 1. 测量每个格子在确定宽度下的自然高度
    final List<double> measuredHeights = List<double>.filled(items.length, 0);
    for (int i = 0; i < items.length; i++) {
      final SpanGridPlacedCell p = items[i].placed;
      final int startCol = p.col.clamp(0, colWidths.length - 1);
      final int endCol = (p.col + p.colSpan).clamp(startCol + 1, colWidths.length);
      final double cellWidth = colOffsets[endCol] - colOffsets[startCol];
      items[i].widget.layout(
        context,
        pw.BoxConstraints(minWidth: cellWidth, maxWidth: cellWidth),
        parentUsesSize: true,
      );
      measuredHeights[i] = items[i].widget.box?.height ?? 0.0;
    }

    // 2. 求解各逻辑行高度（先单行，后跨行约束传播）
    final List<double> rowHeights = List<double>.generate(
      rowCount,
      (int r) => math.max(r < minRowHeights.length ? minRowHeights[r] : 0.0, 12.0),
    );

    for (int i = 0; i < items.length; i++) {
      final SpanGridPlacedCell p = items[i].placed;
      if (p.rowSpan == 1 && p.row < rowCount) {
        rowHeights[p.row] = math.max(rowHeights[p.row], measuredHeights[i]);
      }
    }

    for (int i = 0; i < items.length; i++) {
      final SpanGridPlacedCell p = items[i].placed;
      if (p.rowSpan > 1) {
        final int startR = p.row.clamp(0, rowCount - 1);
        final int endR = (p.row + p.rowSpan).clamp(startR + 1, rowCount);
        double currentSum = 0;
        for (int r = startR; r < endR; r++) {
          currentSum += rowHeights[r];
        }
        final double deficit = measuredHeights[i] - currentSum;
        if (deficit > 0) {
          rowHeights[endR - 1] += deficit;
        }
      }
    }

    final List<double> rowOffsets = List<double>.filled(rowCount + 1, 0);
    for (int r = 0; r < rowCount; r++) {
      rowOffsets[r + 1] = rowOffsets[r] + rowHeights[r];
    }
    _totalHeight = rowOffsets[rowCount];

    // 3. 以精确 (width, height) 紧约束重新布局每个格子，并缓存绘制矩形
    final List<_ComputedCellRect> rects = <_ComputedCellRect>[];
    for (int i = 0; i < items.length; i++) {
      final SpanGridPlacedCell p = items[i].placed;
      final int startCol = p.col.clamp(0, colWidths.length - 1);
      final int endCol = (p.col + p.colSpan).clamp(startCol + 1, colWidths.length);
      final int startRow = p.row.clamp(0, rowCount - 1);
      final int endRow = (p.row + p.rowSpan).clamp(startRow + 1, rowCount);

      final double left = colOffsets[startCol];
      final double width = colOffsets[endCol] - left;
      final double topFromBandTop = rowOffsets[startRow];
      final double height = rowOffsets[endRow] - topFromBandTop;

      items[i].widget.layout(
        context,
        pw.BoxConstraints.tightFor(width: width, height: height),
        parentUsesSize: true,
      );

      rects.add(
        _ComputedCellRect(
          item: items[i],
          left: left,
          topFromBandTop: topFromBandTop,
          width: width,
          height: height,
        ),
      );
    }

    _rects = rects;
    box = PdfRect(0, 0, totalWidth, _totalHeight);
  }

  @override
  void paint(pw.Context context) {
    super.paint(context);
    final PdfRect? selfBox = box;
    if (selfBox == null) return;

    final double originX = selfBox.left;
    final double originY = selfBox.bottom;
    final int colCount = columnWeights.length;

    // 1. 绘制单元格背景填充
    for (final _ComputedCellRect rect in _rects) {
      final PdfColor? bg = rect.item.backgroundColor;
      if (bg == null) continue;
      final double x = originX + rect.left;
      final double y = originY + (_totalHeight - rect.topFromBandTop - rect.height);
      context.canvas
        ..saveContext()
        ..setFillColor(bg)
        ..drawRect(x, y, rect.width, rect.height)
        ..fillPath()
        ..restoreContext();
    }

    // 2. 绘制单元格内容组件
    for (final _ComputedCellRect rect in _rects) {
      final double x = originX + rect.left;
      final double y = originY + (_totalHeight - rect.topFromBandTop - rect.height);
      rect.item.widget.box = PdfRect(x, y, rect.width, rect.height);
      rect.item.widget.paint(context);
    }

    // 3. 绘制精确矢量网格线（支持 collapseOuterBorder 与横/竖/外框分控）
    if (showBorder && borderWidth > 0) {
      context.canvas
        ..saveContext()
        ..setLineWidth(borderWidth);

      for (final _ComputedCellRect rect in _rects) {
        if (!rect.item.hasBorder) continue;
        final SpanGridPlacedCell p = rect.item.placed;
        final double x1 = originX + rect.left;
        final double x2 = x1 + rect.width;
        final double yBottom =
            originY + (_totalHeight - rect.topFromBandTop - rect.height);
        final double yTop = yBottom + rect.height;

        final bool atTopOuter = isFirstBand && p.row == 0;
        final bool atBottomOuter = isLastBand && (p.row + p.rowSpan >= rowCount);
        final bool atLeftOuter = p.col == 0;
        final bool atRightOuter = p.col + p.colSpan >= colCount;

        final bool drawTop = atTopOuter
            ? (drawOuterBorder && !collapseOuterBorder)
            : drawHorizontalLines;
        final bool drawBottom = atBottomOuter
            ? (drawOuterBorder && !collapseOuterBorder) ||
                (!drawOuterBorder && drawHorizontalLines)
            : drawHorizontalLines;
        final bool drawLeft = atLeftOuter
            ? (drawOuterBorder && !collapseOuterBorder)
            : drawVerticalLines;
        final bool drawRight = atRightOuter
            ? (drawOuterBorder && !collapseOuterBorder)
            : drawVerticalLines;

        context.canvas.setStrokeColor(rect.item.borderColor);
        if (drawTop) {
          context.canvas
            ..moveTo(x1, yTop)
            ..lineTo(x2, yTop)
            ..strokePath();
        }
        if (drawBottom) {
          context.canvas
            ..moveTo(x1, yBottom)
            ..lineTo(x2, yBottom)
            ..strokePath();
        }
        if (drawLeft) {
          context.canvas
            ..moveTo(x1, yBottom)
            ..lineTo(x1, yTop)
            ..strokePath();
        }
        if (drawRight) {
          context.canvas
            ..moveTo(x2, yBottom)
            ..lineTo(x2, yTop)
            ..strokePath();
        }
      }

      context.canvas.restoreContext();
    }
  }
}
