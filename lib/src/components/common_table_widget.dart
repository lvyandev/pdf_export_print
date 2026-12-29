import 'dart:math' as math;

import 'package:pdf/widgets.dart' as pw;
import 'package:pdf_export_print/src/components/cell_renderer.dart';
import 'package:pdf_export_print/src/configs/common_table_config.dart';
import 'package:pdf_export_print/src/core/core.dart';
import 'package:pdf_export_print/src/data/table_field.dart';
import 'package:pdf_export_print/src/themes/themes.dart';

/// 通用表格组件
class CommonTableWidget {
  final CommonTableConfig _config;

  const CommonTableWidget({required CommonTableConfig config})
    : _config = config;

  /// 构建表格（支持TableField）
  Future<pw.Widget> buildTableWithFields(
    List<String> headers,
    List<List<TableField>> rows,
    PDFContext context, {
    List<double>? columnWidths,
  }) async {
    // 处理表头排序（基于 TableField 的 sort 属性，保留全部表头）
    final sortedData = _sortTableDataWithFields(headers, rows);
    final List<String> sortedHeaders = sortedData['headers'] as List<String>;
    final List<List<TableField>> sortedRows =
        sortedData['rows'] as List<List<TableField>>;

    if (sortedHeaders.isEmpty) {
      return pw.SizedBox();
    }

    // 如果没有提供列宽，从 TableField 中提取
    final effectiveColumnWidths =
        columnWidths ?? _extractColumnWidthsFromFields(sortedRows);

    // 预先计算归一化后的列宽占比，确保图片等单元格严格受限于所在列宽
    final List<double> columnFractions = _resolveNormalizedColumnFractions(
      sortedHeaders.length,
      effectiveColumnWidths,
    );

    // 复用构建期共享的图片加载器；独立调用时创建作用域加载器并在结束时关闭
    final bool ownsLoader = context.imageLoader == null;
    final PDFImageLoader effectiveLoader =
        context.imageLoader ?? PDFImageLoader();
    final PDFContext effectiveContext = ownsLoader
        ? context.copyWith(imageLoader: effectiveLoader)
        : context;

    try {
      // 有界并发预拉取并去重缓存表格内所有图片 URL，避免多行重复或失效链接串行超时
      final List<String> imageUrls = _collectImageUrls(
        sortedRows,
        sortedHeaders.length,
      );
      if (imageUrls.isNotEmpty) {
        await effectiveLoader.prefetch(imageUrls);
      }

      // 构建表格行（异步）
      final List<pw.TableRow> tableRows = <pw.TableRow>[];

      // 添加表头行（跨页重复表头）
      tableRows.add(_buildHeaderRow(sortedHeaders, effectiveContext));

      // 添加数据行（异步处理）
      for (final row in sortedRows) {
        final tableRow = await _buildDataRowWithFields(
          row,
          sortedHeaders.length,
          columnFractions,
          effectiveContext,
        );
        tableRows.add(tableRow);
      }

      return pw.Table(
        columnWidths: _buildColumnWidths(
          sortedHeaders.length,
          effectiveColumnWidths,
        ),
        border: _config.showBorder ? _createTableBorder(effectiveContext) : null,
        defaultVerticalAlignment: _config.cellVerticalAlignment,
        children: tableRows,
      );
    } finally {
      if (ownsLoader) {
        effectiveLoader.dispose();
      }
    }
  }

  /// 收集表格所有图片单元格的 URL
  List<String> _collectImageUrls(
    List<List<TableField>> rows,
    int expectedColumns,
  ) {
    final List<String> urls = <String>[];
    for (final List<TableField> row in rows) {
      final int limit = math.min(row.length, expectedColumns);
      for (int i = 0; i < limit; i++) {
        final CellContent content = row[i].effectiveContent;
        if (content is ImageContent && content.imageUrl.trim().isNotEmpty) {
          urls.add(content.imageUrl);
        }
      }
    }
    return urls;
  }

  /// 构建列宽配置
  Map<int, pw.TableColumnWidth> _buildColumnWidths(
    int columnCount,
    List<double>? widths,
  ) {
    if (widths != null && widths.length == columnCount) {
      return {
        for (int i = 0; i < columnCount; i++)
          i: pw.FlexColumnWidth(_sanitizeColumnWeight(widths[i])),
      };
    }

    // 使用默认列宽配置
    if (_config.defaultColumnWidths != null &&
        _config.defaultColumnWidths!.length == columnCount) {
      return {
        for (int i = 0; i < columnCount; i++)
          i: pw.FlexColumnWidth(
            _sanitizeColumnWeight(_config.defaultColumnWidths![i]),
          ),
      };
    }

    // 如果都不匹配，使用等宽
    return {
      for (int i = 0; i < columnCount; i++) i: const pw.FlexColumnWidth(1),
    };
  }

  /// 解析并归一化各列占总可用宽度的比例（总和为 1.0）
  List<double> _resolveNormalizedColumnFractions(
    int columnCount,
    List<double>? widths,
  ) {
    if (columnCount <= 0) {
      return const <double>[];
    }

    final List<double> rawWeights;
    if (widths != null && widths.length == columnCount) {
      rawWeights = widths.map(_sanitizeColumnWeight).toList();
    } else if (_config.defaultColumnWidths != null &&
        _config.defaultColumnWidths!.length == columnCount) {
      rawWeights = _config.defaultColumnWidths!
          .map(_sanitizeColumnWeight)
          .toList();
    } else {
      rawWeights = List<double>.filled(columnCount, 1.0);
    }

    final double totalWeight = rawWeights.fold<double>(
      0.0,
      (double sum, double w) => sum + w,
    );
    if (totalWeight <= 0) {
      return List<double>.filled(columnCount, 1.0 / columnCount);
    }
    return rawWeights.map((double w) => w / totalWeight).toList();
  }

  double _sanitizeColumnWeight(double weight) {
    if (!weight.isFinite || weight <= 0) {
      return 1.0;
    }
    return weight;
  }

  /// 创建表格边框
  pw.TableBorder _createTableBorder(PDFContext context) {
    return pw.TableBorder.all(
      color: _config.borderColor ?? context.theme.borderColor,
      width: _config.borderWidth ?? context.theme.borderWidth,
    );
  }

  /// 构建表头行（支持多页跨页重复显示）
  pw.TableRow _buildHeaderRow(List<String> headers, PDFContext context) {
    return pw.TableRow(
      repeat: _config.repeatHeader,
      decoration: _config.headerBackgroundColor != null
          ? pw.BoxDecoration(color: _config.headerBackgroundColor)
          : null,
      children: headers
          .map((header) => _buildHeaderCell(header, context))
          .toList(),
    );
  }

  /// 构建表头单元格
  pw.Widget _buildHeaderCell(String header, PDFContext context) {
    return pw.Container(
      padding: _config.cellPadding,
      height: _config.headerHeight, // null时自适应高度
      alignment: _config.headerAlignment,
      child: pw.Text(
        header,
        style: pw.TextStyle(
          fontWeight: pw.FontWeight.bold,
          fontSize: _config.headerFontSize ?? context.theme.defaultFontSize,
          color: _config.headerColor ?? context.theme.primaryColor,
          font: context.theme.boldFont ?? DefaultTheme.getFontByWeight(700),
        ),
      ),
    );
  }

  /// 构建数据行（支持TableField）
  Future<pw.TableRow> _buildDataRowWithFields(
    List<TableField> row,
    int expectedColumns,
    List<double> columnFractions,
    PDFContext context,
  ) async {
    // 确保行数据长度与列数匹配
    final List<TableField> paddedRow = List<TableField>.from(row);
    while (paddedRow.length < expectedColumns) {
      paddedRow.add(TableField(label: '', value: ''));
    }
    if (paddedRow.length > expectedColumns) {
      paddedRow.removeRange(expectedColumns, paddedRow.length);
    }

    // 异步构建单元格
    final List<pw.Widget> cells = <pw.Widget>[];
    for (int i = 0; i < paddedRow.length; i++) {
      final double columnFraction = i < columnFractions.length
          ? columnFractions[i]
          : (1.0 / expectedColumns);
      final cell = await _buildDataCellWithField(
        paddedRow[i],
        columnFraction,
        context,
      );
      cells.add(cell);
    }

    return pw.TableRow(children: cells);
  }

  /// 构建数据单元格
  pw.Widget _buildDataCell(String cell, PDFContext context) {
    return pw.Container(
      padding: _config.cellPadding,
      alignment: _config.dataAlignment,
      child: pw.Text(
        cell,
        style: pw.TextStyle(
          fontSize: _config.dataFontSize ?? context.theme.defaultFontSize,
          color: _config.dataColor ?? context.theme.primaryColor,
          font: context.theme.defaultFont ?? DefaultTheme.getFontByWeight(400),
        ),
      ),
    );
  }

  /// 构建数据单元格（支持TableField）
  Future<pw.Widget> _buildDataCellWithField(
    TableField field,
    double columnFraction,
    PDFContext context,
  ) async {
    final content = field.effectiveContent;
    final renderer = CellRendererFactory.getRenderer(content.type);

    if (renderer == null) {
      // 降级到文本显示
      return _buildDataCell(content.displayText, context);
    }

    final renderContext = CellRenderContext(
      availableWidth: _calculateColumnWidth(columnFraction, context),
      maxHeight: _getMaxCellHeight(context),
      pdfContext: context,
      config: _config,
    );

    return await renderer.render(content, renderContext);
  }

  /// 根据归一化后的有效列宽占比计算列宽（避免多列表格被默认 33% 撑破）
  double _calculateColumnWidth(double columnFraction, PDFContext context) {
    final double safeAvailableWidth = math.max(1.0, context.availableWidth);
    final double safeFraction = columnFraction.isFinite && columnFraction > 0
        ? columnFraction.clamp(0.0, 1.0)
        : 1.0;
    return math.max(1.0, safeAvailableWidth * safeFraction);
  }

  /// 获取最大单元格高度
  double _getMaxCellHeight(PDFContext context) {
    return _config.rowHeight ?? 50.0;
  }

  /// 从 TableField 中提取显式列宽配置；若均未设置，返回 null 让 defaultColumnWidths 生效
  List<double>? _extractColumnWidthsFromFields(List<List<TableField>> rows) {
    if (rows.isEmpty) return null;

    final firstRow = rows.first;
    final bool hasExplicitWidths = firstRow.any(
      (field) => field.widthPercent != null,
    );
    if (!hasExplicitWidths) return null;

    final List<double> widths = <double>[];
    for (final field in firstRow) {
      widths.add(field.getEffectiveWidthPercent());
    }

    // 确保总宽度为1.0
    final totalWidth = widths.fold<double>(
      0.0,
      (double sum, double width) => sum + width,
    );
    if (totalWidth > 0) {
      for (int i = 0; i < widths.length; i++) {
        widths[i] = widths[i] / totalWidth;
      }
    }

    return widths;
  }

  /// 对表格数据进行稳定排序（保留超出 firstRow 长度的全部表头与列索引）
  Map<String, dynamic> _sortTableDataWithFields(
    List<String> headers,
    List<List<TableField>> rows,
  ) {
    if (rows.isEmpty || headers.isEmpty) {
      return {'headers': headers, 'rows': rows};
    }

    final firstRow = rows.first;
    final List<({int originalIndex, String header, int? sort})> headerEntries =
        <({int originalIndex, String header, int? sort})>[];

    for (int i = 0; i < headers.length; i++) {
      final int? sort = i < firstRow.length ? firstRow[i].sort : null;
      headerEntries.add((originalIndex: i, header: headers[i], sort: sort));
    }

    // 按 sort 值升序排列，null 值排在最后，同值按原列序稳定保留
    headerEntries.sort((a, b) {
      if (a.sort == null && b.sort == null) {
        return a.originalIndex.compareTo(b.originalIndex);
      }
      if (a.sort == null) return 1;
      if (b.sort == null) return -1;
      final int cmp = a.sort!.compareTo(b.sort!);
      return cmp != 0 ? cmp : a.originalIndex.compareTo(b.originalIndex);
    });

    final List<int> newColumnOrder = headerEntries
        .map((entry) => entry.originalIndex)
        .toList();
    final List<String> sortedHeaders = headerEntries
        .map((entry) => entry.header)
        .toList();

    // 重新排列数据行
    final List<List<TableField>> sortedRows = rows.map((row) {
      final List<TableField> sortedRow = <TableField>[];
      for (final columnIndex in newColumnOrder) {
        if (columnIndex < row.length) {
          sortedRow.add(row[columnIndex]);
        } else {
          sortedRow.add(TableField(label: '', value: '', sort: null));
        }
      }
      return sortedRow;
    }).toList();

    return {'headers': sortedHeaders, 'rows': sortedRows};
  }
}
