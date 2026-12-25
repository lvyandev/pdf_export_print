import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_export_print/pdf_export_print.dart';
import 'package:pdf_export_print/pdf_widgets.dart' as pw;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    DefaultTheme.resetForTesting();
    final pw.Font regular = pw.Font.helvetica();
    final pw.Font bold = pw.Font.helveticaBold();
    DefaultTheme.registerChineseFont(400, regular);
    DefaultTheme.registerChineseFont(700, bold);
  });

  tearDown(DefaultTheme.resetForTesting);

  group('TypeSafeDataAdapter', () {
    test('适配 logo/title/mainTable/subTable/footer 模块并识别图片字段', () {
      final DataAdapterConfig config = DataAdapterConfig.defaultConfig();
      final TypeSafeDataAdapter adapter = TypeSafeDataAdapter(config: config);
      expect(adapter.validationResult.isValid, isTrue);
      expect(adapter.getSupportedModules(), isNotEmpty);

      final ModuleDescriptor? logo = adapter.adaptModuleData(
        const ModuleDescriptor(
          ModuleType.logo,
          'logo',
          'https://example.com/logo.png',
        ),
      );
      expect(logo, isA<LogoData>());
      expect((logo! as LogoData).logoUrl, 'https://example.com/logo.png');

      final ModuleDescriptor? title = adapter.adaptModuleData(
        const ModuleDescriptor(
          ModuleType.title,
          'title',
          <String>['Purchase Order', '2026-Q4'],
        ),
      );
      expect(title, isA<TitleData>());
      expect((title! as TitleData).titles, <String>['Purchase Order', '2026-Q4']);

      final ModuleDescriptor? mainTable = adapter.adaptModuleData(
        const ModuleDescriptor(
          ModuleType.mainTable,
          'main_table',
          <String, dynamic>{
            'orderNo': 'PO-2026-001',
            'amount': 12800.5,
          },
        ),
      );
      expect(mainTable, isA<MainTableData>());
      expect((mainTable! as MainTableData).fields, hasLength(2));

      final ModuleDescriptor? subTable = adapter.adaptModuleData(
        const ModuleDescriptor(
          ModuleType.subTable,
          'sub_table',
          <Map<String, dynamic>>[
            <String, dynamic>{
              'item': 'Steel Pipe',
              'photo': 'https://example.com/pipe.jpg',
              'qty': 10,
            },
          ],
        ),
      );
      expect(subTable, isA<SubTableData>());
      final SubTableData sub = subTable! as SubTableData;
      expect(sub.headers, hasLength(3));
      expect(sub.tableRows, hasLength(1));
      expect(sub.tableRows.single[1].content, isA<ImageContent>());

      final ModuleDescriptor? emptySub = adapter.adaptModuleData(
        const ModuleDescriptor(
          ModuleType.subTable,
          'empty_sub',
          <Map<String, dynamic>>[],
        ),
      );
      expect(emptySub, isA<SubTableData>());
      expect((emptySub! as SubTableData).tableRows, isEmpty);

      final ModuleDescriptor? footer = adapter.adaptModuleData(
        const ModuleDescriptor(
          ModuleType.footer,
          'footer',
          <String, dynamic>{'printedBy': 'System'},
        ),
      );
      expect(footer, isA<MainTableData>());
    });

    test('非法数据格式抛出 ArgumentError，空数据返回 null', () {
      final TypeSafeDataAdapter adapter = TypeSafeDataAdapter();

      expect(
        adapter.adaptModuleData(
          const ModuleDescriptor(ModuleType.logo, 'logo', null),
        ),
        isNull,
      );
      expect(
        () => adapter.adaptModuleData(
          const ModuleDescriptor(ModuleType.logo, 'logo', 12345),
        ),
        throwsArgumentError,
      );
      expect(
        () => adapter.adaptModuleData(
          const ModuleDescriptor(ModuleType.mainTable, 'main_table', 'bad'),
        ),
        throwsArgumentError,
      );
      expect(
        () => adapter.adaptModuleData(
          const ModuleDescriptor(ModuleType.subTable, 'sub_table', 'bad'),
        ),
        throwsArgumentError,
      );
    });
  });

  group('PDFPrintBuilder end-to-end document generation', () {
    test('未配置 config 或 adapter 时抛出 StateError', () async {
      await expectLater(
        PDFPrintBuilder().build(),
        throwsStateError,
      );
      await expectLater(
        PDFPrintBuilder().withConfig(PDFConfig.defaultConfig()).build(),
        throwsStateError,
      );
    });

    test('使用 title + mainTable + subTable + footer 构建完整有效 PDF 字节流', () async {
      final DataAdapterConfig defaultConfig = DataAdapterConfig.defaultConfig();
      final DataAdapterConfig adapterConfig = DataAdapterConfig(
        fieldLabelConfig: FieldLabelConfig.custom(const <String, String>{
          'orderNo': 'Order No',
          'department': 'Department',
          'amount': 'Amount',
          'approver': 'Approver',
          'sub_table': 'Items',
        }),
        moduleConfigs: defaultConfig.moduleConfigs,
        moduleDescriptors: <ModuleDescriptor>{
          const ModuleDescriptor(
            ModuleType.title,
            'title',
            'Purchase Approval Summary',
          ),
          const ModuleDescriptor(
            ModuleType.mainTable,
            'main_table',
            <String, dynamic>{
              'orderNo': 'PO-20261225-01',
              'department': 'Engineering',
              'amount': '52000.00',
            },
          ),
          const ModuleDescriptor(
            ModuleType.subTable,
            'sub_table',
            <Map<String, dynamic>>[
              <String, dynamic>{'sku': 'M-001', 'qty': '5', 'unit': 'pcs'},
              <String, dynamic>{'sku': 'M-002', 'qty': '12', 'unit': 'box'},
            ],
          ),
          const ModuleDescriptor(
            ModuleType.footer,
            'footer',
            <String, dynamic>{'approver': 'Director'},
          ),
        },
      );

      final pw.Document doc = await PDFPrintBuilder()
          .withConfig(
            PDFConfig.builder()
                .pageSize(PdfPageFormat.a4)
                .theme(CorporateTheme(PdfColors.blue800))
                .build(),
          )
          .withDataAdapter(TypeSafeDataAdapter(config: adapterConfig))
          .build();

      final Uint8List bytes = await doc.save();
      expect(bytes.length, greaterThan(500));
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    });
  });
}
