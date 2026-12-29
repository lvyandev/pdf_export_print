import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_export_print/pdf_export_print.dart';
import 'package:pdf_export_print/ui.dart';

void main() {
  PrintDocument buildSampleDoc({String id = 'doc-1', String title = '采购申请单'}) {
    return const DefaultLayoutBuilder().build(
      PrintFormSnapshot(
        id: id,
        title: title,
        sections: const <PrintFormSection>[
          PrintFormSection(id: 'base', title: '基础信息', order: 1),
        ],
        fields: const <PrintFormField>[
          PrintFormField(
            key: 'applicant',
            label: '申请人',
            value: '张明',
            sectionId: 'base',
            span: 12,
          ),
          PrintFormField(
            key: 'amount',
            label: '申请总金额',
            value: 5200.0,
            fieldType: PrintFieldType.currency,
            sectionId: 'base',
            span: 12,
          ),
        ],
        subtables: const <PrintFormSubtable>[
          PrintFormSubtable(
            id: 'items',
            title: '采购明细',
            columns: <PrintFormSubtableColumn>[
              PrintFormSubtableColumn(key: 'name', title: '品名'),
              PrintFormSubtableColumn(key: 'qty', title: '数量', enableSummary: true),
            ],
            rows: <Map<String, Object?>>[
              <String, Object?>{'name': '测试物品', 'qty': 2},
            ],
          ),
        ],
      ),
    );
  }

  Widget stubPreviewBuilder(
    BuildContext context,
    Future<Uint8List> Function() buildPdf,
    PrintDocument doc,
    PrintPageSetup setup,
  ) {
    return Center(
      child: Text(
        'PREVIEW:${doc.id}:${doc.theme.preset.name}:${setup.orientation.name}',
        key: const ValueKey<String>('stub_preview_text'),
      ),
    );
  }

  group('PrintPreviewStudio responsive & accessibility zero-overflow tests', () {
    for (final Brightness brightness in <Brightness>[Brightness.light, Brightness.dark]) {
      testWidgets(
        'narrow phone 320x640 @ TextScaler.linear(2.0) (${brightness.name}) has zero overflow & opens config sheet',
        (WidgetTester tester) async {
          tester.view.physicalSize = const Size(320, 640);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);

          PrintLayoutPreset? lastPreset;

          await tester.pumpWidget(
            MaterialApp(
              theme: ThemeData(
                useMaterial3: true,
                brightness: brightness,
                colorSchemeSeed: const Color(0xFF2F6BFF),
              ),
              builder: (BuildContext context, Widget? child) {
                return MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    textScaler: const TextScaler.linear(2.0),
                  ),
                  child: child!,
                );
              },
              home: PrintPreviewStudio(
                document: buildSampleDoc(),
                localizations: const PrintStudioLocalizations.zh(),
                previewBuilder: stubPreviewBuilder,
                debounceDuration: Duration.zero,
                onPresetChanged: (PrintLayoutPreset p) => lastPreset = p,
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.byKey(const ValueKey<String>('stub_preview_text')), findsOneWidget);

          // 打开窄屏底部配置抽屉
          await tester.tap(find.text('配置'));
          await tester.pumpAndSettle();

          // 切换主题并校验回调
          final Finder themeChip = find.widgetWithText(ChoiceChip, '公文红头');
          await tester.ensureVisible(themeChip);
          await tester.tap(themeChip);
          await tester.pumpAndSettle();
          expect(lastPreset?.themePreset, PrintThemePreset.officialDoc);

          // 滚动配置列表到底部校验无溢出
          await tester.drag(find.byType(ListView).first, const Offset(0, -600));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'wide tablet 900x800 (${brightness.name}) displays side-by-side config panel and live preview',
        (WidgetTester tester) async {
          tester.view.physicalSize = const Size(900, 800);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);

          await tester.pumpWidget(
            MaterialApp(
              theme: ThemeData(
                useMaterial3: true,
                brightness: brightness,
                colorSchemeSeed: const Color(0xFF2F6BFF),
              ),
              home: PrintPreviewStudio(
                document: buildSampleDoc(),
                localizations: const PrintStudioLocalizations.zh(),
                previewBuilder: stubPreviewBuilder,
                debounceDuration: Duration.zero,
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.byType(LayoutConfigPanel), findsOneWidget);
          expect(find.textContaining('PREVIEW:doc-1:cleanDetail:portrait'), findsOneWidget);

          // 切换横向
          final Finder landscapeChip = find.widgetWithText(ChoiceChip, '横向');
          await tester.ensureVisible(landscapeChip);
          await tester.tap(landscapeChip);
          await tester.pumpAndSettle();
          expect(find.textContaining('landscape'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets('BatchDocumentPager switches docs & displays IO-05 partial failure banner', (WidgetTester tester) async {
      final PrintDocument doc1 = buildSampleDoc(id: 'd1', title: '单据一');
      final PrintDocument doc2 = buildSampleDoc(id: 'd2', title: '单据二');
      final BatchPrintResult partialResult = BatchPrintResult(
        status: BatchPrintStatus.partial,
        totalCount: 3,
        succeededIds: const <String>['d1', 'd2'],
        failures: <BatchPrintItemFailure>[
          BatchPrintItemFailure(
            documentId: 'd3',
            title: '异常单据三',
            index: 2,
            error: StateError('无可见区块'),
          ),
        ],
      );

      tester.view.physicalSize = const Size(900, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          home: PrintPreviewStudio(
            document: doc1,
            batchDocuments: <PrintDocument>[doc1, doc2],
            batchResult: partialResult,
            localizations: const PrintStudioLocalizations.zh(),
            previewBuilder: stubPreviewBuilder,
            debounceDuration: Duration.zero,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // IO-05 部分失败横幅可见且包含失败单据名
      expect(find.textContaining('部分单据生成失败'), findsOneWidget);
      expect(find.textContaining('异常单据三'), findsOneWidget);
      expect(find.text('1 / 2'), findsOneWidget);

      // 翻到下一份单据
      await tester.tap(find.byIcon(Icons.chevron_right));
      await tester.pumpAndSettle();
      expect(find.text('2 / 2'), findsOneWidget);
      expect(find.textContaining('PREVIEW:d2:'), findsOneWidget);
    });

    test('PrintStudioLocalizations supports zh, en and overrideResolver', () {
      const PrintStudioLocalizations zh = PrintStudioLocalizations.zh();
      const PrintStudioLocalizations en = PrintStudioLocalizations.en();
      final PrintStudioLocalizations custom = PrintStudioLocalizations.zh(
        overrideResolver: (String key, String fallback) =>
            key == 'actionPrint' ? '立即打印' : null,
      );

      expect(zh.actionPrint, '打印');
      expect(en.actionPrint, 'Print');
      expect(custom.actionPrint, '立即打印');
      expect(custom.actionShare, '导出');
    });
  });
}
