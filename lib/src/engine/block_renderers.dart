import 'dart:math' as math;
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../formatters/print_formatters.dart';
import '../ir/print_block.dart';
import '../ir/print_cell.dart';
import '../ir/print_page_chrome.dart';
import '../ir/print_page_setup.dart';
import '../theme/print_theme.dart';
import 'pdf_image_loader.dart';
import 'render_context.dart';
import 'span_grid_renderer.dart';

/// 不可跨页原子容器（显式覆写 `canSpan/hasMoreWidgets` 并绘制子组件，兼容全版本 `package:pdf`）。
class _KeepTogether extends pw.SingleChildWidget {
  _KeepTogether({required pw.Widget child}) : super(child: child);

  @override
  bool get canSpan => false;

  @override
  bool get hasMoreWidgets => false;

  @override
  void paint(pw.Context context) {
    super.paint(context);
    paintChild(context);
  }
}

/// 各 [PrintBlock] 专用矢量渲染器集合。
class PrintBlockRenderers {
  const PrintBlockRenderers._();

  /// 区块嵌套渲染最大深度上限（防深层嵌套引发 StackOverflowError）。
  static const int maxNestingDepth = 32;

  /// 将一组 [PrintBlock] 渲染为 `package:pdf` 组件列表（供 `pw.MultiPage` 或嵌套单元格使用）。
  static List<pw.Widget> renderBlocks(
    List<PrintBlock> blocks,
    PrintRenderContext ctx, {
    bool allowPageSplit = true,
    int depth = 0,
  }) {
    if (depth >= maxNestingDepth || blocks.isEmpty) {
      return const <pw.Widget>[];
    }
    final int? sharedTwoColLabelCols = _resolveSharedTwoColLabelCols(
      blocks,
      ctx,
    );
    final double spacing = ctx.pageSetup.fontScale == PrintFontScale.compact
        ? ctx.theme.blockSpacing * 0.75
        : ctx.theme.blockSpacing;

    final List<pw.Widget> widgets = <pw.Widget>[];
    for (int i = 0; i < blocks.length; i++) {
      final PrintBlock block = blocks[i];
      if (!block.visible) continue;

      final List<pw.Widget> rendered = _renderSingleBlock(
        block,
        ctx,
        allowPageSplit: allowPageSplit,
        sharedTwoColLabelCols: sharedTwoColLabelCols,
        depth: depth,
      );
      if (rendered.isEmpty) continue;

      if (widgets.isNotEmpty &&
          block is! PrintPageBreakBlock &&
          block is! PrintDividerBlock) {
        widgets.add(pw.SizedBox(height: spacing));
      }
      widgets.addAll(rendered);
    }
    return widgets;
  }

  /// 计算整份文档 2 列主表区块共享的基准标签列宽（4/24 或 5/24），
  /// 既消除 8-9 字长标签（如「截止当期累计已执行」）的末字折行，又让跨分组竖线上下像素级对齐。
  static int? _resolveSharedTwoColLabelCols(
    List<PrintBlock> blocks,
    PrintRenderContext ctx,
  ) {
    final double contentW = ctx.pageSetup.toPdfPageFormat().availableWidth;
    final double fontSize = ctx.scaledFont(ctx.theme.baseFontSize);
    final double fourColPt =
        contentW * (4.0 / 24.0) - ctx.theme.cellPaddingHorizontal * 2;
    bool hasTwoColBlock = false;
    bool needsFiveCols = false;

    for (final PrintBlock b in blocks) {
      if (!b.visible || b is! PrintGridBlock) continue;
      final List<PrintGridItem> visible =
          b.items.where((PrintGridItem e) => e.effectiveVisible).toList();
      if (visible.isEmpty) continue;
      final List<int> nonFull = visible
          .where((PrintGridItem e) => e.span < b.columns)
          .map((PrintGridItem e) => e.span.clamp(1, b.columns))
          .toList();
      if (nonFull.isEmpty) continue;
      final int minSlot = nonFull.reduce(math.min);
      if (minSlot == 12 && b.columns == 24) {
        hasTwoColBlock = true;
        for (final PrintGridItem item in visible) {
          final double labelPt =
              PrintFormatters.estimateTextWidthPt(item.label.trim(), fontSize);
          if (labelPt > fourColPt * 0.96 && labelPt <= fourColPt * 1.42) {
            needsFiveCols = true;
            break;
          }
        }
      }
    }
    if (!hasTwoColBlock) return null;
    return needsFiveCols ? 5 : 4;
  }

  static List<pw.Widget> _renderSingleBlock(
    PrintBlock block,
    PrintRenderContext ctx, {
    required bool allowPageSplit,
    int? sharedTwoColLabelCols,
    int depth = 0,
  }) {
    switch (block) {
      case PrintHeaderBlock():
        return <pw.Widget>[_renderHeader(block, ctx)];
      case PrintSectionBlock():
        return <pw.Widget>[_renderSection(block, ctx)];
      case PrintGridBlock():
        return _renderGrid(
          block,
          ctx,
          allowPageSplit: allowPageSplit,
          sharedTwoColLabelCols: sharedTwoColLabelCols,
          depth: depth,
        );
      case PrintTableBlock():
        return _renderTable(
          block,
          ctx,
          allowPageSplit: allowPageSplit,
          depth: depth,
        );
      case PrintApprovalBlock():
        return _renderApproval(
          block,
          ctx,
          allowPageSplit: allowPageSplit,
          depth: depth,
        );
      case PrintGalleryBlock():
        return _renderGallery(block, ctx, depth: depth);
      case PrintFooterBlock():
        return <pw.Widget>[_renderFooter(block, ctx, depth: depth)];
      case PrintSpanGridBlock():
        return <pw.Widget>[
          SpanGridRenderer.render(
            block: block,
            renderContext: ctx,
            nestedBlocksBuilder: (List<PrintBlock> nested, bool split) =>
                renderBlocks(
                  nested,
                  ctx,
                  allowPageSplit: split,
                  depth: depth + 1,
                ),
            allowPageSplit: allowPageSplit,
            depth: depth,
          ),
        ];
      case PrintRichHtmlBlock():
        return renderBlocks(
          block.blocks,
          ctx,
          allowPageSplit: allowPageSplit,
          depth: depth + 1,
        );
      case PrintParagraphBlock():
        return <pw.Widget>[_renderParagraph(block, ctx)];
      case PrintDividerBlock():
        return <pw.Widget>[_renderDivider(block, ctx)];
      case PrintPageBreakBlock():
        return allowPageSplit ? <pw.Widget>[pw.NewPage()] : const <pw.Widget>[];
    }
  }

  static pw.Widget _renderHeader(
    PrintHeaderBlock block,
    PrintRenderContext ctx,
  ) {
    final Uint8List? logoBytes =
        block.logo != null ? ctx.resolveImageBytes(block.logo!) : null;
    final bool hasLogo = logoBytes != null && logoBytes.isNotEmpty;
    final bool hasBarcode =
        block.barcode != null && block.barcode!.data.trim().isNotEmpty;

    final pw.Widget titleColumn = pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.center,
      mainAxisSize: pw.MainAxisSize.min,
      children: <pw.Widget>[
        if (block.companyName != null && block.companyName!.trim().isNotEmpty)
          pw.Padding(
            padding: const pw.EdgeInsets.only(bottom: 2),
            child: pw.Text(
              block.companyName!,
              textAlign: pw.TextAlign.center,
              style: ctx.textStyle(
                fontSize: ctx.theme.subtitleFontSize,
                bold: true,
                color: ctx.theme.mutedTextColor,
              ),
            ),
          ),
        pw.Text(
          block.title,
          textAlign: pw.TextAlign.center,
          style: ctx.titleStyle(),
        ),
        if (block.subtitle != null && block.subtitle!.trim().isNotEmpty)
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 3),
            child: pw.Text(
              block.subtitle!,
              textAlign: pw.TextAlign.center,
              style: ctx.textStyle(
                fontSize: ctx.theme.subtitleFontSize,
                color: ctx.theme.mutedTextColor,
              ),
            ),
          ),
      ],
    );

    final pw.Widget topRow = pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.center,
      children: <pw.Widget>[
        if (hasLogo)
          pw.Container(
            width: block.logo!.width ?? 72,
            height: (block.logo!.height ?? 36).clamp(1.0, ctx.maxMediaHeightPt),
            alignment: pw.Alignment.centerLeft,
            child: PdfImageLoader.buildImageWidget(
              block.logo!.url ?? block.logo!.name ?? '',
              logoBytes,
              fit: pw.BoxFit.contain,
              altText: block.logo!.altText,
              placeholderStyle: ctx.textStyle(
                fontSize: ctx.theme.footerFontSize,
                color: ctx.theme.mutedTextColor,
              ),
              imageProviderCache: ctx.imageProviderCache,
            ),
          )
        else if (hasBarcode)
          pw.SizedBox(width: block.barcode!.width),
        pw.Expanded(child: titleColumn),
        if (hasBarcode)
          pw.Padding(
            padding: const pw.EdgeInsets.only(left: 8),
            child: ctx.buildBarcodeWidget(block.barcode!),
          )
        else if (hasLogo)
          pw.SizedBox(width: block.logo!.width ?? 72),
      ],
    );

    final List<PrintGridItem> visibleMeta =
        block.metaItems.where((PrintGridItem e) => e.effectiveVisible).toList();

    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      mainAxisSize: pw.MainAxisSize.min,
      children: <pw.Widget>[
        topRow,
        if (visibleMeta.isNotEmpty)
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 6),
            child: pw.Wrap(
              spacing: 14,
              runSpacing: 4,
              alignment: pw.WrapAlignment.spaceBetween,
              children: visibleMeta.map((PrintGridItem item) {
                return pw.Text(
                  '${item.label}：${item.value.plainText}',
                  style: ctx.textStyle(
                    fontSize: ctx.theme.footerFontSize,
                    color: ctx.theme.mutedTextColor,
                  ),
                );
              }).toList(),
            ),
          ),
        if (block.showBottomDivider) ...<pw.Widget>[
          pw.SizedBox(height: 6),
          if (ctx.theme.headerDoubleLine) ...<pw.Widget>[
            pw.Container(height: 1.6, color: ctx.theme.dividerColor),
            pw.SizedBox(height: 1.8),
            pw.Container(height: 0.6, color: ctx.theme.dividerColor),
          ] else
            pw.Container(height: 0.8, color: ctx.theme.dividerColor),
        ],
      ],
    );
  }

  static pw.Widget _renderSection(
    PrintSectionBlock block,
    PrintRenderContext ctx,
  ) {
    if (ctx.theme.sectionAccentBar) {
      return pw.Container(
        padding: const pw.EdgeInsets.symmetric(vertical: 3),
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.center,
          children: <pw.Widget>[
            pw.Container(
              width: 3,
              height: ctx.scaledFont(ctx.theme.sectionFontSize) + 2,
              decoration: pw.BoxDecoration(
                color: ctx.theme.accentColor,
                borderRadius: const pw.BorderRadius.all(pw.Radius.circular(1.5)),
              ),
            ),
            pw.SizedBox(width: 6),
            pw.Text(
              block.title,
              style: ctx.textStyle(
                fontSize: ctx.theme.sectionFontSize,
                bold: true,
                color: ctx.theme.textColor,
              ),
            ),
            if (block.subtitle != null && block.subtitle!.trim().isNotEmpty) ...<pw.Widget>[
              pw.SizedBox(width: 8),
              pw.Text(
                block.subtitle!,
                style: ctx.textStyle(
                  fontSize: ctx.theme.footerFontSize,
                  color: ctx.theme.mutedTextColor,
                ),
              ),
            ],
          ],
        ),
      );
    }

    return pw.Container(
      width: double.infinity,
      padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: pw.BoxDecoration(
        color: ctx.theme.sectionBgColor,
        border: ctx.theme.sectionBgColor == null
            ? pw.Border(
                bottom: pw.BorderSide(
                  color: ctx.theme.dividerColor,
                  width: 0.8,
                ),
              )
            : null,
      ),
      child: pw.Text(
        block.title,
        style: ctx.textStyle(
          fontSize: ctx.theme.sectionFontSize,
          bold: true,
          color: ctx.theme.textColor,
        ),
      ),
    );
  }

  static List<pw.Widget> _renderGrid(
    PrintGridBlock block,
    PrintRenderContext ctx, {
    required bool allowPageSplit,
    int? sharedTwoColLabelCols,
    int depth = 0,
  }) {
    final List<PrintGridItem> visibleItems =
        block.items.where((PrintGridItem e) => e.effectiveVisible).toList();
    if (visibleItems.isEmpty) return const <pw.Widget>[];

    final int totalGridCols = block.columns.clamp(1, 24);
    final List<PrintSpanGridRow> gridRows = <PrintSpanGridRow>[];
    final String? labelBgHex = _pdfColorToHex(ctx.theme.labelBgColor);
    final bool borderlessStyle =
        ctx.theme.labelBgColor == null && !ctx.theme.gridVerticalLines;

    // 推导本区块基准标签列宽（1 列=6/24、2 列=4~5/24、3 列=3/24），
    // 确保整行合并项（span==24）与上下多列行的标签竖线像素级对齐。
    final List<int> nonFullSpans = visibleItems
        .where((PrintGridItem e) => e.span < totalGridCols)
        .map((PrintGridItem e) => e.span.clamp(1, totalGridCols))
        .toList();
    final int alignedLabelCols;
    if (nonFullSpans.isEmpty) {
      alignedLabelCols = math.max(2, (totalGridCols * 0.25).round());
    } else {
      final int minSlot = nonFullSpans.reduce(math.min);
      final bool hasCustomLabelRatio =
          (block.labelWidthRatio - 0.35).abs() > 0.001;
      if (!hasCustomLabelRatio &&
          minSlot == 12 &&
          totalGridCols == 24 &&
          sharedTwoColLabelCols != null) {
        alignedLabelCols = sharedTwoColLabelCols;
      } else {
        alignedLabelCols = math.max(
          2,
          math.min(
            minSlot - 1,
            (minSlot * block.labelWidthRatio.clamp(0.15, 0.65)).round(),
          ),
        );
      }
    }

    // 将 24 栅格项按行装填，每项拆成 label 格 + value 格（使用 24 单位精确宽度）
    List<PrintSpanGridCell> currentRowCells = <PrintSpanGridCell>[];
    int usedSpan = 0;

    void flushRow() {
      if (currentRowCells.isEmpty) return;
      if (usedSpan < totalGridCols) {
        final int remaining = totalGridCols - usedSpan;
        if (block.mergeTrailingCell) {
          final PrintSpanGridCell last = currentRowCells.removeLast();
          currentRowCells.add(
            PrintSpanGridCell(
              value: last.value,
              colSpan: last.colSpan + remaining,
              rowSpan: last.rowSpan,
              backgroundColorHex: last.backgroundColorHex,
              textColorHex: last.textColorHex,
              borderColorHex: last.borderColorHex,
              hasBorder: last.hasBorder,
              alignment: last.alignment,
              verticalAlignment: last.verticalAlignment,
              paddingHorizontal: last.paddingHorizontal,
              paddingLeft: last.paddingLeft,
              paddingRight: last.paddingRight,
              paddingVertical: last.paddingVertical,
              isHeader: last.isHeader,
              nestedBlocks: last.nestedBlocks,
            ),
          );
        } else if (block.fillEmptyRowCells) {
          currentRowCells.add(
            PrintSpanGridCell(
              value: const PrintTextCell(''),
              colSpan: remaining,
              hasBorder: block.showBorder,
            ),
          );
        }
      }
      gridRows.add(PrintSpanGridRow(cells: currentRowCells));
      currentRowCells = <PrintSpanGridCell>[];
      usedSpan = 0;
    }

    for (final PrintGridItem item in visibleItems) {
      final int itemSpan = item.span.clamp(1, totalGridCols);
      if (usedSpan + itemSpan > totalGridCols) {
        flushRow();
      }

      final double ratio =
          (item.labelWidthRatio ?? block.labelWidthRatio).clamp(0.15, 0.65);

      // 清理纯日期字段末尾冗余的 `00:00:00`
      final PrintCellValue normalizedValue = item.value is PrintTextCell
          ? PrintTextCell(
              PrintFormatters.cleanDateDisplay(
                (item.value as PrintTextCell).text,
              ),
              alignment: (item.value as PrintTextCell).alignment,
              bold: (item.value as PrintTextCell).bold,
              colorHex: (item.value as PrintTextCell).colorHex,
            )
          : item.value;

      if (itemSpan >= 3 && item.label.isNotEmpty) {
        final int labelCols;
        if (item.labelWidthRatio != null) {
          labelCols = math.max(
            1,
            math.min(itemSpan - 1, (itemSpan * ratio).round()),
          );
        } else if (itemSpan >= totalGridCols) {
          labelCols = math.min(itemSpan - 1, alignedLabelCols);
        } else if ((block.labelWidthRatio - 0.35).abs() <= 0.001 &&
            itemSpan == 12 &&
            totalGridCols == 24 &&
            sharedTwoColLabelCols != null) {
          labelCols = sharedTwoColLabelCols;
        } else {
          labelCols = math.max(
            1,
            math.min(itemSpan - 1, (itemSpan * ratio).round()),
          );
        }
        final int valueCols = itemSpan - labelCols;

        String labelText = item.label.trim();
        if (borderlessStyle &&
            labelText.isNotEmpty &&
            !labelText.endsWith('：') &&
            !labelText.endsWith(':')) {
          labelText = '$labelText：';
        }

        currentRowCells.add(
          PrintSpanGridCell(
            value: PrintTextCell(
              labelText,
              bold: borderlessStyle ? false : item.labelBold,
              alignment: PrintTextAlignment.left,
            ),
            colSpan: labelCols,
            rowSpan: item.rowSpan,
            backgroundColorHex: labelBgHex,
            textColorHex: ctx.theme.labelBgColor == null
                ? _pdfColorToHex(ctx.theme.mutedTextColor)
                : null,
            hasBorder: block.showBorder,
            alignment: PrintTextAlignment.left,
            paddingLeft: borderlessStyle ? 2.0 : null,
            paddingRight: borderlessStyle ? 3.0 : null,
          ),
        );
        currentRowCells.add(
          PrintSpanGridCell(
            value: normalizedValue,
            colSpan: valueCols,
            rowSpan: item.rowSpan,
            hasBorder: block.showBorder,
            alignment: item.alignment ?? PrintTextAlignment.left,
            paddingLeft: borderlessStyle ? 2.0 : null,
            paddingRight: borderlessStyle ? 14.0 : null,
          ),
        );
      } else {
        final String combined =
            item.label.isEmpty
                ? normalizedValue.plainText
                : '${item.label}：${normalizedValue.plainText}';
        currentRowCells.add(
          PrintSpanGridCell(
            value: PrintTextCell(combined, alignment: item.alignment),
            colSpan: itemSpan,
            rowSpan: item.rowSpan,
            hasBorder: block.showBorder,
            alignment: item.alignment ?? PrintTextAlignment.left,
          ),
        );
      }

      usedSpan += itemSpan;
      if (usedSpan >= totalGridCols) {
        flushRow();
      }
    }
    flushRow();

    final PrintSpanGridBlock spanBlock = PrintSpanGridBlock(
      id: '${block.id}_span',
      columnWeights: List<double>.filled(totalGridCols, 1.0),
      rows: gridRows,
      showBorder: block.showBorder,
      repeatHeader: false,
    );

    final double availH = ctx.pageSetup.toPdfPageFormat().availableHeight;
    final int maxKeepGridRows = availH < 460 ? 3 : 6;
    final bool hasMediaCell = visibleItems.any(
      (PrintGridItem item) =>
          item.value is PrintImageCell ||
          item.value is PrintSignatureCell ||
          item.value is PrintBarcodeCell,
    );
    final bool keepGridTogether =
        !allowPageSplit || (!hasMediaCell && gridRows.length <= maxKeepGridRows);
    final pw.Widget gridWidget = SpanGridRenderer.render(
      block: spanBlock,
      renderContext: ctx,
      nestedBlocksBuilder: (List<PrintBlock> nested, bool split) =>
          renderBlocks(nested, ctx, allowPageSplit: split, depth: depth + 1),
      allowPageSplit: !keepGridTogether,
      defaultFontSize: ctx.theme.baseFontSize,
      drawVerticalLines: ctx.theme.gridVerticalLines,
      drawHorizontalLines: ctx.theme.gridHorizontalLines,
      drawOuterBorder: ctx.theme.gridOuterBorder,
      depth: depth,
    );

    final bool hasTitle =
        block.showTitle && block.title != null && block.title!.trim().isNotEmpty;
    if (keepGridTogether && hasTitle) {
      return <pw.Widget>[
        _KeepTogether(
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            mainAxisSize: pw.MainAxisSize.min,
            children: <pw.Widget>[
              _renderSection(
                PrintSectionBlock(id: '${block.id}_title', title: block.title!),
                ctx,
              ),
              pw.SizedBox(height: 4),
              gridWidget,
            ],
          ),
        ),
      ];
    }

    final List<pw.Widget> out = <pw.Widget>[];
    if (hasTitle) {
      out.add(
        _renderSection(
          PrintSectionBlock(id: '${block.id}_title', title: block.title!),
          ctx,
        ),
      );
      out.add(pw.SizedBox(height: 4));
    }
    out.add(gridWidget);
    return out;
  }

  static List<pw.Widget> _renderTable(
    PrintTableBlock block,
    PrintRenderContext ctx, {
    required bool allowPageSplit,
    int depth = 0,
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
    final int maxKeepTableRows = availH < 460 ? 3 : 5;
    final bool keepBandTogether =
        !allowPageSplit || block.rows.length <= maxKeepTableRows;

    final List<PrintSpanGridRow> gridRows = <PrintSpanGridRow>[];
    final String? headerBgHex = _pdfColorToHex(ctx.theme.tableHeaderBgColor);
    final String? stripeBgHex = _pdfColorToHex(ctx.theme.tableStripeColor);
    final String? summaryBgHex = _pdfColorToHex(ctx.theme.tableSummaryBgColor);

    // 跨页大表（> maxKeepTableRows）将子表标题纳入 repeat 表头带首行，
    // 既杜绝页底孤立标题，又让后续每页清晰展示当前子表名与列头。
    final bool embedTitleInHeader = !keepBandTogether && bandTitle != null;
    if (embedTitleInHeader) {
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
                colorHex: _pdfColorToHex(ctx.theme.mutedTextColor),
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
    final List<PrintTableRow> summaryRows = block.summarySourceRows ?? block.rows;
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

    final PrintSpanGridBlock spanBlock = PrintSpanGridBlock(
      id: '${block.id}${bandIdSuffix}_span',
      columnWeights: weights,
      rows: gridRows,
      showBorder: block.showBorder,
      repeatHeader: block.repeatHeader,
      roundedOuterBorder:
          ctx.theme.tableRoundedOuterBorder && !embedTitleInHeader,
    );

    final pw.Widget tableWidget = SpanGridRenderer.render(
      block: spanBlock,
      renderContext: ctx,
      nestedBlocksBuilder: (List<PrintBlock> nested, bool split) =>
          renderBlocks(nested, ctx, allowPageSplit: split, depth: depth + 1),
      allowPageSplit: !keepBandTogether,
      defaultFontSize: effectiveTableFont,
      depth: depth,
    );

    if (keepBandTogether) {
      return <pw.Widget>[
        _KeepTogether(
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            mainAxisSize: pw.MainAxisSize.min,
            children: <pw.Widget>[
              if (bandTitle != null) ...<pw.Widget>[
                _renderSection(
                  PrintSectionBlock(
                    id: '${block.id}${bandIdSuffix}_title',
                    title: bandTitle,
                  ),
                  ctx,
                ),
                pw.SizedBox(height: 4),
              ],
              tableWidget,
            ],
          ),
        ),
      ];
    }

    final List<pw.Widget> out = <pw.Widget>[];
    if (bandTitle != null && !embedTitleInHeader) {
      out.add(
        _renderSection(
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

  static List<pw.Widget> _renderApproval(
    PrintApprovalBlock block,
    PrintRenderContext ctx, {
    required bool allowPageSplit,
    int depth = 0,
  }) {
    final List<PrintApprovalColumn> visibleCols =
        block.columns.where((PrintApprovalColumn c) => c.visible).toList();
    if (visibleCols.isEmpty) return const <pw.Widget>[];

    final List<PrintTableColumn> tableCols = visibleCols
        .map(
          (PrintApprovalColumn c) => PrintTableColumn(
            key: c.key,
            title: c.title,
            widthFlex: c.widthFlex,
            alignment: c.alignment,
          ),
        )
        .toList();

    final List<PrintTableRow> rows = <PrintTableRow>[];
    for (int i = 0; i < block.records.length; i++) {
      final PrintApprovalRecord rec = block.records[i];
      final String actionText =
          (rec.actionLabel != null && rec.actionLabel!.trim().isNotEmpty)
              ? rec.actionLabel!
              : PrintFormatters.approvalActionLabel(rec.actionCode);
      final String timeText = rec.time == null
          ? ''
          : PrintFormatters.formatDate(rec.time, pattern: 'yyyy-MM-dd HH:mm:ss');

      rows.add(
        PrintTableRow(
          cells: <String, PrintCellValue>{
            'index': PrintTextCell('${i + 1}', alignment: PrintTextAlignment.center),
            'nodeName': PrintTextCell(rec.nodeName),
            'approver': PrintTextCell(rec.approver),
            'time': PrintTextCell(timeText),
            'action': PrintTextCell(
              actionText,
              alignment: PrintTextAlignment.center,
            ),
            'opinion': PrintTextCell(rec.opinion ?? ''),
            'signature': PrintSignatureCell(
              rec.signature,
              signerName: (rec.signature == null && timeText.isNotEmpty)
                  ? rec.approver
                  : null,
            ),
            for (final MapEntry<String, Object?> extra in rec.extra.entries)
              extra.key: PrintTextCell.fromDynamic(extra.value),
          },
        ),
      );
    }

    return _renderTable(
      PrintTableBlock(
        id: '${block.id}_table',
        title: block.title,
        showTitle: block.showTitle,
        showIndexColumn: false,
        repeatHeader: block.repeatHeader,
        columns: tableCols,
        rows: rows,
        showBorder: block.showBorder,
        striped: false,
        emptyText: block.emptyText,
      ),
      ctx,
      allowPageSplit: allowPageSplit,
      depth: depth,
    );
  }

  static List<pw.Widget> _renderGallery(
    PrintGalleryBlock block,
    PrintRenderContext ctx, {
    int depth = 0,
  }) {
    if (block.attachments.isEmpty) return const <pw.Widget>[];

    final List<PrintAttachmentItem> images =
        block.attachments.where((PrintAttachmentItem a) => a.isImage).toList();
    final List<PrintAttachmentItem> files =
        block.attachments.where((PrintAttachmentItem a) => !a.isImage).toList();

    final List<pw.Widget> out = <pw.Widget>[];
    if (block.showTitle && block.title.trim().isNotEmpty) {
      out.add(
        _renderSection(
          PrintSectionBlock(id: '${block.id}_title', title: block.title),
          ctx,
        ),
      );
      out.add(pw.SizedBox(height: 5));
    }

    if (images.isNotEmpty) {
      final int perRow = block.imagesPerRow.clamp(1, 6);
      final List<PrintSpanGridRow> imgRows = <PrintSpanGridRow>[];
      for (int i = 0; i < images.length; i += perRow) {
        final List<PrintSpanGridCell> rowCells = <PrintSpanGridCell>[];
        for (int j = 0; j < perRow; j++) {
          if (i + j < images.length) {
            final PrintAttachmentItem att = images[i + j];
            rowCells.add(
              PrintSpanGridCell(
                value: PrintImageCell(
                  <PrintImageSource>[att.toImageSource()],
                  maxHeight: block.imageHeight,
                  alignment: PrintTextAlignment.center,
                  placeholderText: att.name,
                ),
                hasBorder: block.showBorder,
                alignment: PrintTextAlignment.center,
                paddingHorizontal: 4,
                paddingVertical: 4,
              ),
            );
          } else {
            rowCells.add(
              PrintSpanGridCell(
                value: const PrintTextCell(''),
                hasBorder: block.showBorder,
              ),
            );
          }
        }
        imgRows.add(PrintSpanGridRow(cells: rowCells));
      }

      out.add(
        SpanGridRenderer.render(
          block: PrintSpanGridBlock(
            id: '${block.id}_images',
            columnWeights: List<double>.filled(perRow, 1.0),
            rows: imgRows,
            showBorder: block.showBorder,
            repeatHeader: false,
          ),
          renderContext: ctx,
          nestedBlocksBuilder: (List<PrintBlock> nested, bool split) =>
              renderBlocks(nested, ctx, allowPageSplit: split, depth: depth + 1),
          allowPageSplit: true,
          depth: depth,
        ),
      );
    }

    if (block.showFileList && files.isNotEmpty) {
      if (images.isNotEmpty) {
        out.add(pw.SizedBox(height: 6));
      }
      out.add(
        pw.Container(
          width: double.infinity,
          padding: const pw.EdgeInsets.all(6),
          decoration: block.showBorder
              ? pw.BoxDecoration(
                  border: pw.Border.all(
                    color: ctx.theme.borderColor,
                    width: ctx.theme.borderWidth,
                  ),
                )
              : null,
          child: ctx.buildCellWidget(
            PrintAttachmentListCell(files),
            fontSize: ctx.theme.tableFontSize,
          ),
        ),
      );
    }

    return out;
  }

  static pw.Widget _renderFooter(
    PrintFooterBlock block,
    PrintRenderContext ctx, {
    int depth = 0,
  }) {
    final List<PrintFooterItem> visibleItems =
        block.items.where((PrintFooterItem e) => e.visible).toList();
    if (visibleItems.isEmpty &&
        (block.declarationText == null || block.declarationText!.trim().isEmpty)) {
      return pw.SizedBox();
    }

    final int totalCols = block.columns.clamp(1, 24);
    final List<PrintSpanGridRow> rows = <PrintSpanGridRow>[];
    List<PrintSpanGridCell> current = <PrintSpanGridCell>[];
    int used = 0;

    void flush() {
      if (current.isEmpty) return;
      if (used < totalCols) {
        current.add(
          PrintSpanGridCell(
            value: const PrintTextCell(''),
            colSpan: totalCols - used,
            hasBorder: block.showBorder && !block.outerBorderOnly,
          ),
        );
      }
      rows.add(PrintSpanGridRow(cells: current));
      current = <PrintSpanGridCell>[];
      used = 0;
    }

    final bool hasBlankSignOffSlot = visibleItems.any(
      (PrintFooterItem e) => e.value.plainText.trim().isEmpty,
    );
    final double footerPadV = hasBlankSignOffSlot ? 10.0 : 5.0;

    for (final PrintFooterItem item in visibleItems) {
      final int span = item.span.clamp(1, totalCols);
      if (used + span > totalCols) flush();
      final String labelPrefix = item.label.isEmpty ? '' : '${item.label}：';
      current.add(
        PrintSpanGridCell(
          value: PrintTextCell('$labelPrefix${item.value.plainText}'),
          colSpan: span,
          hasBorder: block.showBorder && !block.outerBorderOnly,
          paddingHorizontal: 6,
          paddingVertical: footerPadV,
        ),
      );
      used += span;
      if (used >= totalCols) flush();
    }
    flush();

    final pw.Widget content = pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      mainAxisSize: pw.MainAxisSize.min,
      children: <pw.Widget>[
        if (rows.isNotEmpty)
          SpanGridRenderer.render(
            block: PrintSpanGridBlock(
              id: '${block.id}_grid',
              columnWeights: List<double>.filled(totalCols, 1.0),
              rows: rows,
              showBorder: block.showBorder && !block.outerBorderOnly,
              repeatHeader: false,
            ),
            renderContext: ctx,
            nestedBlocksBuilder: (List<PrintBlock> nested, bool split) =>
                renderBlocks(nested, ctx, allowPageSplit: split, depth: depth + 1),
            allowPageSplit: false,
            defaultFontSize: ctx.theme.footerFontSize,
            depth: depth,
          ),
        if (block.declarationText != null &&
            block.declarationText!.trim().isNotEmpty)
          pw.Padding(
            padding: const pw.EdgeInsets.fromLTRB(6, 4, 6, 4),
            child: pw.Text(
              block.declarationText!,
              style: ctx.textStyle(
                fontSize: ctx.theme.footerFontSize - 0.5,
                color: ctx.theme.mutedTextColor,
              ),
            ),
          ),
      ],
    );

    if (block.showBorder && block.outerBorderOnly) {
      return pw.Container(
        decoration: pw.BoxDecoration(
          border: pw.Border.all(
            color: ctx.theme.borderColor,
            width: ctx.theme.borderWidth,
          ),
        ),
        child: content,
      );
    }
    return content;
  }

  static pw.Widget _renderParagraph(
    PrintParagraphBlock block,
    PrintRenderContext ctx,
  ) {
    final double baseSize = switch (block.headingLevel) {
      1 => ctx.theme.titleFontSize,
      2 => ctx.theme.titleFontSize - 2,
      3 => ctx.theme.sectionFontSize + 1.5,
      4 => ctx.theme.sectionFontSize,
      5 => ctx.theme.baseFontSize + 0.5,
      6 => ctx.theme.baseFontSize,
      _ => ctx.theme.baseFontSize,
    };
    final bool headingBold = block.headingLevel >= 1 && block.headingLevel <= 6;

    final pw.Widget textWidget = ctx.buildCellWidget(
      PrintRichSpanCell(block.spans, alignment: block.alignment),
      fontSize: baseSize,
      defaultAlignment: block.alignment,
      forceBold: headingBold,
    );

    final pw.Widget row = block.bulletText != null
        ? pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: <pw.Widget>[
              pw.SizedBox(
                width: 14,
                child: pw.Text(
                  block.bulletText!,
                  style: ctx.textStyle(fontSize: baseSize, bold: headingBold),
                ),
              ),
              pw.Expanded(child: textWidget),
            ],
          )
        : textWidget;

    return pw.Padding(
      padding: pw.EdgeInsets.only(
        left: block.indentLeft,
        top: block.marginTop,
        bottom: block.marginBottom,
      ),
      child: row,
    );
  }

  static pw.Widget _renderDivider(
    PrintDividerBlock block,
    PrintRenderContext ctx,
  ) {
    final PdfColor color =
        PrintThemeData.parseCssColor(block.colorHex) ?? ctx.theme.dividerColor;
    return pw.Padding(
      padding: pw.EdgeInsets.symmetric(vertical: block.marginVertical),
      child: block.doubleLine
          ? pw.Column(
              mainAxisSize: pw.MainAxisSize.min,
              children: <pw.Widget>[
                pw.Container(height: block.thickness * 1.8, color: color),
                pw.SizedBox(height: 1.5),
                pw.Container(height: block.thickness, color: color),
              ],
            )
          : pw.Container(height: block.thickness, color: color),
    );
  }

  static String? _pdfColorToHex(PdfColor? color) {
    if (color == null) return null;
    final int a = (color.alpha * 255).round().clamp(0, 255);
    final int r = (color.red * 255).round().clamp(0, 255);
    final int g = (color.green * 255).round().clamp(0, 255);
    final int b = (color.blue * 255).round().clamp(0, 255);
    return '#${a.toRadixString(16).padLeft(2, '0')}'
        '${r.toRadixString(16).padLeft(2, '0')}'
        '${g.toRadixString(16).padLeft(2, '0')}'
        '${b.toRadixString(16).padLeft(2, '0')}';
  }
}
