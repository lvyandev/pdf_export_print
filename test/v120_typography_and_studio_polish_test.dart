import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_export_print/pdf_export_print.dart';
import 'package:pdf_export_print/ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('v1.2.0 typography, alignment, chrome & preset polish', () {
    test('smartWrapHeader prevents dangling parentheses and single-char orphans', () {
      expect(
        PrintFormatters.smartWrapHeader(
          '单价(含税)',
          availablePt: 34,
          fontSize: 8.0,
        ),
        '单价\n(含税)',
      );
      expect(
        PrintFormatters.smartWrapHeader(
          '税率(%)',
          availablePt: 26,
          fontSize: 8.0,
        ),
        '税率\n(%)',
      );
      expect(
        PrintFormatters.smartWrapHeader(
          '金额(不含税)',
          availablePt: 36,
          fontSize: 8.0,
        ),
        '金额\n(不含税)',
      );
      expect(
        PrintFormatters.smartWrapHeader(
          '描述/规格/特征',
          availablePt: 40,
          fontSize: 8.0,
        ),
        '描述/\n规格/特征',
      );
      expect(
        PrintFormatters.smartWrapHeader(
          '所属成本结构',
          availablePt: 47,
          fontSize: 7.2,
        ),
        '所属成本\n结构',
      );
      expect(
        PrintFormatters.smartWrapHeader(
          '回执单或其他附件',
          availablePt: 64,
          fontSize: 8.8,
        ),
        '回执单或\n其他附件',
      );
      expect(PrintFormatters.isTextualColumnTitle('审批意见'), isTrue);
      expect(PrintFormatters.isTextualColumnTitle('支付金额'), isFalse);
      // 宽列放得下时保持单行
      expect(
        PrintFormatters.smartWrapHeader(
          '单价(含税)',
          availablePt: 90,
          fontSize: 8.0,
        ),
        '单价(含税)',
      );
    });

    test('cleanDateDisplay trims redundant midnight 00:00:00 but keeps real timestamps', () {
      expect(
        PrintFormatters.cleanDateDisplay('2026-12-17 00:00:00'),
        '2026-12-17',
      );
      expect(
        PrintFormatters.cleanDateDisplay('2026-12-17T00:00:00.0'),
        '2026-12-17',
      );
      expect(
        PrintFormatters.cleanDateDisplay('2026-12-17 14:30:25'),
        '2026-12-17 14:30:25',
      );
      expect(PrintFormatters.cleanDateDisplay('2026-12-17'), '2026-12-17');
    });

    test('hideEmptyFields hides empty text/number cells while preserving 0 and signatures', () {
      final PrintDocument base = PrintDocument(
        id: 'hide_empty_fields',
        title: '结算支付单',
        blocks: <PrintBlock>[
          PrintGridBlock(
            id: 'main',
            title: '单据主信息',
            showTitle: true,
            items: <PrintGridItem>[
              const PrintGridItem(
                key: 'docNo',
                label: '单据编号',
                value: PrintTextCell('CSP001'),
              ),
              const PrintGridItem(
                key: 'zeroAmount',
                label: '累计已执行',
                value: PrintTextCell('0'),
              ),
              const PrintGridItem(
                key: 'bankAccount',
                label: '开户账号',
                value: PrintTextCell(''),
              ),
              PrintGridItem(
                key: 'sig',
                label: '手写签名',
                value: PrintSignatureCell(
                  PrintImageSource.bytes(Uint8List.fromList(<int>[1, 2, 3])),
                ),
              ),
            ],
          ),
        ],
      );

      final PrintLayoutPreset preset = PrintLayoutPreset.fromDocument(base)
          .copyWith(hideEmptyFields: true);
      final PrintDocument applied = preset.applyTo(base);
      final PrintGridBlock grid = applied.blocks.first as PrintGridBlock;
      final List<String> visibleKeys = grid.items
          .where((PrintGridItem e) => e.effectiveVisible)
          .map((PrintGridItem e) => e.key)
          .toList();

      expect(visibleKeys, <String>['docNo', 'zeroAmount', 'sig']);
    });

    test('autoTableSummary sums additive financial/qty columns and excludes prices/rates/codes', () {
      final PrintDocument base = PrintDocument(
        id: 'auto_summary',
        title: '审核扣减明细测试',
        blocks: <PrintBlock>[
          const PrintTableBlock(
            id: 'sub',
            title: '审核扣减明细',
            columns: <PrintTableColumn>[
              PrintTableColumn(key: 'name', title: '名称'),
              PrintTableColumn(key: 'qty', title: '数量'),
              PrintTableColumn(key: 'unitPrice', title: '单价(含税)'),
              PrintTableColumn(key: 'amount', title: '金额(含税)'),
              PrintTableColumn(key: 'taxRate', title: '税率(%)'),
              PrintTableColumn(key: 'tax', title: '税额'),
              PrintTableColumn(key: 'prevPrice', title: '往期结算价'),
              PrintTableColumn(key: 'code', title: '成本结构编号'),
            ],
            rows: <PrintTableRow>[
              PrintTableRow(
                cells: <String, PrintCellValue>{
                  'name': PrintTextCell('钢筋'),
                  'qty': PrintTextCell('11'),
                  'unitPrice': PrintTextCell('111'),
                  'amount': PrintTextCell('1,221'),
                  'taxRate': PrintTextCell('6%'),
                  'tax': PrintTextCell('69.11'),
                  'prevPrice': PrintTextCell('2'),
                  'code': PrintTextCell('1001001'),
                },
              ),
              PrintTableRow(
                cells: <String, PrintCellValue>{
                  'name': PrintTextCell('水泥'),
                  'qty': PrintTextCell('4'),
                  'unitPrice': PrintTextCell('50'),
                  'amount': PrintTextCell('200'),
                  'taxRate': PrintTextCell('6%'),
                  'tax': PrintTextCell('11.32'),
                  'prevPrice': PrintTextCell('3'),
                  'code': PrintTextCell('1001002'),
                },
              ),
            ],
          ),
        ],
      );

      final PrintLayoutPreset preset = PrintLayoutPreset.fromDocument(base)
          .copyWith(autoTableSummary: true);
      final PrintLayoutPreset restored = PrintLayoutPreset.fromJson(
        preset.toJson(),
      );
      expect(restored.autoTableSummary, isTrue);

      final PrintDocument applied = restored.applyTo(base);
      final PrintTableBlock table = applied.blocks.first as PrintTableBlock;
      expect(table.showSummaryRow, isTrue);

      final Map<String, PrintTableColumn> byKey = <String, PrintTableColumn>{
        for (final PrintTableColumn c in table.columns) c.key: c,
      };
      expect(byKey['qty']!.enableSummary, isTrue);
      expect(byKey['amount']!.enableSummary, isTrue);
      expect(byKey['tax']!.enableSummary, isTrue);
      expect(byKey['unitPrice']!.enableSummary, isFalse);
      expect(byKey['taxRate']!.enableSummary, isFalse);
      expect(byKey['prevPrice']!.enableSummary, isFalse);
      expect(byKey['code']!.enableSummary, isFalse);

      // 数量全为整数时不强补 .00，金额保留 2 位小数
      expect(
        PrintBlockRenderers.computeFixedPointSummary(byKey['qty']!, table.rows),
        '15',
      );
      expect(
        PrintBlockRenderers.computeFixedPointSummary(
          byKey['amount']!,
          table.rows,
        ),
        '1,421.00',
      );
      expect(
        PrintBlockRenderers.computeFixedPointSummary(byKey['tax']!, table.rows),
        '80.43',
      );
    });

    test('multi-page engine builds cleanly with continuation header, barcode toggle & cleanDetail rounded frames', () async {
      final PrintDocument doc = PrintDocument(
        id: 'multi_page_v120',
        title: '结算支付单',
        subtitle: '单据编号：CSP202612160044',
        theme: PrintThemeData.cleanDetail(),
        chrome: const PrintPageChrome(
          showContinuationHeader: true,
          showPageNumbers: true,
          footer: PrintHeaderFooterSlot(
            left: '打印人：{userName}   打印时间：{printTime}',
            showDivider: true,
          ),
          variables: <String, String>{
            'userName': '系统管理员',
            'printTime': '2026-12-30 09:00',
          },
        ),
        blocks: <PrintBlock>[
          const PrintHeaderBlock(
            id: 'header',
            companyName: '广州联君软件',
            title: '结算支付单',
            subtitle: '单据编号：CSP202612160044',
            barcode: PrintBarcodeSpec.qr('CSP202612160044', size: 42),
          ),
          const PrintGridBlock(
            id: 'contract',
            title: '合同信息区',
            showTitle: true,
            items: <PrintGridItem>[
              PrintGridItem(
                key: 'exec',
                label: '截止当期累计已执行',
                value: PrintTextCell('0'),
              ),
              PrintGridItem(
                key: 'inv',
                label: '截止当期累计已收票',
                value: PrintTextCell('42'),
              ),
            ],
          ),
          PrintTableBlock(
            id: 'items',
            title: '明细清单',
            columns: const <PrintTableColumn>[
              PrintTableColumn(key: 'name', title: '名称'),
              PrintTableColumn(key: 'price', title: '单价(含税)'),
              PrintTableColumn(key: 'amount', title: '金额(含税)'),
              PrintTableColumn(key: 'date', title: '付款日期'),
            ],
            rows: List<PrintTableRow>.generate(
              45,
              (int i) => PrintTableRow(
                cells: <String, PrintCellValue>{
                  'name': PrintTextCell('钢筋项 #${i + 1}'),
                  'price': PrintTextCell('${100 + i}'),
                  'amount': PrintTextCell('${(100 + i) * 2}'),
                  'date': const PrintTextCell('2026-12-17 00:00:00'),
                },
              ),
            ),
          ),
        ],
      );

      final Uint8List pdfWithQr = await const PdfDocumentEngine().build(doc);
      expect(pdfWithQr.length, greaterThan(1000));

      final PrintLayoutPreset noQrPreset = PrintLayoutPreset.fromDocument(doc)
          .copyWith(showHeaderBarcode: false, autoTableSummary: true);
      final PrintDocument noQrDoc = noQrPreset.applyTo(doc);
      expect((noQrDoc.blocks.first as PrintHeaderBlock).barcode, isNull);
      final Uint8List pdfNoQr = await const PdfDocumentEngine().build(noQrDoc);
      expect(pdfNoQr.length, greaterThan(1000));
    });
  });

  group('v1.2.0 LayoutConfigPanel 2-tab ergonomics & zero-overflow tests', () {
    PrintDocument sampleDoc() => PrintDocument(
      id: 'studio_v120',
      title: '结算支付单',
      blocks: const <PrintBlock>[
        PrintHeaderBlock(
          id: 'header',
          title: '结算支付单',
          barcode: PrintBarcodeSpec.qr('CSP001', size: 40),
        ),
        PrintGridBlock(
          id: 'main',
          title: '单据主信息',
          showTitle: true,
          items: <PrintGridItem>[
            PrintGridItem(
              key: 'a',
              label: '单据编号',
              value: PrintTextCell('CSP001'),
            ),
            PrintGridItem(
              key: 'b',
              label: '开户账号',
              value: PrintTextCell(''),
            ),
          ],
        ),
        PrintTableBlock(
          id: 'details',
          title: '明细清单',
          columns: <PrintTableColumn>[
            PrintTableColumn(key: 'name', title: '名称'),
            PrintTableColumn(key: 'emptyCol', title: '空列'),
            PrintTableColumn(key: 'amount', title: '金额(含税)'),
          ],
          rows: <PrintTableRow>[
            PrintTableRow(
              cells: <String, PrintCellValue>{
                'name': PrintTextCell('钢筋'),
                'emptyCol': PrintTextCell(''),
                'amount': PrintTextCell('100'),
              },
            ),
          ],
        ),
      ],
    );

    testWidgets(
      'supports 2-tab switching, new toggles and zero overflow at 320x640 @ 2.0x in Dark mode',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final PrintDocument doc = sampleDoc();
        PrintLayoutPreset preset = PrintLayoutPreset.fromDocument(doc);

        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData.dark(useMaterial3: true),
            builder: (BuildContext ctx, Widget? child) => MediaQuery(
              data: MediaQuery.of(ctx).copyWith(
                textScaler: const TextScaler.linear(2.0),
              ),
              child: child!,
            ),
            home: StatefulBuilder(
              builder: (BuildContext ctx, StateSetter setState) => Scaffold(
                body: LayoutConfigPanel(
                  document: doc,
                  preset: preset,
                  localizations: const PrintStudioLocalizations.zh(),
                  onPresetChanged: (PrintLayoutPreset next) {
                    setState(() => preset = next);
                  },
                  onReset: () {
                    setState(() => preset = PrintLayoutPreset.fromDocument(doc));
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // 切换到「区块与字段」页签并展开明细块
        await tester.tap(find.text('区块与字段'));
        await tester.pumpAndSettle();
        expect(find.text('明细清单'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'PrintPreviewStudio rebuildPreviewOnChange=false preserves preview host across preset edits',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1280, 860);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        int initCount = 0;
        int updateCount = 0;

        await tester.pumpWidget(
          MaterialApp(
            home: PrintPreviewStudio(
              document: sampleDoc(),
              localizations: const PrintStudioLocalizations.zh(),
              debounceDuration: Duration.zero,
              rebuildPreviewOnChange: false,
              previewBuilder: (
                BuildContext context,
                Future<Uint8List> Function() buildPdf,
                PrintDocument doc,
                PrintPageSetup setup,
              ) => _CountingPreviewProbe(
                revisionToken: '${doc.theme.preset}_${setup.orientation}',
                onInit: () => initCount++,
                onUpdate: () => updateCount++,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(initCount, 1);

        // 切换主题，宿主预览组件不应被销毁重建
        await tester.tap(find.text('清爽详情'));
        await tester.pumpAndSettle();
        expect(initCount, 1);
        expect(updateCount, greaterThanOrEqualTo(1));
        expect(find.text('导出 PDF'), findsOneWidget);
        expect(find.text('收起配置'), findsOneWidget);
      },
    );
  });
}

class _CountingPreviewProbe extends StatefulWidget {
  const _CountingPreviewProbe({
    required this.revisionToken,
    required this.onInit,
    required this.onUpdate,
  });

  final String revisionToken;
  final VoidCallback onInit;
  final VoidCallback onUpdate;

  @override
  State<_CountingPreviewProbe> createState() => _CountingPreviewProbeState();
}

class _CountingPreviewProbeState extends State<_CountingPreviewProbe> {
  @override
  void initState() {
    super.initState();
    widget.onInit();
  }

  @override
  void didUpdateWidget(covariant _CountingPreviewProbe oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.revisionToken != widget.revisionToken) {
      widget.onUpdate();
    }
  }

  @override
  Widget build(BuildContext context) => Center(child: Text(widget.revisionToken));
}
