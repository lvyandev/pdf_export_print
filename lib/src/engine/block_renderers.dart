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

part 'block_renderers_table.dart';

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
    pw.Context? measureContext,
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
        measureContext: measureContext,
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

  static double _resolveMaxKeepBlockHeight(PrintRenderContext ctx) {
    final double availH = ctx.pageSetup.toPdfPageFormat().availableHeight;
    return math.min(availH - 84.0, availH * 0.78).clamp(120.0, 1200.0);
  }

  static double _resolveMaxSingleBandHeight(PrintRenderContext ctx) {
    final double availH = ctx.pageSetup.toPdfPageFormat().availableHeight;
    return (availH - 96.0).clamp(120.0, 1200.0);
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
    pw.Context? measureContext,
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
          measureContext: measureContext,
        );
      case PrintTableBlock():
        return _renderTable(
          block,
          ctx,
          allowPageSplit: allowPageSplit,
          depth: depth,
          measureContext: measureContext,
        );
      case PrintApprovalBlock():
        return _renderApproval(
          block,
          ctx,
          allowPageSplit: allowPageSplit,
          depth: depth,
          measureContext: measureContext,
        );
      case PrintGalleryBlock():
        return _renderGallery(
          block,
          ctx,
          depth: depth,
          measureContext: measureContext,
        );
      case PrintFooterBlock():
        return <pw.Widget>[
          _renderFooter(
            block,
            ctx,
            allowPageSplit: allowPageSplit,
            depth: depth,
            measureContext: measureContext,
          ),
        ];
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
            measureContext: allowPageSplit ? measureContext : null,
            maxBandHeight: allowPageSplit && measureContext != null
                ? _resolveMaxSingleBandHeight(ctx)
                : null,
          ),
        ];
      case PrintRichHtmlBlock():
        return renderBlocks(
          block.blocks,
          ctx,
          allowPageSplit: allowPageSplit,
          depth: depth + 1,
          measureContext: measureContext,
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
    pw.Context? measureContext,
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
    final double contentWidth = ctx.pageSetup.toPdfPageFormat().availableWidth;
    final double maxKeepBlockHeight = _resolveMaxKeepBlockHeight(ctx);
    final double maxSingleBandHeight = _resolveMaxSingleBandHeight(ctx);
    final int maxKeepGridRows = availH < 460 ? 3 : 6;
    final bool hasMediaCell = visibleItems.any(
      (PrintGridItem item) =>
          item.value is PrintImageCell ||
          item.value is PrintSignatureCell ||
          item.value is PrintBarcodeCell,
    );
    final bool hasTitle =
        block.showTitle && block.title != null && block.title!.trim().isNotEmpty;

    pw.Widget buildGridWidget({required bool split}) {
      return SpanGridRenderer.render(
        block: spanBlock,
        renderContext: ctx,
        nestedBlocksBuilder: (List<PrintBlock> nested, bool nestedSplit) =>
            renderBlocks(
              nested,
              ctx,
              allowPageSplit: nestedSplit,
              depth: depth + 1,
            ),
        allowPageSplit: split,
        defaultFontSize: ctx.theme.baseFontSize,
        drawVerticalLines: ctx.theme.gridVerticalLines,
        drawHorizontalLines: ctx.theme.gridHorizontalLines,
        drawOuterBorder: ctx.theme.gridOuterBorder,
        depth: depth,
        measureContext: split ? measureContext : null,
        maxBandHeight: split && measureContext != null
            ? maxSingleBandHeight
            : null,
      );
    }

    bool keepGridTogether =
        !allowPageSplit || (!hasMediaCell && gridRows.length <= maxKeepGridRows);
    pw.Widget? measuredKeepContent;
    if (allowPageSplit && keepGridTogether && measureContext != null) {
      final pw.Widget unsplitGrid = buildGridWidget(split: false);
      final pw.Widget candidate = hasTitle
          ? pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              mainAxisSize: pw.MainAxisSize.min,
              children: <pw.Widget>[
                _renderSection(
                  PrintSectionBlock(
                    id: '${block.id}_title',
                    title: block.title!,
                  ),
                  ctx,
                ),
                pw.SizedBox(height: 4),
                unsplitGrid,
              ],
            )
          : unsplitGrid;
      final double measuredH = SpanGridRenderer.measureWidgetHeight(
        candidate,
        measureContext,
        contentWidth,
      );
      if (measuredH > maxKeepBlockHeight) {
        keepGridTogether = false;
      } else {
        measuredKeepContent = candidate;
      }
    }

    if (keepGridTogether && hasTitle) {
      return <pw.Widget>[
        _KeepTogether(
          child:
              measuredKeepContent ??
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                mainAxisSize: pw.MainAxisSize.min,
                children: <pw.Widget>[
                  _renderSection(
                    PrintSectionBlock(
                      id: '${block.id}_title',
                      title: block.title!,
                    ),
                    ctx,
                  ),
                  pw.SizedBox(height: 4),
                  buildGridWidget(split: false),
                ],
              ),
        ),
      ];
    }

    if (keepGridTogether) {
      return <pw.Widget>[measuredKeepContent ?? buildGridWidget(split: false)];
    }

    final pw.Widget gridWidget = buildGridWidget(split: true);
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
    pw.Context? measureContext,
  }) =>
      _TableBlockRenderer._renderTable(
        block,
        ctx,
        allowPageSplit: allowPageSplit,
        depth: depth,
        measureContext: measureContext,
      );

  /// 使用定点 `BigInt`（精度 `10^6`）计算子表合计，彻底消除 IEEE-754 浮点舍入误差（如 `0.1 + 0.2 == 0.30`）。
  static String computeFixedPointSummary(
    PrintTableColumn col,
    List<PrintTableRow> rows,
  ) =>
      _TableBlockRenderer.computeFixedPointSummary(col, rows);

  static List<pw.Widget> _renderApproval(
    PrintApprovalBlock block,
    PrintRenderContext ctx, {
    required bool allowPageSplit,
    int depth = 0,
    pw.Context? measureContext,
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
      measureContext: measureContext,
    );
  }

  static List<pw.Widget> _renderGallery(
    PrintGalleryBlock block,
    PrintRenderContext ctx, {
    int depth = 0,
    pw.Context? measureContext,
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
          measureContext: measureContext,
          maxBandHeight: measureContext != null
              ? _resolveMaxSingleBandHeight(ctx)
              : null,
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
    bool allowPageSplit = true,
    int depth = 0,
    pw.Context? measureContext,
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

    final double contentWidth = ctx.pageSetup.toPdfPageFormat().availableWidth;
    final double maxKeepBlockHeight = _resolveMaxKeepBlockHeight(ctx);
    final double maxSingleBandHeight = _resolveMaxSingleBandHeight(ctx);

    pw.Widget buildFooterGrid({required bool split}) {
      return SpanGridRenderer.render(
        block: PrintSpanGridBlock(
          id: '${block.id}_grid',
          columnWeights: List<double>.filled(totalCols, 1.0),
          rows: rows,
          showBorder: block.showBorder && !block.outerBorderOnly,
          repeatHeader: false,
        ),
        renderContext: ctx,
        nestedBlocksBuilder: (List<PrintBlock> nested, bool nestedSplit) =>
            renderBlocks(
              nested,
              ctx,
              allowPageSplit: nestedSplit,
              depth: depth + 1,
            ),
        allowPageSplit: split,
        defaultFontSize: ctx.theme.footerFontSize,
        depth: depth,
        measureContext: split ? measureContext : null,
        maxBandHeight: split && measureContext != null
            ? maxSingleBandHeight
            : null,
      );
    }

    bool splitFooter = false;
    if (allowPageSplit && rows.isNotEmpty && measureContext != null) {
      final pw.Widget unsplitGrid = buildFooterGrid(split: false);
      final double measuredH = SpanGridRenderer.measureWidgetHeight(
        unsplitGrid,
        measureContext,
        contentWidth,
      );
      if (measuredH > maxKeepBlockHeight) {
        splitFooter = true;
      }
    }

    final pw.Widget content = pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      mainAxisSize: pw.MainAxisSize.min,
      children: <pw.Widget>[
        if (rows.isNotEmpty) buildFooterGrid(split: splitFooter),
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

    if (block.showBorder && block.outerBorderOnly && !splitFooter) {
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
