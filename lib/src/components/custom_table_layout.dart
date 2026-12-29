import 'dart:math' as math;

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:pdf_export_print/src/configs/configs.dart';
import 'package:pdf_export_print/src/core/core.dart';
import 'package:pdf_export_print/src/data/data.dart';
import 'package:pdf_export_print/src/themes/themes.dart';

/// 自定义表格布局组件
/// 支持跨列布局、自动分页与固有行高自适应
class CustomTableLayout {
  static const double _widthEpsilon = 1e-6;

  final CustomTableConfig config;

  CustomTableLayout({required this.config});

  /// 构建自定义表格（返回支持跨页拆分的 [pw.Table]，同时兼容单页与 [pw.MultiPage]）
  pw.Widget buildTable(
    List<TableField> fields,
    PDFContext context,
    bool showBorder,
  ) {
    if (fields.isEmpty) {
      return pw.SizedBox();
    }

    final List<List<TableField>> rowGroups = _groupFieldsIntoRows(
      _sortFields(fields),
    );
    final PdfColor borderColor = config.borderColor ?? context.theme.borderColor;
    final double borderWidth = config.borderWidth ?? context.theme.borderWidth;
    final pw.BorderSide borderSide = pw.BorderSide(
      color: borderColor,
      width: borderWidth,
    );

    final pw.TableBorder? outerBorder = (showBorder || config.showInnerBorder)
        ? pw.TableBorder(
            top: showBorder ? borderSide : pw.BorderSide.none,
            bottom: showBorder ? borderSide : pw.BorderSide.none,
            left: showBorder ? borderSide : pw.BorderSide.none,
            right: showBorder ? borderSide : pw.BorderSide.none,
            horizontalInside: config.showInnerBorder
                ? borderSide
                : pw.BorderSide.none,
          )
        : null;

    final List<pw.TableRow> outerRows = rowGroups
        .map(
          (List<TableField> rowFields) => pw.TableRow(
            children: <pw.Widget>[
              _buildRowTable(
                rowFields,
                context,
                border: config.showInnerBorder
                    ? pw.TableBorder(verticalInside: borderSide)
                    : null,
              ),
            ],
          ),
        )
        .toList();

    return pw.Table(
      columnWidths: const <int, pw.TableColumnWidth>{
        0: pw.FlexColumnWidth(1.0),
      },
      border: outerBorder,
      children: outerRows,
    );
  }

  /// 按行构建可独立分页的组件列表（便于直接注入 [pw.MultiPage]）
  List<pw.Widget> buildTableWidgets(
    List<TableField> fields,
    PDFContext context,
    bool showBorder,
  ) {
    if (fields.isEmpty) {
      return const <pw.Widget>[];
    }

    final List<List<TableField>> rowGroups = _groupFieldsIntoRows(
      _sortFields(fields),
    );
    final PdfColor borderColor = config.borderColor ?? context.theme.borderColor;
    final double borderWidth = config.borderWidth ?? context.theme.borderWidth;
    final pw.BorderSide borderSide = pw.BorderSide(
      color: borderColor,
      width: borderWidth,
    );

    final List<pw.Widget> rowWidgets = <pw.Widget>[];
    for (int i = 0; i < rowGroups.length; i++) {
      final bool isFirstRow = i == 0;
      final bool isLastRow = i == rowGroups.length - 1;
      final pw.TableBorder? rowBorder = (showBorder || config.showInnerBorder)
          ? pw.TableBorder(
              top: (showBorder && isFirstRow) ? borderSide : pw.BorderSide.none,
              bottom: (showBorder && isLastRow)
                  ? borderSide
                  : ((config.showInnerBorder && !isLastRow)
                        ? borderSide
                        : pw.BorderSide.none),
              left: showBorder ? borderSide : pw.BorderSide.none,
              right: showBorder ? borderSide : pw.BorderSide.none,
              verticalInside: config.showInnerBorder
                  ? borderSide
                  : pw.BorderSide.none,
            )
          : null;

      rowWidgets.add(_buildRowTable(rowGroups[i], context, border: rowBorder));
    }

    return rowWidgets;
  }

  /// 稳定按 sort 值升序排列（null 值排在最后，同值严格保持原始顺序）
  List<TableField> _sortFields(List<TableField> fields) {
    final List<({int index, TableField field})> indexed =
        <({int index, TableField field})>[
          for (int i = 0; i < fields.length; i++) (index: i, field: fields[i]),
        ];

    indexed.sort((a, b) {
      final int? sortA = a.field.sort;
      final int? sortB = b.field.sort;
      if (sortA == null && sortB == null) {
        return a.index.compareTo(b.index);
      }
      if (sortA == null) return 1;
      if (sortB == null) return -1;
      final int cmp = sortA.compareTo(sortB);
      return cmp != 0 ? cmp : a.index.compareTo(b.index);
    });

    return indexed.map((entry) => entry.field).toList();
  }

  /// 获取规范化后的每行最大列数
  int get _effectiveMaxColumnsPerRow => config.maxColumnsPerRow.clamp(1, 12);

  /// 获取规范化后的标题:内容总份数比（标题占 1 份，内容占 ratio - 1 份）
  double get _effectiveLabelContentRatio {
    final double ratio = config.labelContentRatio;
    if (!ratio.isFinite || ratio <= 1.0) {
      return 3.0;
    }
    return ratio.clamp(1.2, 10.0);
  }

  /// 解析单个字段的有效宽度占比（未指定 widthPercent 时按 1 / maxColumnsPerRow 均分）
  double _resolveFieldWidth(TableField field, double defaultSlotWidth) {
    final double? configured = field.widthPercent;
    if (configured == null || !configured.isFinite) {
      return defaultSlotWidth;
    }
    final double clamped = configured.clamp(0.0, 1.0);
    return clamped > 0.0 ? clamped : defaultSlotWidth;
  }

  /// 智能分组字段到行
  List<List<TableField>> _groupFieldsIntoRows(List<TableField> fields) {
    final List<List<TableField>> rows = <List<TableField>>[];
    List<TableField> currentRow = <TableField>[];
    double currentRowSpan = 0.0;
    int currentFieldCount = 0;

    final int maxFieldsPerRow = _effectiveMaxColumnsPerRow;
    final double defaultSlotWidth = 1.0 / maxFieldsPerRow;

    for (final TableField field in fields) {
      final double fieldWidth = _resolveFieldWidth(field, defaultSlotWidth);

      final bool rowFullByWidth =
          currentRowSpan + fieldWidth > 1.0 + _widthEpsilon;
      final bool rowFullByCount = currentFieldCount >= maxFieldsPerRow;

      if ((rowFullByWidth || rowFullByCount) && currentRow.isNotEmpty) {
        rows.add(currentRow);
        currentRow = <TableField>[];
        currentRowSpan = 0.0;
        currentFieldCount = 0;
      }

      currentRow.add(field);
      currentRowSpan += fieldWidth;
      currentFieldCount++;

      if (currentRowSpan >= 1.0 - _widthEpsilon ||
          currentFieldCount >= maxFieldsPerRow) {
        rows.add(currentRow);
        currentRow = <TableField>[];
        currentRowSpan = 0.0;
        currentFieldCount = 0;
      }
    }

    if (currentRow.isNotEmpty) {
      rows.add(currentRow);
    }

    return rows;
  }

  /// 将单行渲染为 1 行 [pw.Table]，利用 [pw.TableCellVerticalAlignment.full] 自动计算固有行高，
  /// 避免固定高度估算在多行换行、内边距及 CJK 全角字符下裁切文本；
  /// 同时仅通过 [pw.TableBorder.verticalInside] 绘制内部竖线，杜绝末列右边框重绘加粗。
  pw.Table _buildRowTable(
    List<TableField> fields,
    PDFContext context, {
    pw.TableBorder? border,
  }) {
    final int maxFieldsPerRow = _effectiveMaxColumnsPerRow;
    final double slotWidth = 1.0 / maxFieldsPerRow;
    final double ratio = _effectiveLabelContentRatio;

    final List<pw.Widget> cells = <pw.Widget>[];
    final Map<int, pw.TableColumnWidth> columnWidths =
        <int, pw.TableColumnWidth>{};

    double totalRowWidth = 0.0;
    int colIndex = 0;

    for (final TableField field in fields) {
      final double fieldWidth = _resolveFieldWidth(field, slotWidth);
      totalRowWidth += fieldWidth;

      // 遵循 labelContentRatio：单格字段严格按 1 : (ratio - 1) 划分，
      // 跨列字段保持标题列与网格首列对齐，窄字段保持正向安全比例。
      final double labelWidth = math.min(slotWidth, fieldWidth) / ratio;
      final double contentWidth = math.max(0.001, fieldWidth - labelWidth);

      columnWidths[colIndex++] = pw.FlexColumnWidth(labelWidth);
      cells.add(
        pw.Container(
          padding: config.cellPadding,
          alignment: pw.Alignment.topLeft,
          child: _buildLabelCell(field, context),
        ),
      );

      columnWidths[colIndex++] = pw.FlexColumnWidth(contentWidth);
      cells.add(
        pw.Container(
          padding: config.cellPadding,
          alignment: pw.Alignment.topLeft,
          child: _buildContentCell(field, context),
        ),
      );
    }

    // 不足整行宽度时补充尾部占位单元，使网格对齐且右侧不留缺口
    if (totalRowWidth < 1.0 - _widthEpsilon) {
      final double remainingWidth = 1.0 - totalRowWidth;
      columnWidths[colIndex++] = pw.FlexColumnWidth(remainingWidth);
      cells.add(pw.SizedBox());
    }

    return pw.Table(
      columnWidths: columnWidths,
      border: border,
      defaultVerticalAlignment: pw.TableCellVerticalAlignment.full,
      children: <pw.TableRow>[pw.TableRow(children: cells)],
    );
  }

  /// 构建标题单元格
  pw.Widget _buildLabelCell(TableField field, PDFContext context) {
    return pw.Text(
      field.label,
      style: pw.TextStyle(
        fontWeight: pw.FontWeight.bold,
        fontSize: config.labelFontSize ?? context.theme.defaultFontSize,
        color: config.labelColor ?? context.theme.primaryColor,
        font: context.theme.boldFont ?? DefaultTheme.getFontByWeight(700),
      ),
    );
  }

  /// 构建内容单元格
  pw.Widget _buildContentCell(TableField field, PDFContext context) {
    return pw.Text(
      field.value,
      style: pw.TextStyle(
        fontSize: config.contentFontSize ?? context.theme.defaultFontSize,
        color: config.contentColor ?? context.theme.primaryColor,
        font: context.theme.defaultFont ?? DefaultTheme.getFontByWeight(400),
      ),
    );
  }
}
