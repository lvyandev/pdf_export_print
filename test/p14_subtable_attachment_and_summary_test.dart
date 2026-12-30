import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:pdf_export_print/pdf_export_print.dart';

void main() {
  PrintThemeData offlineTheme() {
    return PrintThemeData.erpGrid(
      regularFont: pw.Font.helvetica(),
      boldFont: pw.Font.helveticaBold(),
    );
  }

  group('P1-4 Root Package: DefaultLayoutBuilder attachment column, precomputed summary & richText', () {
    test('renders PrintFieldType.attachment subtable column cleanly for all input shapes without raw Map/List dump', () async {
      const PrintFormSnapshot snapshot = PrintFormSnapshot(
        id: 'att-subtable-1',
        title: 'Subtable Attachment Test',
        subtables: <PrintFormSubtable>[
          PrintFormSubtable(
            id: 'docs',
            title: 'Document Items',
            columns: <PrintFormSubtableColumn>[
              PrintFormSubtableColumn(key: 'title', title: 'Item'),
              PrintFormSubtableColumn(
                key: 'files',
                title: 'Attachments',
                fieldType: PrintFieldType.attachment,
              ),
            ],
            rows: <Map<String, Object?>>[
              <String, Object?>{
                'title': 'Structured PrintAttachmentItem list',
                'files': <PrintAttachmentItem>[
                  PrintAttachmentItem(
                    name: 'contract.pdf',
                    url: 'https://cdn.example.com/contract.pdf',
                    sizeBytes: 20480,
                  ),
                  PrintAttachmentItem(
                    name: 'quote.xlsx',
                    sizeBytes: 1024,
                  ),
                ],
              },
              <String, Object?>{
                'title': 'Raw backend v3 map list',
                'files': <Map<String, dynamic>>[
                  <String, dynamic>{
                    'id': 'f-1',
                    'originalName': 'acceptance.pdf',
                    'fileSize': 4096,
                    'fileUrl': 'https://cdn.example.com/acceptance.pdf',
                  },
                ],
              },
              <String, Object?>{
                'title': 'Single map and wrapper map',
                'files': <String, dynamic>{
                  'attachments': <Map<String, dynamic>>[
                    <String, dynamic>{'fileName': 'wrapped.docx', 'size': 512},
                  ],
                },
              },
              <String, Object?>{
                'title': 'String list filenames',
                'files': <String>['alpha.pdf', 'beta.txt'],
              },
              <String, Object?>{
                'title': 'Preformatted string',
                'files': 'manual-a.pdf, manual-b.pdf',
              },
              <String, Object?>{
                'title': 'Empty or unrelated map must degrade to empty',
                'files': <String, dynamic>{'internalFlag': true, 'count': 3},
              },
              <String, Object?>{
                'title': 'Empty list',
                'files': <Object?>[],
              },
            ],
          ),
        ],
      );

      final PrintDocument doc = const DefaultLayoutBuilder().build(
        snapshot,
        theme: offlineTheme(),
      );
      final PrintTableBlock table =
          doc.blocks.whereType<PrintTableBlock>().single;
      expect(table.rows.length, 7);

      // Row 0: List<PrintAttachmentItem> -> PrintAttachmentListCell
      final PrintCellValue c0 = table.rows[0].cells['files']!;
      expect(c0, isA<PrintAttachmentListCell>());
      expect(c0.plainText, contains('contract.pdf (20.0 KB)'));
      expect(c0.plainText, contains('quote.xlsx (1.0 KB)'));

      // Row 1: Raw backend v3 List<Map> -> PrintAttachmentListCell with originalName & fileSize
      final PrintCellValue c1 = table.rows[1].cells['files']!;
      expect(c1, isA<PrintAttachmentListCell>());
      expect(c1.plainText, 'acceptance.pdf (4.0 KB)');
      expect(c1.plainText, isNot(contains('{')));

      // Row 2: v3 wrapper Map -> PrintAttachmentListCell
      final PrintCellValue c2 = table.rows[2].cells['files']!;
      expect(c2, isA<PrintAttachmentListCell>());
      expect(c2.plainText, 'wrapped.docx (512 B)');

      // Row 3: List<String> -> PrintAttachmentListCell without fake relative URLs
      final PrintCellValue c3 = table.rows[3].cells['files']!;
      expect(c3, isA<PrintAttachmentListCell>());
      final PrintAttachmentListCell listCell3 = c3 as PrintAttachmentListCell;
      expect(listCell3.items.map((PrintAttachmentItem e) => e.name).toList(), <String>[
        'alpha.pdf',
        'beta.txt',
      ]);
      expect(listCell3.items.every((PrintAttachmentItem e) => e.url == null), isTrue);

      // Row 4: Plain string -> PrintTextCell
      final PrintCellValue c4 = table.rows[4].cells['files']!;
      expect(c4, isA<PrintTextCell>());
      expect(c4.plainText, 'manual-a.pdf, manual-b.pdf');

      // Row 5 & 6: Unrelated map & empty list -> empty text, NEVER Map.toString()
      final PrintCellValue c5 = table.rows[5].cells['files']!;
      expect(c5, isA<PrintTextCell>());
      expect(c5.plainText, isEmpty);

      final PrintCellValue c6 = table.rows[6].cells['files']!;
      expect(c6, isA<PrintTextCell>());
      expect(c6.plainText, isEmpty);

      final Uint8List pdfBytes = await const PdfDocumentEngine().build(doc);
      expect(String.fromCharCodes(pdfBytes.take(5)), '%PDF-');
    });

    test('PrintFormSubtable preserves summaries/summaryTexts through JSON & DefaultLayoutBuilder summary row', () async {
      const PrintFormSubtable subtable = PrintFormSubtable(
        id: 'server_summary_tbl',
        title: 'Authoritative Summary Table',
        columns: <PrintFormSubtableColumn>[
          PrintFormSubtableColumn(key: 'name', title: 'Item'),
          PrintFormSubtableColumn(
            key: 'qty',
            title: 'Qty',
            fieldType: PrintFieldType.number,
            enableSummary: true,
          ),
          PrintFormSubtableColumn(
            key: 'amount',
            title: 'Amount',
            fieldType: PrintFieldType.currency,
            enableSummary: true,
          ),
          PrintFormSubtableColumn(
            key: 'tax',
            title: 'Tax',
            fieldType: PrintFieldType.currency,
            enableSummary: false,
          ),
          PrintFormSubtableColumn(
            key: 'zeroCol',
            title: 'ZeroCol',
            fieldType: PrintFieldType.number,
            enableSummary: false,
          ),
        ],
        rows: <Map<String, Object?>>[
          <String, Object?>{'name': 'A', 'qty': 2, 'amount': 100, 'tax': 10, 'zeroCol': 0},
          <String, Object?>{'name': 'B', 'qty': 3, 'amount': 200, 'tax': 20, 'zeroCol': 0},
        ],
        // Server authoritative totals intentionally differ from local row sum
        summaries: <String, num>{
          'qty': 99,
          'amount': 12345.6,
          'tax': 1234.5,
          'zeroCol': 0,
        },
        summaryTexts: <String, String>{
          'qty': '99 pcs',
          'amount': 'USD 12,345.60 (Tax Incl.)',
        },
      );

      // JSON round-trip check
      final PrintFormSubtable roundTripped = PrintFormSubtable.fromJson(
        subtable.toJson(),
      );
      expect(roundTripped.summaries, <String, num>{
        'qty': 99,
        'amount': 12345.6,
        'tax': 1234.5,
        'zeroCol': 0,
      });
      expect(roundTripped.summaryTexts, <String, String>{
        'qty': '99 pcs',
        'amount': 'USD 12,345.60 (Tax Incl.)',
      });

      final PrintDocument doc = const DefaultLayoutBuilder().build(
        PrintFormSnapshot(
          id: 'summary-doc',
          title: 'Summary Doc',
          subtables: <PrintFormSubtable>[roundTripped],
        ),
        theme: offlineTheme(),
      );
      final PrintTableBlock table =
          doc.blocks.whereType<PrintTableBlock>().single;
      expect(table.showSummaryRow, isTrue);

      final Map<String, PrintTableColumn> colByKey = <String, PrintTableColumn>{
        for (final PrintTableColumn c in table.columns) c.key: c,
      };

      // summaryTexts takes precedence
      expect(colByKey['qty']!.summaryMode, PrintSummaryMode.custom);
      expect(
        PrintBlockRenderers.computeFixedPointSummary(colByKey['qty']!, table.rows),
        '99 pcs',
      );
      expect(colByKey['amount']!.summaryMode, PrintSummaryMode.custom);
      expect(
        PrintBlockRenderers.computeFixedPointSummary(
          colByKey['amount']!,
          table.rows,
        ),
        'USD 12,345.60 (Tax Incl.)',
      );

      // Numeric summaries fallback formats currency with thousands + 2 decimals
      expect(colByKey['tax']!.enableSummary, isTrue);
      expect(colByKey['tax']!.summaryMode, PrintSummaryMode.custom);
      expect(
        PrintBlockRenderers.computeFixedPointSummary(colByKey['tax']!, table.rows),
        '1,234.50',
      );

      // IO-03: numeric 0 summary preserved as '0'
      expect(colByKey['zeroCol']!.enableSummary, isTrue);
      expect(
        PrintBlockRenderers.computeFixedPointSummary(
          colByKey['zeroCol']!,
          table.rows,
        ),
        '0',
      );

      final Uint8List pdfBytes = await const PdfDocumentEngine().build(doc);
      expect(String.fromCharCodes(pdfBytes.take(5)), '%PDF-');
    });

    test('precomputed summary row renders even on empty-row subtable and respects explicit showSummaryRow=false', () async {
      const PrintFormSubtable emptyRowsWithSummary = PrintFormSubtable(
        id: 'empty_with_summary',
        title: 'Summary Only',
        columns: <PrintFormSubtableColumn>[
          PrintFormSubtableColumn(key: 'amount', title: 'Amount'),
        ],
        rows: <Map<String, Object?>>[],
        summaryTexts: <String, String>{'amount': '500.00'},
      );

      final PrintDocument docShown = const DefaultLayoutBuilder().build(
        const PrintFormSnapshot(
          id: 'empty-summary-doc',
          title: 'Empty Summary',
          subtables: <PrintFormSubtable>[emptyRowsWithSummary],
        ),
        theme: offlineTheme(),
      );
      final PrintTableBlock tableShown =
          docShown.blocks.whereType<PrintTableBlock>().single;
      expect(tableShown.showSummaryRow, isTrue);
      final Uint8List pdfBytes = await const PdfDocumentEngine().build(docShown);
      expect(String.fromCharCodes(pdfBytes.take(5)), '%PDF-');

      const PrintFormSubtable hiddenSummary = PrintFormSubtable(
        id: 'hidden_summary',
        title: 'Hidden Summary',
        columns: <PrintFormSubtableColumn>[
          PrintFormSubtableColumn(key: 'amount', title: 'Amount'),
        ],
        rows: <Map<String, Object?>>[
          <String, Object?>{'amount': 10},
        ],
        showSummaryRow: false,
        summaryTexts: <String, String>{'amount': '500.00'},
      );
      final PrintDocument docHidden = const DefaultLayoutBuilder().build(
        const PrintFormSnapshot(
          id: 'hidden-summary-doc',
          title: 'Hidden Summary',
          subtables: <PrintFormSubtable>[hiddenSummary],
        ),
        theme: offlineTheme(),
      );
      expect(
        docHidden.blocks.whereType<PrintTableBlock>().single.showSummaryRow,
        isFalse,
      );
    });

    test('PrintFieldType.richText auto-expands to 24-grid full width and preserves text safely (IO-04)', () {
      const PrintFormSnapshot snapshot = PrintFormSnapshot(
        id: 'richtext-doc',
        title: 'RichText Doc',
        fields: <PrintFormField>[
          PrintFormField(
            key: 'terms',
            label: 'Contract Terms',
            value: '<p>Clause 1</p>',
            fieldType: PrintFieldType.richText,
            span: 12,
          ),
        ],
      );
      final PrintDocument doc = const DefaultLayoutBuilder().build(
        snapshot,
        theme: offlineTheme(),
      );
      final PrintGridBlock grid = doc.blocks.whereType<PrintGridBlock>().single;
      final PrintGridItem item = grid.items.single;
      expect(item.span, 24);
      expect(item.value, isA<PrintTextCell>());
      expect(item.value.plainText, '<p>Clause 1</p>');
    });
  });
}
