import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_export_print/pdf_export_print.dart';
import 'package:pdf_export_print/pdf_widgets.dart' as pw;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('v1.0.1 real-world layout & watermark fixes', () {
    test('DefaultLayoutBuilder emits single titled grid block per section without duplicate section block', () {
      final PrintFormSnapshot snapshot = PrintFormSnapshot(
        id: 'doc_1',
        title: '结算支付单',
        sections: const <PrintFormSection>[
          PrintFormSection(id: 's1', title: '单据主信息', order: 0),
          PrintFormSection(id: 's2', title: '合同信息区', order: 1),
        ],
        fields: const <PrintFormField>[
          PrintFormField(
            key: 'docNo',
            label: '单据编号',
            sectionId: 's1',
            displayText: 'CSP001',
          ),
          PrintFormField(
            key: 'contractNo',
            label: '合同编号',
            sectionId: 's2',
            displayText: 'HT001',
          ),
        ],
      );

      final PrintDocument doc = const DefaultLayoutBuilder().build(snapshot);
      final List<PrintSectionBlock> sectionBlocks =
          doc.blocks.whereType<PrintSectionBlock>().toList();
      final List<PrintGridBlock> gridBlocks =
          doc.blocks.whereType<PrintGridBlock>().toList();

      expect(sectionBlocks, isEmpty);
      expect(gridBlocks.length, 2);
      expect(gridBlocks[0].title, '单据主信息');
      expect(gridBlocks[0].showTitle, isTrue);
      expect(gridBlocks[1].title, '合同信息区');
      expect(gridBlocks[1].showTitle, isTrue);
    });

    test('PrintLayoutPreset hideEmptyColumns removes all-empty table columns cleanly', () {
      final PrintTableBlock table = PrintTableBlock(
        id: 'tbl_1',
        title: '明细清单',
        columns: const <PrintTableColumn>[
          PrintTableColumn(key: 'name', title: '名称'),
          PrintTableColumn(key: 'emptyA', title: '空列A'),
          PrintTableColumn(key: 'qty', title: '数量'),
          PrintTableColumn(key: 'emptyB', title: '空列B'),
        ],
        rows: const <PrintTableRow>[
          PrintTableRow(
            cells: <String, PrintCellValue>{
              'name': PrintTextCell('钢筋'),
              'emptyA': PrintTextCell(''),
              'qty': PrintNumberCell(0, formattedText: '0'),
              'emptyB': PrintTextCell('   '),
            },
          ),
        ],
      );
      final PrintDocument doc = PrintDocument(
        id: 'd_empty_col',
        title: '测试',
        blocks: <PrintBlock>[table],
      );

      final PrintLayoutPreset preset = PrintLayoutPreset.fromDocument(
        doc,
      ).copyWith(hideEmptyColumns: true);
      final PrintDocument applied = preset.applyTo(doc);
      final PrintTableBlock appliedTable =
          applied.blocks.single as PrintTableBlock;
      final List<String> visibleKeys = appliedTable.columns
          .where((PrintTableColumn c) => c.effectiveVisible)
          .map((PrintTableColumn c) => c.key)
          .toList();

      expect(visibleKeys, <String>['name', 'qty']);
      // Round-trip JSON keeps hideEmptyColumns
      expect(PrintLayoutPreset.fromJson(preset.toJson()).hideEmptyColumns, isTrue);
    });

    test('PdfDocumentEngine renders 24-column wide subtable + tiled watermark without error', () async {
      final List<PrintTableColumn> cols = List<PrintTableColumn>.generate(
        24,
        (int i) => PrintTableColumn(key: 'col_$i', title: '列标题$i'),
      );
      final PrintTableBlock wideTable = PrintTableBlock(
        id: 'wide_tbl',
        title: '明细清单',
        columns: cols,
        rows: <PrintTableRow>[
          PrintTableRow(
            cells: <String, PrintCellValue>{
              for (int i = 0; i < 24; i++) 'col_$i': PrintTextCell('值$i'),
            },
          ),
        ],
      );
      final PrintDocument doc = PrintDocument(
        id: 'wide_doc',
        title: '超宽单据',
        blocks: <PrintBlock>[wideTable],
        theme: PrintThemeData.officialDoc(),
        chrome: const PrintPageChrome(
          showPageNumbers: true,
          watermark: PrintWatermarkConfig(
            enabled: true,
            text: '内部单据 · 严禁外传',
            tiled: true,
          ),
        ),
      );

      final Uint8List pdfBytes = await const PdfDocumentEngine().build(doc);
      expect(pdfBytes.length, greaterThan(1000));
      expect(String.fromCharCodes(pdfBytes.take(5)), '%PDF-');
    });

    test('_KeepTogether paints wrapped small grid and table content into PDF stream', () async {
      final PrintDocument doc = PrintDocument(
        id: 'keep_paint_doc',
        title: 'KeepPaint',
        theme: PrintThemeData.erpGrid(
          regularFont: pw.Font.helvetica(),
          boldFont: pw.Font.helveticaBold(),
          titleFont: pw.Font.helveticaBold(),
        ),
        blocks: <PrintBlock>[
          const PrintGridBlock(
            id: 'g1',
            title: 'GRID_TITLE_888',
            showTitle: true,
            items: <PrintGridItem>[
              PrintGridItem(
                key: 'k1',
                label: 'LBL_1',
                value: PrintTextCell('VAL_ALPHA_999'),
              ),
            ],
          ),
          const PrintTableBlock(
            id: 't1',
            title: 'TABLE_TITLE_666',
            columns: <PrintTableColumn>[
              PrintTableColumn(key: 'c1', title: 'COL_ONE'),
            ],
            rows: <PrintTableRow>[
              PrintTableRow(
                cells: <String, PrintCellValue>{
                  'c1': PrintTextCell('TABLE_CELL_777'),
                },
              ),
            ],
          ),
        ],
      );

      final Uint8List bytes = await const PdfDocumentEngine().build(doc);
      final List<int> decoded = <int>[];
      // Decompress every FlateDecode stream or inspect raw Latin1 bytes
      final String raw = String.fromCharCodes(bytes);
      bool foundGrid = raw.contains('VAL_ALPHA_999');
      bool foundTable = raw.contains('TABLE_CELL_777');
      if (!foundGrid || !foundTable) {
        final RegExp streamRe = RegExp(r'stream\r?\n([\s\S]*?)\r?\nendstream');
        for (final RegExpMatch m in streamRe.allMatches(raw)) {
          final List<int> chunk = m.group(1)!.codeUnits;
          try {
            final List<int> inflated = zlib.decode(chunk);
            decoded.addAll(inflated);
            final String text = String.fromCharCodes(inflated);
            if (text.contains('VAL_ALPHA_999')) foundGrid = true;
            if (text.contains('TABLE_CELL_777')) foundTable = true;
          } catch (_) {}
        }
      }
      expect(foundGrid, isTrue, reason: '_KeepTogether must paint grid content');
      expect(foundTable, isTrue, reason: '_KeepTogether must paint table content');
    });
  });
}
