import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pdf_export_print/pdf_export_print.dart';
import 'package:pdf_export_print/pdf_widgets.dart' as pw;

/// 合法的 1x1 透明 PNG 字节流，用于离线测试图片渲染与缓存
final Uint8List _validPng1x1 = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
);

const String _validSvg =
    '<svg xmlns="http://www.w3.org/2000/svg" width="40" height="20" viewBox="0 0 40 20">'
    '<rect width="40" height="20" fill="#2F6BFF"/>'
    '</svg>';

class _CustomTitleFontTheme extends StyleTheme {
  _CustomTitleFontTheme(this._titleFont);

  final pw.Font _titleFont;

  @override
  PdfColor get primaryColor => PdfColors.black;

  @override
  PdfColor get titleColor => PdfColors.blue900;

  @override
  PdfColor get borderColor => PdfColors.grey;

  @override
  PdfColor get backgroundColor => PdfColors.white;

  @override
  pw.Font? get defaultFont => pw.Font.helvetica();

  @override
  pw.Font? get titleFont => _titleFont;

  @override
  pw.Font? get boldFont => pw.Font.helveticaBold();

  @override
  double get defaultFontSize => 11;

  @override
  double get titleFontSize => 18;

  @override
  double get borderWidth => 0.8;
}

class _ContextSpyModule extends PDFModule {
  _ContextSpyModule({
    required this.onRender,
    BaseModuleConfig? config,
    ModuleDescriptor? descriptor,
  }) : _descriptor =
           descriptor ??
           const ModuleDescriptor(ModuleType.footer, 'context_spy', null),
       super(config ?? FooterConfig.defaultConfig());

  final Future<List<pw.Widget>> Function(PDFContext context) onRender;
  final ModuleDescriptor _descriptor;

  @override
  ModuleDescriptor get descriptor => _descriptor;

  @override
  bool canRender(ModuleDescriptor descriptor) => true;

  @override
  Future<List<pw.Widget>> render(
    ModuleDescriptor descriptor,
    PDFContext context,
  ) => onRender(context);
}

class _CapturingCellRenderer implements CellRenderer {
  final List<CellRenderContext> capturedContexts = <CellRenderContext>[];

  @override
  Future<pw.Widget> render(
    CellContent content,
    CellRenderContext context,
  ) async {
    capturedContexts.add(context);
    return pw.Text(content.displayText);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    DefaultTheme.resetForTesting();
    DefaultTheme.registerChineseFont(400, pw.Font.helvetica());
    DefaultTheme.registerChineseFont(700, pw.Font.helveticaBold());
  });

  tearDown(DefaultTheme.resetForTesting);

  group('CustomTableLayout fixes', () {
    test('honors maxColumnsPerRow / fieldsPerRow (1, 2, 4, and clamped bounds)', () {
      final PDFContext ctx = PDFContext(
        availableWidth: 500,
        availableHeight: 700,
        currentPage: 1,
        theme: DefaultTheme(),
        margins: pw.EdgeInsets.zero,
      );
      final List<TableField> fields = List<TableField>.generate(
        8,
        (int i) => TableField(label: 'F$i', value: 'V$i'),
      );

      // maxColumnsPerRow = 4 -> 8 字段应分为 2 行，每行 4 字段（8 单元格）
      final CustomTableLayout fourCol = CustomTableLayout(
        config: CustomTableConfig(maxColumnsPerRow: 4),
      );
      final pw.Table table4 = fourCol.buildTable(fields, ctx, true) as pw.Table;
      expect(table4.children, hasLength(2));
      final pw.Table firstRowTable4 =
          table4.children.first.children.single as pw.Table;
      expect(firstRowTable4.children.single.children, hasLength(8));

      // maxColumnsPerRow = 2 -> 8 字段应分为 4 行，每行 2 字段（4 单元格）
      final CustomTableLayout twoCol = CustomTableLayout(
        config: CustomTableConfig(maxColumnsPerRow: 2),
      );
      final pw.Table table2 = twoCol.buildTable(fields, ctx, true) as pw.Table;
      expect(table2.children, hasLength(4));
      final pw.Table firstRowTable2 =
          table2.children.first.children.single as pw.Table;
      expect(firstRowTable2.children.single.children, hasLength(4));

      // 越界值应安全 clamp 至 [1, 12]
      final CustomTableLayout zeroCol = CustomTableLayout(
        config: CustomTableConfig(maxColumnsPerRow: 0),
      );
      final pw.Table table1 = zeroCol.buildTable(fields, ctx, true) as pw.Table;
      expect(table1.children, hasLength(8));

      // 通过 TypeSafeDataAdapter + MainTableConfig(fieldsPerRow: 4) 端到端生效
      final DataAdapterConfig adapterConfig = DataAdapterConfig(
        fieldLabelConfig: FieldLabelConfig.defaultConfig(),
        moduleConfigs: <ModuleType, AdapterModuleConfig>{
          ModuleType.mainTable: const AdapterModuleConfig(
            moduleType: ModuleType.mainTable,
            moduleConfig: MainTableConfig(fieldsPerRow: 4),
          ),
        },
      );
      final TypeSafeDataAdapter adapter = TypeSafeDataAdapter(
        config: adapterConfig,
      );
      final MainTableData adapted =
          adapter.adaptModuleData(
                ModuleDescriptor(
                  ModuleType.mainTable,
                  'main_table',
                  <String, dynamic>{for (int i = 0; i < 8; i++) 'k$i': 'v$i'},
                ),
              )!
              as MainTableData;
      // 未配置 widthPercent 时不应被硬编码为 0.33，才能支持 4 列均分
      expect(adapted.fields.every((TableField f) => f.widthPercent == null), isTrue);
    });

    test('honors labelContentRatio and eliminates doubled outer right border', () {
      final PDFContext ctx = PDFContext(
        availableWidth: 600,
        availableHeight: 700,
        currentPage: 1,
        theme: DefaultTheme(),
        margins: pw.EdgeInsets.zero,
      );
      final List<TableField> fields = <TableField>[
        TableField(label: 'A', value: 'Value A'),
        TableField(label: 'B', value: 'Value B'),
      ];

      // ratio = 2.0 (1:1) vs ratio = 4.0 (1:3)
      final pw.Table tableRatio2 =
          CustomTableLayout(
                config: CustomTableConfig(
                  maxColumnsPerRow: 2,
                  labelContentRatio: 2.0,
                ),
              ).buildTable(fields, ctx, true)
              as pw.Table;
      final pw.Table rowRatio2 =
          tableRatio2.children.first.children.single as pw.Table;
      final double label2 =
          (rowRatio2.columnWidths![0]! as pw.FlexColumnWidth).flex;
      final double content2 =
          (rowRatio2.columnWidths![1]! as pw.FlexColumnWidth).flex;
      expect(content2 / label2, closeTo(1.0, 1e-6));

      final pw.Table tableRatio4 =
          CustomTableLayout(
                config: CustomTableConfig(
                  maxColumnsPerRow: 2,
                  labelContentRatio: 4.0,
                ),
              ).buildTable(fields, ctx, true)
              as pw.Table;
      final pw.Table rowRatio4 =
          tableRatio4.children.first.children.single as pw.Table;
      final double label4 =
          (rowRatio4.columnWidths![0]! as pw.FlexColumnWidth).flex;
      final double content4 =
          (rowRatio4.columnWidths![1]! as pw.FlexColumnWidth).flex;
      expect(content4 / label4, closeTo(3.0, 1e-6));

      // 内层行表仅绘制 verticalInside，左右外框均为 none（由外层表统一绘制），杜绝末列双右边框
      expect(rowRatio4.border, isNotNull);
      expect(rowRatio4.border!.right, pw.BorderSide.none);
      expect(rowRatio4.border!.left, pw.BorderSide.none);
      expect(rowRatio4.border!.verticalInside, isNot(pw.BorderSide.none));
      expect(tableRatio4.border!.right, isNot(pw.BorderSide.none));
    });

    test('paginates multi-page CustomTableLayout with multi-line CJK text cleanly', () async {
      final File regularFile = File(
        'assets/fonts/AlibabaPuHuiTi-3-55-Regular.ttf',
      );
      final File boldFile = File('assets/fonts/AlibabaPuHuiTi-3-85-Bold.ttf');
      final Uint8List regularBytes = await regularFile.readAsBytes();
      final Uint8List boldBytes = await boldFile.readAsBytes();
      DefaultTheme.registerChineseFont(
        400,
        pw.Font.ttf(ByteData.sublistView(regularBytes)),
      );
      DefaultTheme.registerChineseFont(
        700,
        pw.Font.ttf(ByteData.sublistView(boldBytes)),
      );

      final Map<String, dynamic> manyFields = <String, dynamic>{
        for (int i = 0; i < 120; i++)
          'field_$i': '第$i行说明：\n全角标点（测试），包含多行换行文本内容与较长描述信息，验证固有行高不裁切且可跨页排版。',
      };

      final DataAdapterConfig defaults = DataAdapterConfig.defaultConfig();
      final DataAdapterConfig adapterConfig = DataAdapterConfig(
        fieldLabelConfig: FieldLabelConfig.defaultConfig(),
        moduleConfigs: defaults.moduleConfigs,
        moduleDescriptors: <ModuleDescriptor>{
          ModuleDescriptor(ModuleType.mainTable, 'main_table', manyFields),
        },
      );

      final pw.Document doc = await PDFPrintBuilder()
          .withConfig(
            PDFConfig.builder()
                .pageSize(PdfPageFormat.a4)
                .withOrientation(pw.PageOrientation.portrait)
                .build(),
          )
          .withDataAdapter(TypeSafeDataAdapter(config: adapterConfig))
          .build();

      final Uint8List bytes = await doc.save();
      expect(bytes, isNotEmpty);
      expect(doc.document.pdfPageList.pages.length, greaterThan(1));

      // 同时验证 buildTableWidgets 返回按行拆分的独立组件列表
      final PDFContext ctx = PDFContext(
        availableWidth: 500,
        availableHeight: 700,
        currentPage: 1,
        theme: DefaultTheme(),
        margins: pw.EdgeInsets.zero,
      );
      final List<pw.Widget> rowWidgets = CustomTableLayout(
        config: CustomTableConfig(maxColumnsPerRow: 2),
      ).buildTableWidgets(
        List<TableField>.generate(
          6,
          (int i) => TableField(label: 'L$i', value: 'Line1\nLine2\nLine3'),
        ),
        ctx,
        true,
      );
      expect(rowWidgets, hasLength(3));
    });
  });

  group('TypeSafeDataAdapter fixes', () {
    test('does not misclassify topic/epic/typical/imageRemark/photoCount/logoName as images', () {
      final TypeSafeDataAdapter adapter = TypeSafeDataAdapter();
      final SubTableData sub =
          adapter.adaptModuleData(
                const ModuleDescriptor(
                  ModuleType.subTable,
                  'notes',
                  <Map<String, dynamic>>[
                    <String, dynamic>{
                      'topic': 'Q4 Budget Review',
                      'epic': 'Core Platform Refactor',
                      'typical': 'Standard Workflow',
                      'imageRemark': 'Scan is blurry',
                      'photoCount': '5',
                      'logoName': 'JunnySoft',
                      'photo': 'No photo uploaded',
                      'topicLink': 'https://docs.example.com/topic/42',
                      'realImageUrl': 'https://cdn.example.com/a.png?v=1',
                      'avatar': 'https://api.example.com/file/download?id=9',
                      'inlineData':
                          'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
                      'localAsset': 'assets/images/seal.png',
                    },
                  ],
                ),
              )!
              as SubTableData;

      final List<TableField> row = sub.tableRows.single;
      // 前 8 列必须保持普通文本，绝不构造成 ImageContent
      for (int i = 0; i < 8; i++) {
        expect(
          row[i].content,
          isNull,
          reason: 'Column ${sub.headers[i]} should stay plain text',
        );
        expect(row[i].effectiveContent, isA<TextContent>());
      }
      expect(row[0].value, 'Q4 Budget Review');
      expect(row[1].value, 'Core Platform Refactor');
      expect(row[2].value, 'Standard Workflow');
      expect(row[3].value, 'Scan is blurry');
      expect(row[4].value, '5');
      expect(row[5].value, 'JunnySoft');
      expect(row[6].value, 'No photo uploaded');
      expect(row[7].value, 'https://docs.example.com/topic/42');

      // 后 4 列应正确识别为 ImageContent
      for (int i = 8; i < 12; i++) {
        expect(
          row[i].content,
          isA<ImageContent>(),
          reason: 'Column ${sub.headers[i]} should be ImageContent',
        );
      }
    });

    test('preserves descriptor.moduleId in logo, title, and footer adapters', () {
      final TypeSafeDataAdapter adapter = TypeSafeDataAdapter();

      final LogoData logo =
          adapter.adaptModuleData(
                const ModuleDescriptor(
                  ModuleType.logo,
                  'header_brand_logo',
                  'https://example.com/brand.png',
                ),
              )!
              as LogoData;
      expect(logo.moduleId, 'header_brand_logo');

      final TitleData title =
          adapter.adaptModuleData(
                const ModuleDescriptor(
                  ModuleType.title,
                  'document_header_title',
                  <String>['Report Title'],
                ),
              )!
              as TitleData;
      expect(title.moduleId, 'document_header_title');

      final MainTableData footer =
          adapter.adaptModuleData(
                const ModuleDescriptor(
                  ModuleType.footer,
                  'custom_signoff_footer',
                  <String, dynamic>{'signedBy': 'Alice'},
                ),
              )!
              as MainTableData;
      expect(footer.moduleId, 'custom_signoff_footer');
    });

    test('throws ArgumentError on non-Map rows at any index in subTable data', () {
      final TypeSafeDataAdapter adapter = TypeSafeDataAdapter();

      expect(
        () => adapter.adaptModuleData(
          const ModuleDescriptor(
            ModuleType.subTable,
            'bad_sub',
            <dynamic>[
              <String, dynamic>{'name': 'valid'},
              'not-a-map',
            ],
          ),
        ),
        throwsArgumentError,
      );

      expect(
        () => adapter.adaptModuleData(
          const ModuleDescriptor(
            ModuleType.subTable,
            'bad_sub_null',
            <dynamic>[
              <String, dynamic>{'name': 'valid'},
              null,
            ],
          ),
        ),
        throwsArgumentError,
      );
    });
  });

  group('PDFPrintBuilder & PDFConfig fixes', () {
    test('does not double-swap PdfPageFormat.a4.landscape dimensions', () async {
      PDFContext? capturedLandscapePreRotated;
      PDFContext? capturedLandscapeFromPortrait;
      PDFContext? capturedPortraitFromLandscape;

      // 1. PdfPageFormat.a4.landscape + PageOrientation.landscape -> 不应二次反转
      await PDFPrintBuilder()
          .withConfig(
            PDFConfig.builder()
                .pageSize(PdfPageFormat.a4.landscape)
                .withOrientation(pw.PageOrientation.landscape)
                .margins(const pw.EdgeInsets.all(20))
                .build(),
          )
          .withDataAdapter(TypeSafeDataAdapter())
          .addModule(
            _ContextSpyModule(
              onRender: (PDFContext ctx) async {
                capturedLandscapePreRotated = ctx;
                return <pw.Widget>[pw.Text('ok')];
              },
            ),
          )
          .build();

      expect(
        capturedLandscapePreRotated!.availableWidth,
        closeTo(PdfPageFormat.a4.height - 40, 0.01),
      );
      expect(
        capturedLandscapePreRotated!.availableHeight,
        closeTo(PdfPageFormat.a4.width - 40, 0.01),
      );

      // 2. PdfPageFormat.a4 + PageOrientation.landscape -> 正常交换为横向宽
      await PDFPrintBuilder()
          .withConfig(
            PDFConfig.builder()
                .pageSize(PdfPageFormat.a4)
                .withOrientation(pw.PageOrientation.landscape)
                .margins(const pw.EdgeInsets.all(20))
                .build(),
          )
          .withDataAdapter(TypeSafeDataAdapter())
          .addModule(
            _ContextSpyModule(
              onRender: (PDFContext ctx) async {
                capturedLandscapeFromPortrait = ctx;
                return <pw.Widget>[pw.Text('ok')];
              },
            ),
          )
          .build();

      expect(
        capturedLandscapeFromPortrait!.availableWidth,
        closeTo(PdfPageFormat.a4.height - 40, 0.01),
      );

      // 3. PdfPageFormat.a4.landscape + PageOrientation.portrait -> 交换为竖向宽
      await PDFPrintBuilder()
          .withConfig(
            PDFConfig.builder()
                .pageSize(PdfPageFormat.a4.landscape)
                .withOrientation(pw.PageOrientation.portrait)
                .margins(const pw.EdgeInsets.all(20))
                .build(),
          )
          .withDataAdapter(TypeSafeDataAdapter())
          .addModule(
            _ContextSpyModule(
              onRender: (PDFContext ctx) async {
                capturedPortraitFromLandscape = ctx;
                return <pw.Widget>[pw.Text('ok')];
              },
            ),
          )
          .build();

      expect(
        capturedPortraitFromLandscape!.availableWidth,
        closeTo(PdfPageFormat.a4.width - 40, 0.01),
      );
      expect(
        capturedPortraitFromLandscape!.availableHeight,
        closeTo(PdfPageFormat.a4.height - 40, 0.01),
      );
    });

    test('exposes configurable maxPages (default 100) and supports >20 page tables', () async {
      expect(PDFConfig.defaultConfig().maxPages, 100);
      expect(PDFConfig.builder().maxPages(150).build().maxPages, 150);
      expect(
        () => PDFConfig.builder().maxPages(0),
        throwsArgumentError,
      );

      // 构造超 20 页的长子表（约 25+ 页），默认 maxPages=100 不应抛出 TooManyPagesException
      final List<Map<String, dynamic>> manyRows = List<Map<String, dynamic>>.generate(
        520,
        (int i) => <String, dynamic>{
          'seq': '${i + 1}',
          'item': 'Line Item #$i - Long description for pagination test',
          'qty': '${(i % 9) + 1}',
        },
      );
      final DataAdapterConfig defaults = DataAdapterConfig.defaultConfig();
      final DataAdapterConfig adapterConfig = DataAdapterConfig(
        fieldLabelConfig: FieldLabelConfig.defaultConfig(),
        moduleConfigs: defaults.moduleConfigs,
        moduleDescriptors: <ModuleDescriptor>{
          ModuleDescriptor(ModuleType.subTable, 'sub_table', manyRows),
        },
      );

      final pw.Document doc = await PDFPrintBuilder()
          .withConfig(
            PDFConfig.builder()
                .pageSize(PdfPageFormat.a4)
                .withOrientation(pw.PageOrientation.landscape)
                .build(),
          )
          .withDataAdapter(TypeSafeDataAdapter(config: adapterConfig))
          .build();

      final int pageCount = doc.document.pdfPageList.pages.length;
      expect(pageCount, greaterThan(20));
      expect(await doc.save(), isNotEmpty);
    });

    test('propagates PDFBuildException when required module fails or is missing', () async {
      final Map<ModuleType, AdapterModuleConfig> requiredTitleConfigs =
          Map<ModuleType, AdapterModuleConfig>.from(
            DataAdapterConfig.defaultConfig().moduleConfigs,
          );
      requiredTitleConfigs[ModuleType.title] = const AdapterModuleConfig(
        moduleType: ModuleType.title,
        moduleConfig: TitleConfig(enabled: true, priority: 2, required: true),
      );

      // 1. required 模块数据格式异常 -> 抛出 PDFBuildException
      final DataAdapterConfig invalidRequiredConfig = DataAdapterConfig(
        fieldLabelConfig: FieldLabelConfig.defaultConfig(),
        moduleConfigs: requiredTitleConfigs,
        moduleDescriptors: <ModuleDescriptor>{
          const ModuleDescriptor(ModuleType.title, 'title', 99999),
        },
      );
      await expectLater(
        PDFPrintBuilder()
            .withConfig(PDFConfig.defaultConfig())
            .withDataAdapter(TypeSafeDataAdapter(config: invalidRequiredConfig))
            .build(),
        throwsA(isA<PDFBuildException>()),
      );

      // 2. required 模块数据缺失（null）-> 抛出 PDFBuildException
      final DataAdapterConfig missingRequiredConfig = DataAdapterConfig(
        fieldLabelConfig: FieldLabelConfig.defaultConfig(),
        moduleConfigs: requiredTitleConfigs,
        moduleDescriptors: <ModuleDescriptor>{
          const ModuleDescriptor(ModuleType.title, 'title', null),
        },
      );
      await expectLater(
        PDFPrintBuilder()
            .withConfig(PDFConfig.defaultConfig())
            .withDataAdapter(TypeSafeDataAdapter(config: missingRequiredConfig))
            .build(),
        throwsA(isA<PDFBuildException>()),
      );

      // 3. 手动模块标记 required 且 render 抛错 -> 抛出 PDFBuildException
      await expectLater(
        PDFPrintBuilder()
            .withConfig(PDFConfig.defaultConfig())
            .withDataAdapter(TypeSafeDataAdapter())
            .addModule(
              _ContextSpyModule(
                config: const FooterConfig(required: true),
                onRender: (_) => throw StateError('boom'),
              ),
            )
            .build(),
        throwsA(isA<PDFBuildException>()),
      );

      // 4. 非 required 模块抛错 -> 容错跳过，其余模块正常输出
      final pw.Document doc = await PDFPrintBuilder()
          .withConfig(PDFConfig.defaultConfig())
          .withDataAdapter(TypeSafeDataAdapter())
          .addModule(
            _ContextSpyModule(
              config: const FooterConfig(required: false),
              onRender: (_) => throw StateError('optional failure'),
            ),
          )
          .build();
      expect(await doc.save(), isNotEmpty);
    });

    test('sets default Chinese font theme on pw.Document and guards corrupt image watermark', () async {
      final File regularFile = File(
        'assets/fonts/AlibabaPuHuiTi-3-55-Regular.ttf',
      );
      final File boldFile = File('assets/fonts/AlibabaPuHuiTi-3-85-Bold.ttf');
      DefaultTheme.registerChineseFont(
        400,
        pw.Font.ttf(ByteData.sublistView(await regularFile.readAsBytes())),
      );
      DefaultTheme.registerChineseFont(
        700,
        pw.Font.ttf(ByteData.sublistView(await boldFile.readAsBytes())),
      );

      // 传入损坏的图片水印字节 + 渲染未显式指定 font 的中文 Text
      final pw.Document doc = await PDFPrintBuilder()
          .withConfig(
            PDFConfig.builder()
                .watermark(
                  WatermarkConfig.imageWatermark(
                    enabled: true,
                    imageData: Uint8List.fromList(<int>[1, 2, 3, 4, 5]),
                    position: WatermarkPosition.bottomRight,
                  ),
                )
                .build(),
          )
          .withDataAdapter(TypeSafeDataAdapter())
          .addModule(
            _ContextSpyModule(
              onRender: (_) async => <pw.Widget>[pw.Text('未显式指定字体的中文回退验证')],
            ),
          )
          .build();

      expect(doc.theme, isNotNull);
      expect(doc.theme!.defaultTextStyle.font, isNotNull);
      final Uint8List bytes = await doc.save();
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    });
  });

  group('CommonTableWidget, CellRenderer, LogoModule & TitleModule fixes', () {
    test('subtable enables repeat: true on header row and preserves headers beyond firstRow.length', () async {
      final PDFContext ctx = PDFContext(
        availableWidth: 600,
        availableHeight: 700,
        currentPage: 1,
        theme: DefaultTheme(),
        margins: pw.EdgeInsets.zero,
      );

      final CommonTableWidget tableWidget = const CommonTableWidget(
        config: CommonTableConfig(),
      );
      final pw.Table table =
          await tableWidget.buildTableWithFields(
                <String>['ColA', 'ColB', 'ColC', 'ColD'],
                <List<TableField>>[
                  // 首行仅 2 列，后续行有 4 列，不应丢弃 ColC / ColD
                  <TableField>[
                    TableField(label: 'ColA', value: 'A1', sort: 2),
                    TableField(label: 'ColB', value: 'B1', sort: 1),
                  ],
                  <TableField>[
                    TableField(label: 'ColA', value: 'A2'),
                    TableField(label: 'ColB', value: 'B2'),
                    TableField(label: 'ColC', value: 'C2'),
                    TableField(label: 'ColD', value: 'D2'),
                  ],
                ],
                ctx,
              )
              as pw.Table;

      expect(table.children.first.repeat, isTrue);
      // 4 个表头全部保留，按 sort 顺序应为 [ColB, ColA, ColC, ColD]
      expect(table.children.first.children, hasLength(4));
      final List<String> headerTexts = table.children.first.children.map((
        pw.Widget w,
      ) {
        final pw.Container container = w as pw.Container;
        return (container.child! as pw.Text).text.toPlainText();
      }).toList();
      expect(headerTexts, <String>['ColB', 'ColA', 'ColC', 'ColD']);

      // 支持通过 repeatHeader: false 显式关闭
      final pw.Table nonRepeating =
          await const CommonTableWidget(
                config: CommonTableConfig(repeatHeader: false),
              ).buildTableWithFields(
                <String>['A'],
                <List<TableField>>[
                  <TableField>[TableField(label: 'A', value: '1')],
                ],
                ctx,
              )
              as pw.Table;
      expect(nonRepeating.children.first.repeat, isFalse);
    });

    test('constrains image cell width to normalized column width instead of 33% page width', () async {
      final _CapturingCellRenderer spyRenderer = _CapturingCellRenderer();
      final CellRenderer originalImageRenderer =
          CellRendererFactory.getRenderer(CellContentType.image)!;
      CellRendererFactory.registerRenderer(CellContentType.image, spyRenderer);

      try {
        final PDFContext ctx = PDFContext(
          availableWidth: 600,
          availableHeight: 700,
          currentPage: 1,
          theme: DefaultTheme(),
          margins: pw.EdgeInsets.zero,
        );
        // 6 列等宽表格（每列 100pt，而不是 600 * 0.33 = 198pt）
        await const CommonTableWidget(
          config: CommonTableConfig(),
        ).buildTableWithFields(
          <String>['C1', 'C2', 'C3', 'C4', 'C5', 'C6'],
          <List<TableField>>[
            <TableField>[
              TableField(label: 'C1', value: '1'),
              TableField(label: 'C2', value: '2'),
              TableField(label: 'C3', value: '3'),
              TableField.image(
                label: 'C4',
                imageUrl: 'data:image/png;base64,${base64Encode(_validPng1x1)}',
              ),
              TableField(label: 'C5', value: '5'),
              TableField(label: 'C6', value: '6'),
            ],
          ],
          ctx,
        );

        expect(spyRenderer.capturedContexts, hasLength(1));
        expect(spyRenderer.capturedContexts.single.availableWidth, closeTo(100.0, 0.01));
      } finally {
        CellRendererFactory.registerRenderer(
          CellContentType.image,
          originalImageRenderer,
        );
      }

      // 同时验证 ImageCellRenderer 渲染容器不强设固定 width 且 ConstrainedBox.maxWidth 扣除内边距
      final PDFContext ctx = PDFContext(
        availableWidth: 600,
        availableHeight: 700,
        currentPage: 1,
        theme: DefaultTheme(),
        margins: pw.EdgeInsets.zero,
      );
      final pw.Container cellContainer =
          await ImageCellRenderer().render(
                ImageContent(
                  imageUrl: 'data:image/png;base64,${base64Encode(_validPng1x1)}',
                  maxHeight: 30,
                ),
                CellRenderContext(
                  availableWidth: 80,
                  maxHeight: 50,
                  pdfContext: ctx,
                  config: const CommonTableConfig(
                    cellPadding: pw.EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 4,
                    ),
                  ),
                ),
              )
              as pw.Container;
      expect(cellContainer.constraints, isNull);
      final pw.ConstrainedBox box = cellContainer.child! as pw.ConstrainedBox;
      expect(box.constraints.maxWidth, closeTo(68.0, 0.01));
      expect(box.constraints.maxHeight, closeTo(30.0, 0.01));
    });

    test('deduplicates repeated/dead image URLs via shared cache and bounds concurrent prefetch', () async {
      final Map<String, int> requestCounts = <String, int>{};
      int inFlight = 0;
      int maxInFlight = 0;

      final MockClient mockClient = MockClient((http.Request request) async {
        final String url = request.url.toString();
        requestCounts[url] = (requestCounts[url] ?? 0) + 1;
        inFlight++;
        if (inFlight > maxInFlight) {
          maxInFlight = inFlight;
        }
        try {
          await Future<void>.delayed(const Duration(milliseconds: 25));
          if (url.contains('dead')) {
            return http.Response('Not Found', 404);
          }
          if (url.endsWith('.svg')) {
            return http.Response(_validSvg, 200);
          }
          return http.Response.bytes(_validPng1x1, 200);
        } finally {
          inFlight--;
        }
      });

      // 1. 验证 Logo + 10 行重复 URL + 5 行失效 URL 在同一次 PDF 构建中仅各请求一次
      const String sharedImgUrl = 'https://cdn.example.com/shared.png';
      const String deadImgUrl = 'https://cdn.example.com/dead.png';
      final DataAdapterConfig defaults = DataAdapterConfig.defaultConfig();
      final DataAdapterConfig adapterConfig = DataAdapterConfig(
        fieldLabelConfig: FieldLabelConfig.defaultConfig(),
        moduleConfigs: defaults.moduleConfigs,
        moduleDescriptors: <ModuleDescriptor>{
          const ModuleDescriptor(ModuleType.logo, 'logo', sharedImgUrl),
          ModuleDescriptor(
            ModuleType.subTable,
            'sub_table',
            <Map<String, dynamic>>[
              for (int i = 0; i < 10; i++)
                <String, dynamic>{'row': '$i', 'photo': sharedImgUrl},
              for (int i = 0; i < 5; i++)
                <String, dynamic>{'row': 'dead_$i', 'photo': deadImgUrl},
            ],
          ),
        },
      );

      final pw.Document doc = await PDFPrintBuilder()
          .withConfig(PDFConfig.defaultConfig())
          .withDataAdapter(TypeSafeDataAdapter(config: adapterConfig))
          .withHttpClient(mockClient)
          .build();
      expect(await doc.save(), isNotEmpty);
      expect(requestCounts[sharedImgUrl], 1);
      expect(requestCounts[deadImgUrl], 1);

      // 2. 验证 12 个不同 URL 预加载具备有界并发（>1 且 <= 5）
      inFlight = 0;
      maxInFlight = 0;
      final PDFImageLoader loader = PDFImageLoader(
        client: mockClient,
        maxConcurrency: 5,
      );
      final List<String> uniqueUrls = List<String>.generate(
        12,
        (int i) => 'https://cdn.example.com/img_$i.png',
      );
      await loader.prefetch(uniqueUrls);
      loader.dispose();

      expect(maxInFlight, greaterThan(1));
      expect(maxInFlight, lessThanOrEqualTo(5));
      for (final String url in uniqueUrls) {
        expect(requestCounts[url], 1);
      }
    });

    test('TitleModule preserves custom context.theme.titleFont instead of overriding with DefaultTheme', () async {
      final pw.Font customTitleFont = pw.Font.courierBold();
      final PDFContext ctx = PDFContext(
        availableWidth: 500,
        availableHeight: 700,
        currentPage: 1,
        theme: _CustomTitleFontTheme(customTitleFont),
        margins: pw.EdgeInsets.zero,
      );

      final TitleModule module = TitleModule(
        descriptor: TitleData(titles: <String>['Custom Font Title']),
      );
      final List<pw.Widget> widgets = await module.render(
        module.descriptor,
        ctx,
      );
      final pw.Container titleContainer = widgets.first as pw.Container;
      final pw.Text titleText = titleContainer.child! as pw.Text;
      expect(titleText.text.style?.font, same(customTitleFont));
    });

    test('LogoModule supports SVG parity and renders aligned/spaced/themed placeholder on failure', () async {
      final PDFContext ctx = PDFContext(
        availableWidth: 500,
        availableHeight: 700,
        currentPage: 1,
        theme: DefaultTheme(),
        margins: pw.EdgeInsets.zero,
      );

      // 1. SVG data URI 支持
      final LogoModule svgLogo = LogoModule(
        config: const LogoConfig(
          alignment: pw.Alignment.topRight,
          bottomSpacing: 12.0,
        ),
        descriptor: LogoData(
          logoUrl: 'data:image/svg+xml;utf8,${Uri.encodeComponent(_validSvg)}',
          width: 80,
          height: 40,
        ),
      );
      final List<pw.Widget> svgWidgets = await svgLogo.render(
        svgLogo.descriptor,
        ctx,
      );
      expect(svgWidgets, hasLength(2));
      final pw.Container outerSuccess = svgWidgets.first as pw.Container;
      expect(outerSuccess.alignment, pw.Alignment.topRight);
      final pw.SizedBox innerBox = outerSuccess.child! as pw.SizedBox;
      expect(innerBox.child, isA<pw.SvgImage>());

      final pw.Document svgDoc = pw.Document()
        ..addPage(pw.Page(build: (_) => pw.Column(children: svgWidgets)));
      expect(await svgDoc.save(), isNotEmpty);

      // 2. 加载失败时占位符保持相同对齐、尺寸、底部间距和主题字体
      final MockClient failingClient = MockClient(
        (_) async => http.Response('fail', 500),
      );
      final PDFImageLoader loader = PDFImageLoader(client: failingClient);
      final LogoModule failedLogo = LogoModule(
        config: const LogoConfig(
          alignment: pw.Alignment.topCenter,
          bottomSpacing: 14.0,
        ),
        descriptor: LogoData(
          logoUrl: 'https://cdn.example.com/missing.png',
          width: 90,
          height: 45,
        ),
      );
      final List<pw.Widget> placeholderWidgets = await failedLogo.render(
        failedLogo.descriptor,
        ctx.copyWith(imageLoader: loader),
      );
      loader.dispose();

      expect(placeholderWidgets, hasLength(2));
      final pw.Container outerPlaceholder =
          placeholderWidgets.first as pw.Container;
      expect(outerPlaceholder.alignment, pw.Alignment.topCenter);
      final pw.Container boxPlaceholder = outerPlaceholder.child! as pw.Container;
      expect(boxPlaceholder.constraints?.maxWidth, 90);
      expect(boxPlaceholder.constraints?.maxHeight, 45);
      final pw.Text placeholderText =
          (boxPlaceholder.child! as pw.Center).child! as pw.Text;
      expect(
        placeholderText.text.style?.font,
        same(DefaultTheme.getFontByWeight(400)),
      );
      final pw.SizedBox spacing = placeholderWidgets[1] as pw.SizedBox;
      expect(spacing.height, 14.0);
    });
  });
}
