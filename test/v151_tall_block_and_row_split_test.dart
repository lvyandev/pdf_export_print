import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_export_print/pdf_export_print.dart';
import 'package:pdf_export_print/pdf_widgets.dart' as pw;

String _extractPdfStreamText(Uint8List pdfBytes) {
  final String raw = String.fromCharCodes(pdfBytes);
  final StringBuffer out = StringBuffer(raw);
  final RegExp streamRe = RegExp(r'stream\r?\n([\s\S]*?)\r?\nendstream');
  for (final RegExpMatch m in streamRe.allMatches(raw)) {
    final String body = m.group(1) ?? '';
    try {
      final List<int> inflated = zlib.decode(body.codeUnits);
      out.write('\n');
      out.write(String.fromCharCodes(inflated));
    } catch (_) {
      // Skip non-Flate streams
    }
  }
  return out.toString();
}

int _countPdfPages(Uint8List pdfBytes) {
  final String raw = String.fromCharCodes(pdfBytes);
  return RegExp(r'/Type\s*/Page(?!s)\b').allMatches(raw).length;
}

PrintThemeData _asciiTheme() => PrintThemeData.erpGrid(
      regularFont: pw.Font.helvetica(),
      boldFont: pw.Font.helveticaBold(),
      titleFont: pw.Font.helveticaBold(),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('v1.5.1 tall block KeepTogether measurement and oversized row split', () {
    test(
      '5-row table with 255+ char remarks renders multi-page in portrait and landscape without PdfException',
      () async {
        final List<PrintTableRow> rows = List<PrintTableRow>.generate(
          5,
          (int i) {
            final int n = i + 1;
            final String filler = List<String>.generate(
              18,
              (int k) => 'detail line $k for monthly work report item $n.',
            ).join('\n');
            return PrintTableRow(
              cells: <String, PrintCellValue>{
                'project': PrintTextCell('PROJECT_$n'),
                'days': PrintTextCell('${n * 2}.0'),
                'remarks': PrintTextCell('ROW${n}_START\n$filler\nROW${n}_END'),
              },
            );
          },
        );

        final PrintTableBlock table = PrintTableBlock(
          id: 'month_report_items',
          title: 'Monthly Work Report Items',
          columns: const <PrintTableColumn>[
            PrintTableColumn(key: 'project', title: 'Project', widthFlex: 1.0),
            PrintTableColumn(key: 'days', title: 'Days', widthFlex: 0.6),
            PrintTableColumn(key: 'remarks', title: 'Remarks', widthFlex: 2.0),
          ],
          rows: rows,
        );

        for (final PrintOrientation orientation in <PrintOrientation>[
          PrintOrientation.portrait,
          PrintOrientation.landscape,
        ]) {
          final PrintDocument doc = PrintDocument(
            id: 'cms_month_report_${orientation.name}',
            title: 'Month Report ${orientation.name}',
            theme: _asciiTheme(),
            pageSetup: PrintPageSetup(orientation: orientation),
            blocks: <PrintBlock>[table],
          );

          final Uint8List pdfBytes = await const PdfDocumentEngine().build(doc);
          expect(String.fromCharCodes(pdfBytes.take(5)), '%PDF-');
          expect(
            _countPdfPages(pdfBytes),
            greaterThan(1),
            reason: 'Expected ${orientation.name} tall 5-row table to span pages',
          );
          final String text = _extractPdfStreamText(pdfBytes);
          expect(text, contains('pdf_export_print 1.5.1'));
          for (int n = 1; n <= 5; n++) {
            expect(text, contains('ROW${n}_START'));
            expect(text, contains('ROW${n}_END'));
          }
        }
      },
    );

    test(
      '6-row grid with long multiline text splits cleanly in portrait and landscape',
      () async {
        final List<PrintGridItem> items = List<PrintGridItem>.generate(
          6,
          (int i) {
            final int n = i + 1;
            final String body = List<String>.generate(
              16,
              (int k) => 'grid field $n paragraph $k wrapped safely across pages',
            ).join('\n');
            return PrintGridItem(
              key: 'f$n',
              label: 'Field $n',
              span: 24,
              value: PrintTextCell('GRID${n}_HEAD\n$body\nGRID${n}_TAIL'),
            );
          },
        );

        for (final PrintOrientation orientation in <PrintOrientation>[
          PrintOrientation.portrait,
          PrintOrientation.landscape,
        ]) {
          final PrintDocument doc = PrintDocument(
            id: 'tall_grid_${orientation.name}',
            title: 'Tall Grid ${orientation.name}',
            theme: _asciiTheme(),
            pageSetup: PrintPageSetup(orientation: orientation),
            blocks: <PrintBlock>[
              PrintGridBlock(
                id: 'g_tall',
                title: 'Main Grid Section',
                showTitle: true,
                items: items,
              ),
            ],
          );

          final Uint8List pdfBytes = await const PdfDocumentEngine().build(doc);
          expect(String.fromCharCodes(pdfBytes.take(5)), '%PDF-');
          expect(_countPdfPages(pdfBytes), greaterThan(1));
          final String text = _extractPdfStreamText(pdfBytes);
          for (int n = 1; n <= 6; n++) {
            expect(text, contains('GRID${n}_HEAD'));
            expect(text, contains('GRID${n}_TAIL'));
          }
        }
      },
    );

    test(
      'single-row 3500+ char cell splits across pages without loop or PdfTooBigPageException',
      () async {
        final String partA = List<String>.generate(
          55,
          (int k) => 'Section A line $k summarizing delivery progress in detail.',
        ).join('\n');
        final String partB = List<String>.generate(
          55,
          (int k) => 'Section B line $k validating cross-page continuation text.',
        ).join('\n');
        final String hugeText = 'SINGLE_HEAD\n$partA\nSINGLE_MID\n$partB\nSINGLE_TAIL';
        expect(hugeText.length, greaterThan(3500));

        for (final PrintOrientation orientation in <PrintOrientation>[
          PrintOrientation.portrait,
          PrintOrientation.landscape,
        ]) {
          final PrintDocument doc = PrintDocument(
            id: 'huge_single_row_${orientation.name}',
            title: 'Huge Single Row ${orientation.name}',
            theme: _asciiTheme(),
            pageSetup: PrintPageSetup(orientation: orientation),
            blocks: <PrintBlock>[
              PrintTableBlock(
                id: 'huge_tbl',
                title: 'Oversized Row Table',
                repeatHeader: true,
                columns: const <PrintTableColumn>[
                  PrintTableColumn(key: 'project', title: 'Project', widthFlex: 0.8),
                  PrintTableColumn(key: 'remarks', title: 'Remarks', widthFlex: 2.2),
                ],
                rows: <PrintTableRow>[
                  PrintTableRow(
                    cells: <String, PrintCellValue>{
                      'project': const PrintTextCell('ALPHA_ROW'),
                      'remarks': PrintTextCell(hugeText),
                    },
                  ),
                ],
              ),
            ],
          );

          final Uint8List pdfBytes = await const PdfDocumentEngine().build(doc);
          expect(String.fromCharCodes(pdfBytes.take(5)), '%PDF-');
          expect(_countPdfPages(pdfBytes), greaterThan(1));
          final String text = _extractPdfStreamText(pdfBytes);
          expect(text, contains('ALPHA_ROW'));
          expect(text, contains('SINGLE_HEAD'));
          expect(text, contains('SINGLE_MID'));
          expect(text, contains('SINGLE_TAIL'));
        }
      },
    );

    test(
      'oversized CJK single row with emoji surrogate pairs splits safely with bundled font',
      () async {
        final String sentence = '本月完成移动端打印插件跨页拆分与异常修复，验证通过✅🚀。';
        final String hugeCjk = List<String>.generate(140, (int i) => '$i:$sentence').join('\n');
        expect(hugeCjk.length, greaterThan(3500));

        final PrintDocument doc = PrintDocument(
          id: 'huge_cjk_emoji',
          title: '工时每月提报查看',
          blocks: <PrintBlock>[
            PrintTableBlock(
              id: 'cjk_tbl',
              title: '项目工时明细',
              columns: const <PrintTableColumn>[
                PrintTableColumn(key: 'projectName', title: '项目名称', widthFlex: 1.0),
                PrintTableColumn(key: 'reportDays', title: '提报天数', widthFlex: 0.6),
                PrintTableColumn(key: 'remarks', title: '工作内容备注', widthFlex: 2.0),
              ],
              rows: <PrintTableRow>[
                PrintTableRow(
                  cells: <String, PrintCellValue>{
                    'projectName': const PrintTextCell('移动端基础框架'),
                    'reportDays': const PrintTextCell('21.5'),
                    'remarks': PrintTextCell(hugeCjk),
                  },
                ),
              ],
            ),
          ],
        );

        final Uint8List pdfBytes = await const PdfDocumentEngine().build(doc);
        expect(String.fromCharCodes(pdfBytes.take(5)), '%PDF-');
        expect(_countPdfPages(pdfBytes), greaterThan(1));
      },
    );

    test(
      'tall approval block with 3 long opinions renders multi-page cleanly',
      () async {
        final List<PrintApprovalRecord> records = List<PrintApprovalRecord>.generate(
          3,
          (int i) {
            final int n = i + 1;
            final String opinion = List<String>.generate(
              28,
              (int k) => 'Approval node $n review item $k confirmed with notes.',
            ).join('\n');
            return PrintApprovalRecord(
              nodeName: 'Node_$n',
              approver: 'Reviewer_$n',
              actionCode: 'agree',
              opinion: 'APP${n}_HEAD\n$opinion\nAPP${n}_TAIL',
            );
          },
        );

        final PrintDocument doc = PrintDocument(
          id: 'tall_approval',
          title: 'Tall Approval',
          theme: _asciiTheme(),
          blocks: <PrintBlock>[
            PrintApprovalBlock(
              id: 'ap_1',
              title: 'Approval Records',
              records: records,
            ),
          ],
        );

        final Uint8List pdfBytes = await const PdfDocumentEngine().build(doc);
        expect(String.fromCharCodes(pdfBytes.take(5)), '%PDF-');
        expect(_countPdfPages(pdfBytes), greaterThan(1));
        final String text = _extractPdfStreamText(pdfBytes);
        for (int n = 1; n <= 3; n++) {
          expect(text, contains('APP${n}_HEAD'));
          expect(text, contains('APP${n}_TAIL'));
        }
      },
    );

    test(
      'tall footer block with long declaration and items splits safely across pages',
      () async {
        final String longItem = List<String>.generate(
          65,
          (int k) => 'Footer clause line $k binding on both signing parties.',
        ).join('\n');
        final String longDecl = List<String>.generate(
          20,
          (int k) => 'Declaration note $k archived for audit reference.',
        ).join('\n');

        final PrintDocument doc = PrintDocument(
          id: 'tall_footer',
          title: 'Tall Footer',
          theme: _asciiTheme(),
          blocks: <PrintBlock>[
            PrintFooterBlock(
              id: 'ft_1',
              columns: 2,
              outerBorderOnly: true,
              items: <PrintFooterItem>[
                PrintFooterItem(
                  key: 'terms',
                  label: 'Terms',
                  span: 2,
                  value: PrintTextCell('FOOTER_HEAD\n$longItem\nFOOTER_TAIL'),
                ),
              ],
              declarationText: 'DECL_HEAD\n$longDecl\nDECL_TAIL',
            ),
          ],
        );

        final Uint8List pdfBytes = await const PdfDocumentEngine().build(doc);
        expect(String.fromCharCodes(pdfBytes.take(5)), '%PDF-');
        expect(_countPdfPages(pdfBytes), greaterThan(1));
        final String text = _extractPdfStreamText(pdfBytes);
        expect(text, contains('FOOTER_HEAD'));
        expect(text, contains('FOOTER_TAIL'));
        expect(text, contains('DECL_HEAD'));
        expect(text, contains('DECL_TAIL'));
      },
    );

    test(
      'very long single-row document respects dynamic maxPages without TooManyPagesException',
      () async {
        final String massive = List<String>.generate(
          300,
          (int k) => 'Mass text line $k ensuring dynamic maxPages handles sparse huge text.',
        ).join('\n');

        final PrintDocument doc = PrintDocument(
          id: 'massive_max_pages',
          title: 'Massive Sparse Doc',
          theme: _asciiTheme(),
          pageSetup: const PrintPageSetup(maxPages: 2),
          blocks: <PrintBlock>[
            PrintTableBlock(
              id: 'mass_tbl',
              columns: const <PrintTableColumn>[
                PrintTableColumn(key: 'remarks', title: 'Remarks'),
              ],
              rows: <PrintTableRow>[
                PrintTableRow(
                  cells: <String, PrintCellValue>{
                    'remarks': PrintTextCell('MASS_HEAD\n$massive\nMASS_TAIL'),
                  },
                ),
              ],
            ),
          ],
        );

        final Uint8List pdfBytes = await const PdfDocumentEngine().build(doc);
        expect(String.fromCharCodes(pdfBytes.take(5)), '%PDF-');
        final String text = _extractPdfStreamText(pdfBytes);
        expect(text, contains('MASS_HEAD'));
        expect(text, contains('MASS_TAIL'));
      },
    );
  });
}
