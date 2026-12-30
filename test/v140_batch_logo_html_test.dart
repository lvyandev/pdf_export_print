import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:pdf_export_print/pdf_export_print.dart';
import 'package:pdf_export_print/ui.dart';

Future<Uint8List> _createSolidCenterPng({
  required int width,
  required int height,
  required int r,
  required int g,
  required int b,
  int fgAlpha = 255,
}) {
  final Uint8List pixels = Uint8List(width * height * 4);
  for (int y = 0; y < height; y++) {
    for (int x = 0; x < width; x++) {
      final int offset = (y * width + x) * 4;
      final bool isCenter =
          x >= width ~/ 4 &&
          x < width * 3 ~/ 4 &&
          y >= height ~/ 4 &&
          y < height * 3 ~/ 4;
      if (isCenter) {
        pixels[offset] = r;
        pixels[offset + 1] = g;
        pixels[offset + 2] = b;
        pixels[offset + 3] = fgAlpha;
      } else {
        pixels[offset] = 0;
        pixels[offset + 1] = 0;
        pixels[offset + 2] = 0;
        pixels[offset + 3] = 0;
      }
    }
  }
  return PdfRasterBase(width, height, true, pixels).toPng();
}

PrintThemeData _offlineTheme() {
  final pw.Font font = pw.Font.helvetica();
  final pw.Font bold = pw.Font.helveticaBold();
  return PrintThemeData.erpGrid().copyWith(
    regularFont: font,
    boldFont: bold,
    titleFont: bold,
  );
}

PrintDocument _buildAsciiDoc({
  required String id,
  required String title,
  required String markerText,
  PrintPageSetup pageSetup = const PrintPageSetup.a4(),
}) {
  return PrintDocument(
    id: id,
    title: title,
    theme: _offlineTheme(),
    pageSetup: pageSetup,
    blocks: <PrintBlock>[
      PrintHeaderBlock(id: 'header_$id', title: title),
      PrintGridBlock(
        id: 'grid_$id',
        items: <PrintGridItem>[
          PrintGridItem(
            key: 'marker',
            label: 'CODE',
            value: PrintTextCell(markerText),
            span: 24,
          ),
        ],
      ),
    ],
  );
}

int _countPdfPages(Uint8List pdfBytes) {
  final String latin = latin1.decode(pdfBytes, allowInvalid: true);
  return RegExp(r'/Type\s*/Page\b').allMatches(latin).length;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('P0-10: Pure Dart PdfRasterBase white transparent logo adaptation', () {
    test('recolors transparent white PNG to dark slate #1E293B while preserving alpha', () async {
      final Uint8List whiteLogo = await _createSolidCenterPng(
        width: 32,
        height: 16,
        r: 255,
        g: 255,
        b: 255,
      );

      final Uint8List? adapted =
          await PdfDocumentEngine.adaptWhiteTransparentLogoForPaper(whiteLogo);
      expect(adapted, isNotNull);
      expect(adapted!.length, greaterThan(24));

      final PdfRasterBase decoded = PdfRasterBase.fromPng(adapted);
      expect(decoded.width, 32);
      expect(decoded.height, 16);

      int transparentCount = 0;
      int opaqueCount = 0;
      double lumSum = 0;
      for (int i = 0; i < decoded.width * decoded.height * 4; i += 4) {
        final int a = decoded.pixels[i + 3];
        if (a == 0) {
          transparentCount++;
        } else {
          opaqueCount++;
          expect(decoded.pixels[i], 0x1E);
          expect(decoded.pixels[i + 1], 0x29);
          expect(decoded.pixels[i + 2], 0x3B);
          lumSum += 0.299 * decoded.pixels[i] +
              0.587 * decoded.pixels[i + 1] +
              0.114 * decoded.pixels[i + 2];
        }
      }
      expect(transparentCount, greaterThan(0));
      expect(opaqueCount, greaterThan(0));
      expect(lumSum / opaqueCount, lessThan(60.0));
    });

    test('returns null for colored/dark PNG and rejects oversized IHDR dimensions', () async {
      final Uint8List blueLogo = await _createSolidCenterPng(
        width: 24,
        height: 24,
        r: 47,
        g: 107,
        b: 255,
      );
      expect(
        await PdfDocumentEngine.adaptWhiteTransparentLogoForPaper(blueLogo),
        isNull,
      );

      // Oversized IHDR (4096 x 4096 > 2048*2048) rejected before decoding
      final Uint8List fakeBomb = Uint8List(32);
      fakeBomb.setAll(0, <int>[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
      fakeBomb.setAll(12, <int>[0x49, 0x48, 0x44, 0x52]); // IHDR
      final ByteData bd = ByteData.sublistView(fakeBomb, 16, 24);
      bd.setUint32(0, 4096, Endian.big);
      bd.setUint32(4, 4096, Endian.big);
      expect(
        await PdfDocumentEngine.adaptWhiteTransparentLogoForPaper(fakeBomb),
        isNull,
      );
    });

    test('adapts both PrintImageSource.bytes and PrintImageSource.url in PdfDocumentEngine.build', () async {
      final Uint8List whiteLogo = await _createSolidCenterPng(
        width: 32,
        height: 16,
        r: 255,
        g: 255,
        b: 255,
      );
      const PdfDocumentEngine engine = PdfDocumentEngine(isolateRowThreshold: 0);

      // 1. Memory bytes source
      final PrintDocument bytesDoc = PrintDocument(
        id: 'logo-bytes',
        title: 'Logo Bytes Doc',
        theme: _offlineTheme(),
        blocks: <PrintBlock>[
          PrintHeaderBlock(
            id: 'h1',
            title: 'Logo Bytes Doc',
            logo: PrintImageSource.bytes(whiteLogo, width: 64, height: 32),
          ),
        ],
      );
      final Uint8List bytesPdf = await engine.build(bytesDoc);
      expect(String.fromCharCodes(bytesPdf.take(5)), '%PDF-');

      // 2. Remote URL source
      final MockClient mockClient = MockClient((http.Request req) async {
        return http.Response.bytes(whiteLogo, 200);
      });
      final PdfImageLoader loader = PdfImageLoader(client: mockClient);
      addTearDown(loader.dispose);
      final PrintDocument urlDoc = PrintDocument(
        id: 'logo-url',
        title: 'Logo URL Doc',
        theme: _offlineTheme(),
        blocks: const <PrintBlock>[
          PrintHeaderBlock(
            id: 'h2',
            title: 'Logo URL Doc',
            logo: PrintImageSource.url(
              'https://example.com/white-logo.png',
              width: 64,
              height: 32,
            ),
          ),
        ],
      );
      final Uint8List urlPdf = await engine.build(urlDoc, imageLoader: loader);
      expect(String.fromCharCodes(urlPdf.take(5)), '%PDF-');
    });
  });

  group('P0-9: PdfDocumentEngine.buildBatch fast path & IO-05 fault isolation', () {
    test('optimistic fast path succeeds for normal batch', () async {
      final List<PrintDocument> docs = <PrintDocument>[
        _buildAsciiDoc(id: 'b1', title: 'Order 1', markerText: 'BATCH_ONE'),
        _buildAsciiDoc(id: 'b2', title: 'Order 2', markerText: 'BATCH_TWO'),
        _buildAsciiDoc(id: 'b3', title: 'Order 3', markerText: 'BATCH_THREE'),
      ];

      final BatchPrintResult res = await const PdfDocumentEngine().buildBatch(
        docs,
        batchTitle: 'Merged Batch',
      );
      expect(res.isComplete, isTrue);
      expect(res.totalCount, 3);
      expect(res.succeededIds, <String>['b1', 'b2', 'b3']);
      expect(res.failures, isEmpty);
      expect(res.hasPdf, isTrue);
      expect(String.fromCharCodes(res.pdfBytes!.take(5)), '%PDF-');
      expect(_countPdfPages(res.pdfBytes!), 3);
    });

    test('falls back to per-document isolation on save() failure and preserves IO-05', () async {
      final PrintDocument ok1 = _buildAsciiDoc(
        id: 'ok-1',
        title: 'Healthy 1',
        markerText: 'OK_ONE',
      );
      // Invalid Code128 non-ASCII payload triggers render/save failure during pdf.save() fast path
      final PrintDocument brokenRender = PrintDocument(
        id: 'broken-barcode',
        title: 'Invalid Barcode Doc',
        theme: _offlineTheme(),
        blocks: const <PrintBlock>[
          PrintGridBlock(
            id: 'g_bad',
            items: <PrintGridItem>[
              PrintGridItem(
                key: 'bc',
                label: 'BAD',
                value: PrintBarcodeCell(
                  PrintBarcodeSpec(
                    type: PrintBarcodeType.code128,
                    data: '非法中文CODE128',
                    width: 120,
                    height: 40,
                  ),
                ),
                span: 24,
              ),
            ],
          ),
        ],
      );
      final PrintDocument emptyDoc = PrintDocument(
        id: 'empty-doc',
        title: 'Empty Doc',
        theme: _offlineTheme(),
        blocks: const <PrintBlock>[],
      );
      final PrintDocument ok2 = _buildAsciiDoc(
        id: 'ok-2',
        title: 'Healthy 2',
        markerText: 'OK_TWO',
      );

      final BatchPrintResult res = await const PdfDocumentEngine().buildBatch(
        <PrintDocument>[ok1, brokenRender, emptyDoc, ok2],
      );

      expect(res.isPartial, isTrue);
      expect(res.totalCount, 4);
      expect(res.succeededIds, <String>['ok-1', 'ok-2']);
      expect(res.failures.length, 2);
      expect(
        res.failures.map((BatchPrintItemFailure f) => f.documentId).toList(),
        <String>['broken-barcode', 'empty-doc'],
      );
      expect(res.hasPdf, isTrue);
      expect(String.fromCharCodes(res.pdfBytes!.take(5)), '%PDF-');
      expect(_countPdfPages(res.pdfBytes!), 2);
    });
  });

  group('P0-9: PrintPreviewStudio batch merged export/print & index clamping', () {
    testWidgets('batch 2-doc studio shows dual menu options and exports merged PDF', (
      WidgetTester tester,
    ) async {
      final PrintDocument doc1 = _buildAsciiDoc(
        id: 'doc-1',
        title: 'Order A',
        markerText: 'DOC_A',
      );
      final PrintDocument doc2 = _buildAsciiDoc(
        id: 'doc-2',
        title: 'Order B',
        markerText: 'DOC_B',
      );

      BatchPrintResult? batchShareResult;
      List<PrintDocument>? batchShareDocs;
      Uint8List? singleShareBytes;
      PrintDocument? singleShareDoc;

      tester.view.physicalSize = const Size(1000, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          home: PrintPreviewStudio(
            document: doc1,
            batchDocuments: <PrintDocument>[doc1, doc2],
            localizations: const PrintStudioLocalizations.zh(),
            debounceDuration: Duration.zero,
            onShareBatch: (BatchPrintResult res, List<PrintDocument> docs) {
              batchShareResult = res;
              batchShareDocs = docs;
            },
            onShare: (Uint8List bytes, PrintDocument doc) {
              singleShareBytes = bytes;
              singleShareDoc = doc;
            },
            previewBuilder: (
              BuildContext _,
              Future<Uint8List> Function() _,
              PrintDocument doc,
              PrintPageSetup _,
            ) => Center(child: Text('PREVIEW:${doc.id}')),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open Export popup menu
      await tester.tap(find.text('导出 PDF'));
      await tester.pumpAndSettle();
      expect(find.text('导出全部 2 份（合并 PDF）'), findsOneWidget);
      expect(find.text('仅导出当前单据'), findsOneWidget);

      // Select merged export
      await tester.tap(find.text('导出全部 2 份（合并 PDF）'));
      await tester.pumpAndSettle();

      expect(batchShareResult, isNotNull);
      expect(batchShareResult!.isComplete, isTrue);
      expect(batchShareResult!.succeededIds, <String>['doc-1', 'doc-2']);
      expect(batchShareResult!.hasPdf, isTrue);
      expect(String.fromCharCodes(batchShareResult!.pdfBytes!.take(5)), '%PDF-');
      expect(_countPdfPages(batchShareResult!.pdfBytes!), 2);
      expect(batchShareDocs?.length, 2);
      expect(singleShareBytes, isNull);

      // Open Export menu again and choose current only
      await tester.tap(find.text('导出 PDF'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('仅导出当前单据'));
      await tester.pumpAndSettle();

      expect(singleShareDoc?.id, 'doc-1');
      expect(String.fromCharCodes(singleShareBytes!.take(5)), '%PDF-');
      expect(_countPdfPages(singleShareBytes!), 1);
    });

    testWidgets('falls back to onPrint when onPrintBatch is omitted and clamps shrunk batchDocuments', (
      WidgetTester tester,
    ) async {
      final PrintDocument doc1 = _buildAsciiDoc(
        id: 'd1',
        title: 'Doc 1',
        markerText: 'ONE',
      );
      final PrintDocument doc2 = _buildAsciiDoc(
        id: 'd2',
        title: 'Doc 2',
        markerText: 'TWO',
      );

      Uint8List? printedBytes;
      PrintDocument? printedSummaryDoc;

      tester.view.physicalSize = const Size(1000, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      Widget buildApp(List<PrintDocument> docs) {
        return MaterialApp(
          home: PrintPreviewStudio(
            document: docs.first,
            batchDocuments: docs,
            localizations: const PrintStudioLocalizations.zh(),
            debounceDuration: Duration.zero,
            onPrint: (Uint8List bytes, PrintDocument doc) {
              printedBytes = bytes;
              printedSummaryDoc = doc;
            },
            previewBuilder: (
              BuildContext _,
              Future<Uint8List> Function() _,
              PrintDocument doc,
              PrintPageSetup _,
            ) => Center(child: Text('VIEW:${doc.id}')),
          ),
        );
      }

      await tester.pumpWidget(buildApp(<PrintDocument>[doc1, doc2]));
      await tester.pumpAndSettle();

      // Navigate to index 1
      await tester.tap(find.byIcon(Icons.chevron_right));
      await tester.pumpAndSettle();
      expect(find.text('VIEW:d2'), findsOneWidget);

      // Trigger print all via onPrint fallback
      await tester.tap(find.text('打印'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('打印全部 2 份（合并 PDF）'));
      await tester.pumpAndSettle();

      expect(printedBytes, isNotNull);
      expect(String.fromCharCodes(printedBytes!.take(5)), '%PDF-');
      expect(_countPdfPages(printedBytes!), 2);
      expect(printedSummaryDoc?.metadata['batchTotalCount'], 2);

      // Shrink batchDocuments from 2 to 1 while at index 1: must clamp cleanly without RangeError
      await tester.pumpWidget(buildApp(<PrintDocument>[doc1]));
      await tester.pumpAndSettle();
      expect(find.text('VIEW:d1'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('P1-6: HtmlTemplateCompiler security, deep nested tables, tall media & PrintPageSetup offsets', () {
    test('strips <style>/<script>/<head> tags and blocks unsafe image src protocols', () async {
      const String html = '''
        <head>
          <title>SECRET_META_TITLE</title>
          <style>.bad { color: #ff0000; font-size: 99px; }</style>
        </head>
        <script>window.alert("XSS_PAYLOAD")</script>
        <p>VISIBLE_BODY_TEXT<style>.inline_bad{display:none}</style><script>evil()</script></p>
        <img src="javascript:alert(1)" />
        <img src="vbscript:msgbox(1)" />
        <img src="file:///etc/passwd" />
        <img src="data:text/html,<script>1</script>" />
        <img src="https://example.com/safe.png" width="40" height="20" />
      ''';

      const HtmlTemplateCompiler compiler = HtmlTemplateCompiler();
      final PrintRichHtmlBlock block = compiler.compileBlock(
        html,
        const HtmlTemplateCompileContext(printData: <String, dynamic>{}),
      );

      final StringBuffer allText = StringBuffer();
      final List<String> imageUrls = <String>[];
      void inspectBlock(PrintBlock b) {
        if (b is PrintParagraphBlock) {
          for (final PrintRichSpan s in b.spans) {
            allText.write(s.text);
          }
        } else if (b is PrintSpanGridBlock) {
          for (final PrintSpanGridRow r in b.rows) {
            for (final PrintSpanGridCell c in r.cells) {
              allText.write(c.value.plainText);
              final PrintCellValue val = c.value;
              if (val is PrintImageCell) {
                for (final PrintImageSource src in val.images) {
                  if (src.url != null) imageUrls.add(src.url!);
                }
              }
              if (c.nestedBlocks != null) {
                for (final PrintBlock nb in c.nestedBlocks!) {
                  inspectBlock(nb);
                }
              }
            }
          }
        } else if (b is PrintRichHtmlBlock) {
          for (final PrintBlock child in b.blocks) {
            inspectBlock(child);
          }
        }
      }

      inspectBlock(block);
      final String combined = allText.toString();
      expect(combined, contains('VISIBLE_BODY_TEXT'));
      expect(combined, isNot(contains('SECRET_META_TITLE')));
      expect(combined, isNot(contains('XSS_PAYLOAD')));
      expect(combined, isNot(contains('font-size: 99px')));
      expect(combined, isNot(contains('inline_bad')));
      expect(combined, isNot(contains('evil()')));
      expect(imageUrls, <String>['https://example.com/safe.png']);

      final Uint8List pdfBytes = await const PdfDocumentEngine().build(
        PrintDocument(
          id: 'html-safe',
          title: 'HTML Safe',
          theme: _offlineTheme(),
          blocks: <PrintBlock>[block],
        ),
      );
      expect(String.fromCharCodes(pdfBytes.take(5)), '%PDF-');
    });

    test('compiles deep nested table inside <td><div><table>...</table></div></td>', () async {
      const String html = '''
        <table border="1">
          <tr>
            <td>OUTER_LEFT</td>
            <td>
              <div class="wrapper">
                <table border="1">
                  <tr>
                    <td>INNER_CELL_A</td>
                    <td>INNER_CELL_B</td>
                  </tr>
                </table>
              </div>
            </td>
          </tr>
        </table>
      ''';

      final PrintRichHtmlBlock rich = const HtmlTemplateCompiler().compileBlock(
        html,
        const HtmlTemplateCompileContext(printData: <String, dynamic>{}),
      );
      final PrintSpanGridBlock outerTable =
          rich.blocks.whereType<PrintSpanGridBlock>().first;
      final PrintSpanGridCell secondCell = outerTable.rows.first.cells[1];
      expect(secondCell.nestedBlocks, isNotNull);
      expect(secondCell.nestedBlocks, isNotEmpty);

      final List<PrintSpanGridBlock> innerTables =
          secondCell.nestedBlocks!.whereType<PrintSpanGridBlock>().toList();
      expect(innerTables, hasLength(1));
      expect(innerTables.first.rows.first.cells[0].value.plainText, 'INNER_CELL_A');
      expect(innerTables.first.rows.first.cells[1].value.plainText, 'INNER_CELL_B');

      final Uint8List pdfBytes = await const PdfDocumentEngine().build(
        PrintDocument(
          id: 'deep-nested',
          title: 'Deep Nested Table',
          theme: _offlineTheme(),
          blocks: <PrintBlock>[rich],
        ),
      );
      expect(String.fromCharCodes(pdfBytes.take(5)), '%PDF-');
    });

    test('clamps ultra-tall images & barcodes without throwing TooManyPagesException', () async {
      final Uint8List samplePng = await _createSolidCenterPng(
        width: 20,
        height: 40,
        r: 47,
        g: 107,
        b: 255,
      );

      final PrintDocument doc = PrintDocument(
        id: 'tall-media',
        title: 'Tall Media Guard',
        theme: _offlineTheme(),
        pageSetup: const PrintPageSetup.a4(maxPages: 5),
        blocks: <PrintBlock>[
          PrintGridBlock(
            id: 'media_grid',
            items: <PrintGridItem>[
              PrintGridItem(
                key: 'huge_img',
                label: 'HUGE_IMG',
                value: PrintImageCell(
                  <PrintImageSource>[
                    PrintImageSource.bytes(
                      samplePng,
                      width: 120,
                      height: 4800,
                    ),
                  ],
                  maxHeight: 4800,
                ),
                span: 24,
              ),
              const PrintGridItem(
                key: 'huge_qr',
                label: 'HUGE_QR',
                value: PrintBarcodeCell(
                  PrintBarcodeSpec(
                    type: PrintBarcodeType.qrCode,
                    data: 'TALL-QR-GUARD',
                    width: 120,
                    height: 3600,
                  ),
                ),
                span: 24,
              ),
            ],
          ),
        ],
      );

      final Uint8List pdfBytes = await const PdfDocumentEngine().build(doc);
      expect(String.fromCharCodes(pdfBytes.take(5)), '%PDF-');
    });

    test('PrintPageSetup offsetXMm & offsetYMm roundtrips JSON and shifts page format', () async {
      const PrintPageSetup setup = PrintPageSetup.a4(
        margins: PrintPageMargins.all(12),
        offsetXMm: 3.0,
        offsetYMm: -2.0,
      );

      final Map<String, dynamic> json = setup.toJson();
      expect(json['offsetXMm'], 3.0);
      expect(json['offsetYMm'], -2.0);

      final PrintPageSetup restored = PrintPageSetup.fromJson(json);
      expect(restored, setup);
      expect(restored.hashCode, setup.hashCode);

      final PdfPageFormat fmt = restored.toPdfPageFormat();
      expect(fmt.marginLeft, closeTo(15.0 * PdfPageFormat.mm, 0.01));
      expect(fmt.marginRight, closeTo(9.0 * PdfPageFormat.mm, 0.01));
      expect(fmt.marginTop, closeTo(10.0 * PdfPageFormat.mm, 0.01));
      expect(fmt.marginBottom, closeTo(14.0 * PdfPageFormat.mm, 0.01));

      final Uint8List pdfBytes = await const PdfDocumentEngine().build(
        _buildAsciiDoc(
          id: 'offset-doc',
          title: 'Voucher Offset',
          markerText: 'OFFSET_OK',
          pageSetup: restored,
        ),
      );
      expect(String.fromCharCodes(pdfBytes.take(5)), '%PDF-');
    });
  });

  group('P1-6: PrintStudioLocalizations coverage & 320x640 @ 2.0x batch zero overflow', () {
    test('localizes banners, watermark default & batch menu items with overrideResolver', () {
      const PrintStudioLocalizations zh = PrintStudioLocalizations.zh();
      const PrintStudioLocalizations en = PrintStudioLocalizations.en();
      final PrintStudioLocalizations custom = PrintStudioLocalizations.zh(
        overrideResolver: (String key, String fallback) {
          if (key == 'defaultWatermarkText') return '自定义保密水印';
          if (key == 'exportAllMerged') return '合并导出全部 {count} 单';
          return null;
        },
      );

      expect(zh.defaultWatermarkText, '内部单据 · 严禁外传');
      expect(en.defaultWatermarkText, 'INTERNAL · DO NOT DISTRIBUTE');
      expect(custom.defaultWatermarkText, '自定义保密水印');

      expect(zh.exportAllMerged(3), '导出全部 3 份（合并 PDF）');
      expect(en.exportAllMerged(3), 'Export All 3 (Merged PDF)');
      expect(custom.exportAllMerged(3), '合并导出全部 3 单');

      expect(zh.printAllMerged(2), '打印全部 2 份（合并 PDF）');
      expect(en.printAllMerged(2), 'Print All 2 (Merged PDF)');
      expect(zh.largeTableSampledBanner(50, 120), contains('120'));
      expect(en.largeTableSampledBanner(50, 120), contains('50 of 120'));
      expect(zh.wideTableHintBanner(15), contains('15'));
      expect(en.wideTableHintBanner(15), contains('15 cols'));
    });

    for (final Brightness brightness in <Brightness>[
      Brightness.light,
      Brightness.dark,
    ]) {
      testWidgets(
        'batch 2-doc studio with banners renders cleanly at 320x640 @ 2.0x (${brightness.name})',
        (WidgetTester tester) async {
          final List<PrintTableColumn> wideCols = List<PrintTableColumn>.generate(
            14,
            (int i) => PrintTableColumn(key: 'c$i', title: 'Col$i'),
          );
          final List<PrintTableRow> manyRows = List<PrintTableRow>.generate(
            90,
            (int r) => PrintTableRow(
              cells: <String, PrintCellValue>{
                for (int c = 0; c < 14; c++) 'c$c': PrintTextCell('v$r-$c'),
              },
            ),
          );

          PrintDocument buildHeavyDoc(String id, String title) => PrintDocument(
            id: id,
            title: title,
            theme: _offlineTheme(),
            blocks: <PrintBlock>[
              PrintHeaderBlock(id: 'h_$id', title: title),
              PrintTableBlock(
                id: 't_$id',
                title: 'Heavy Table',
                columns: wideCols,
                rows: manyRows,
              ),
            ],
          );

          final PrintDocument d1 = buildHeavyDoc('hd1', '批量重表一');
          final PrintDocument d2 = buildHeavyDoc('hd2', '批量重表二');

          final PrintStudioLocalizations l10n = PrintStudioLocalizations.zh(
            overrideResolver: (String key, String fallback) {
              if (key == 'wideTableHintBanner') return 'CUSTOM_WIDE_{cols}';
              if (key == 'largeTableSampledBanner') {
                return 'CUSTOM_SAMPLE_{sampled}/{total}';
              }
              return null;
            },
          );

          tester.view.physicalSize = const Size(320, 640);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);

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
                document: d1,
                batchDocuments: <PrintDocument>[d1, d2],
                localizations: l10n,
                debounceDuration: Duration.zero,
                previewBuilder: (
                  BuildContext _,
                  Future<Uint8List> Function() _,
                  PrintDocument doc,
                  PrintPageSetup _,
                ) => Center(child: Text('HEAVY:${doc.id}')),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('CUSTOM_SAMPLE_50/90'), findsOneWidget);
          expect(find.text('CUSTOM_WIDE_14'), findsOneWidget);

          // Open narrow bottom bar batch export popup menu
          await tester.tap(find.text('导出'));
          await tester.pumpAndSettle();
          expect(find.text('导出全部 2 份（合并 PDF）'), findsOneWidget);
          expect(find.text('仅导出当前单据'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }
  });
}
