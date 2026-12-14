import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:pdf_export_print/pdf_export_print.dart';

class _ManualModule extends PDFModule {
  _ManualModule(this.moduleDescriptor) : super(FooterConfig.defaultConfig());

  final ModuleDescriptor moduleDescriptor;

  @override
  bool canRender(ModuleDescriptor descriptor) => true;

  @override
  ModuleDescriptor get descriptor => moduleDescriptor;

  @override
  Future<List<pw.Widget>> render(
    ModuleDescriptor descriptor,
    PDFContext context,
  ) async => <pw.Widget>[pw.Text('custom-module')];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('模型解析兼容 JSON int 数值作为 double/int 字段', () {
    final MainTableData mainTable = MainTableData.fromMap(<String, dynamic>{
      'fieldsPerRow': 2,
      'fields': <Map<String, dynamic>>[
        <String, dynamic>{
          'label': '编码',
          'value': '001',
          'widthPercent': 1,
          'sort': 1,
        },
      ],
    });
    expect(mainTable.fields.single.widthPercent, 1.0);

    final LogoData logo = LogoData.fromMap(<String, dynamic>{
      'logoUrl': 'https://example.com/logo.png',
      'width': 120,
      'height': 40,
    });
    expect(logo.width, 120.0);
    expect(logo.height, 40.0);

    final SubTableData subTable = SubTableData.forSubTable(
      rows: <Map<String, dynamic>>[
        <String, dynamic>{
          '图片': <String, dynamic>{
            'imageUrl': 'https://example.com/a.png',
            'maxHeight': 80,
            'widthPercent': 1,
          },
        },
      ],
    );
    final ImageContent img =
        subTable.tableRows.single.single.content! as ImageContent;
    expect(img.maxHeight, 80.0);
    expect(subTable.tableRows.single.single.widthPercent, 1.0);
  });

  test('CustomTableLayout 窄宽度不触发除零且不重复扣减边距', () async {
    final PDFContext ctx = PDFContext(
      availableWidth: 120,
      availableHeight: 500,
      currentPage: 1,
      theme: DefaultTheme(),
      margins: const pw.EdgeInsets.all(80),
    );
    final CustomTableLayout layout = CustomTableLayout(
      config: CustomTableConfig(),
    );
    final pw.Widget table = layout.buildTable(<TableField>[
      TableField(label: '项目名称', value: '超长文本测试内容ABCDEFGHIJK', widthPercent: 0.1),
      TableField(label: '状态', value: '正常'),
    ], ctx, true);

    final pw.Document doc = pw.Document()
      ..addPage(pw.Page(build: (_) => table));
    final Uint8List pdfBytes = await doc.save();
    expect(pdfBytes, isNotEmpty);
  });

  test('CommonTableWidget 排序保留重复表头列并使用 defaultColumnWidths', () async {
    final PDFContext ctx = PDFContext(
      availableWidth: 400,
      availableHeight: 500,
      currentPage: 1,
      theme: DefaultTheme(),
      margins: pw.EdgeInsets.zero,
    );
    final CommonTableWidget widget = CommonTableWidget(
      config: CommonTableConfig(defaultColumnWidths: <double>[0.3, 0.7]),
    );
    final pw.Widget built = await widget.buildTableWithFields(
      <String>['名称', '名称'],
      <List<TableField>>[
        <TableField>[
          TableField(label: '名称', value: '第二列值', sort: 2),
          TableField(label: '名称', value: '第一列值', sort: 1),
        ],
      ],
      ctx,
    );

    final pw.Table table = built as pw.Table;
    expect(table.columnWidths, hasLength(2));
    expect((table.columnWidths![0]! as pw.FlexColumnWidth).flex, 0.3);
    expect((table.columnWidths![1]! as pw.FlexColumnWidth).flex, 0.7);
    final pw.Document doc = pw.Document()
      ..addPage(pw.Page(build: (_) => table));
    expect(await doc.save(), isNotEmpty);
  });

  test('PDFPrintBuilder 多次 build 不重复累加模块且保留手动 addModule', () async {
    final PDFPrintBuilder builder = PDFPrintBuilder()
      ..withConfig(PDFConfig.defaultConfig())
      ..withDataAdapter(TypeSafeDataAdapter())
      ..addModule(_ManualModule(ModuleDescriptor(ModuleType.footer, 'manual_1', const <String, dynamic>{})));

    final pw.Document doc1 = await builder.build();
    final int countAfterFirst = builder.getModules().length;
    final pw.Document doc2 = await builder.build();
    expect(builder.getModules().length, countAfterFirst);
    expect(builder.hasModule('manual_1'), isTrue);
    expect(await doc1.save(), isNotEmpty);
    expect(await doc2.save(), isNotEmpty);
  });

  test('ImageCellRenderer 无图降级占位不抛出异常', () async {
    final PDFContext ctx = PDFContext(
      availableWidth: 200,
      availableHeight: 200,
      currentPage: 1,
      theme: DefaultTheme(),
      margins: pw.EdgeInsets.zero,
    );
    final pw.Widget placeholder = await ImageCellRenderer().render(
      ImageContent(imageUrl: '', altText: '无图', maxHeight: 40),
      CellRenderContext(
        availableWidth: 100,
        maxHeight: 50,
        pdfContext: ctx,
        config: CommonTableConfig(),
      ),
    );
    final pw.Document doc = pw.Document()
      ..addPage(pw.Page(pageFormat: PdfPageFormat.a4, build: (_) => placeholder));
    expect(await doc.save(), isNotEmpty);
  });
}
