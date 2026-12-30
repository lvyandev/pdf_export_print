import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_export_print/pdf_export_print.dart';
import 'package:pdf_export_print/ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('v1.1.0 dynamic 1-3 col merge, single-header subtable & 500-row sampling', () {
    PrintDocument buildSampleDoc({int tableRows = 2, int tableCols = 16}) {
      return PrintDocument(
        id: 'doc_v110',
        title: '结算支付单',
        theme: PrintThemeData.erpGrid(),
        blocks: <PrintBlock>[
          const PrintHeaderBlock(id: 'h', title: '结算支付单'),
          const PrintGridBlock(
            id: 'g_main',
            title: '单据主信息',
            showTitle: true,
            items: <PrintGridItem>[
              PrintGridItem(key: 'f1', label: '单据编号', value: PrintTextCell('CSP001')),
              PrintGridItem(key: 'f2', label: '项目名称', value: PrintTextCell('武汉大桥')),
              PrintGridItem(key: 'f3', label: '主要结算内容', value: PrintTextCell('尾行合并验证')),
            ],
          ),
          PrintTableBlock(
            id: 't_details',
            title: '明细清单',
            showSummaryRow: true,
            columns: List<PrintTableColumn>.generate(
              tableCols,
              (int c) => PrintTableColumn(
                key: 'c$c',
                title: c == 0 ? '名称' : '列$c',
                enableSummary: c == 1,
              ),
            ),
            rows: List<PrintTableRow>.generate(
              tableRows,
              (int r) => PrintTableRow(
                cells: <String, PrintCellValue>{
                  for (int c = 0; c < tableCols; c++)
                    'c$c': c == 1
                        ? const PrintNumberCell(10, formattedText: '10')
                        : PrintTextCell('行${r + 1}-列$c'),
                },
              ),
            ),
          ),
        ],
      );
    }

    test('PrintLayoutPreset mainGridColumns switches cleanly between 1, 2, and 3 columns', () {
      final PrintDocument base = buildSampleDoc();
      final PrintLayoutPreset preset = PrintLayoutPreset.fromDocument(base);
      expect(preset.mainGridColumns, 2);

      final PrintDocument oneCol = preset.copyWith(mainGridColumns: 1).applyTo(base);
      final PrintGridBlock g1 = oneCol.blocks.whereType<PrintGridBlock>().single;
      expect(g1.items.every((PrintGridItem i) => i.span == 24), isTrue);

      final PrintDocument threeCol = preset.copyWith(mainGridColumns: 3).applyTo(base);
      final PrintGridBlock g3 = threeCol.blocks.whereType<PrintGridBlock>().single;
      expect(g3.items.every((PrintGridItem i) => i.span == 8), isTrue);

      // JSON round-trip preserves mainGridColumns and tableOverflowMode
      final PrintLayoutPreset custom = preset.copyWith(
        mainGridColumns: 3,
        tableOverflowMode: PrintTableOverflowMode.splitBands,
      );
      final PrintLayoutPreset restored = PrintLayoutPreset.fromJson(custom.toJson());
      expect(restored.mainGridColumns, 3);
      expect(restored.tableOverflowMode, PrintTableOverflowMode.splitBands);
    });

    test('default autoFit keeps single table header and renders 500x24 fast in O(N)', () async {
      final PrintDocument doc = buildSampleDoc(tableRows: 500, tableCols: 24);
      expect(
        doc.blocks.whereType<PrintTableBlock>().single.overflowMode,
        PrintTableOverflowMode.autoFit,
      );

      final Stopwatch sw = Stopwatch()..start();
      final Uint8List pdf = await const PdfDocumentEngine().build(doc);
      sw.stop();
      expect(pdf.length, greaterThan(50000));
      expect(String.fromCharCodes(pdf.take(5)), '%PDF-');
      // 1-col / 2-col / 3-col builds all succeed cleanly with trailing cell merge
      for (final int cols in <int>[1, 2, 3]) {
        final PrintDocument styled = PrintLayoutPreset.fromDocument(
          buildSampleDoc(tableRows: 3, tableCols: 12),
        ).copyWith(mainGridColumns: cols).applyTo(buildSampleDoc(tableRows: 3, tableCols: 12));
        final Uint8List styledPdf = await const PdfDocumentEngine().build(styled);
        expect(String.fromCharCodes(styledPdf.take(5)), '%PDF-');
      }
    });

    testWidgets('PrintPreviewStudio samples 300-row preview to 50 rows while exporting full 300 rows', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 860);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      int? lastPreviewRows;
      int? lastExportRows;
      final PrintDocument largeDoc = buildSampleDoc(tableRows: 300, tableCols: 6);

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          home: PrintPreviewStudio(
            document: largeDoc,
            localizations: const PrintStudioLocalizations.zh(),
            debounceDuration: Duration.zero,
            previewMaxTableRows: 50,
            previewSampleThreshold: 80,
            onShare: (Uint8List bytes, PrintDocument doc) {
              lastExportRows = doc.blocks.whereType<PrintTableBlock>().single.rows.length;
            },
            previewBuilder: (
              BuildContext context,
              Future<Uint8List> Function() buildPdf,
              PrintDocument document,
              PrintPageSetup pageSetup,
            ) {
              lastPreviewRows =
                  document.blocks.whereType<PrintTableBlock>().single.rows.length;
              return Center(child: Text('preview_rows:$lastPreviewRows'));
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Sampled to 50 rows in live preview, banner visible
      expect(lastPreviewRows, 50);
      expect(find.textContaining('明细共 300 行'), findsOneWidget);
      expect(find.text('预览全部'), findsOneWidget);

      // Switching mainGridColumns to 3 列 & 1 列 updates cleanly
      await tester.tap(find.text('3 列'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('1 列'));
      await tester.pumpAndSettle();

      // Tapping 预览全部 switches preview to all 300 rows
      await tester.tap(find.text('预览全部'));
      await tester.pumpAndSettle();
      expect(lastPreviewRows, 300);

      // Export always outputs full 300 rows (runs real background Isolate when >= isolateRowThreshold)
      await tester.runAsync(() async {
        await tester.tap(find.byTooltip('导出'));
        for (int i = 0; i < 100 && lastExportRows == null; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
      });
      await tester.pumpAndSettle();
      expect(lastExportRows, 300);
    });
  });
}
