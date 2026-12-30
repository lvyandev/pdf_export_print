import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:pdf_export_print/pdf_export_print.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const String tinySvgDataUri =
      'data:image/svg+xml;utf8,<svg xmlns="http://www.w3.org/2000/svg" width="32" height="16"><rect width="32" height="16" fill="#2F6BFF"/></svg>';

  PrintDocument buildRichDocument(PrintThemeData theme, {int tableRowCount = 4}) {
    return PrintDocument(
      id: 'doc-${theme.preset.name}',
      title: '企业单据综合测试 (${theme.name})',
      theme: theme,
      pageSetup: const PrintPageSetup.a4(),
      chrome: const PrintPageChrome(
        header: PrintHeaderFooterSlot(
          left: '{title}',
          right: '打印人：{userName}',
        ),
        showPageNumbers: true,
        pageNumberTemplate: '第 {page} / {pages} 页',
        watermark: PrintWatermarkConfig(
          enabled: true,
          text: '内部机密 · {userName}',
          secondaryText: '{printTime}',
        ),
        variables: <String, String>{
          'userName': '测试员',
          'printTime': '2026-12-29 16:00',
        },
      ),
      blocks: <PrintBlock>[
        const PrintHeaderBlock(
          id: 'header',
          logo: PrintImageSource.url(tinySvgDataUri, width: 64, height: 24),
          companyName: '某某集团有限公司',
          title: '采购入库单',
          subtitle: 'NO. RK-2026-1229',
          barcode: PrintBarcodeSpec.qr('RK-2026-1229', size: 48),
        ),
        const PrintSectionBlock(id: 'sec_main', title: '基础信息'),
        const PrintGridBlock(
          id: 'main_grid',
          items: <PrintGridItem>[
            PrintGridItem(
              key: 'warehouse',
              label: '仓库',
              value: PrintTextCell('华东一号仓'),
              span: 8,
            ),
            PrintGridItem(
              key: 'zeroQty',
              label: '退货数',
              value: PrintNumberCell(0),
              span: 8,
            ),
            PrintGridItem(
              key: 'urgent',
              label: '是否紧急',
              value: PrintTextCell('否'),
              span: 8,
            ),
            PrintGridItem(
              key: 'remark',
              label: '备注说明',
              value: PrintTextCell('验收合格，准予入库。'),
              span: 24,
            ),
          ],
        ),
        PrintTableBlock(
          id: 'sub_items',
          title: '入库明细（双层表头+定点合计）',
          headerGroups: const <PrintTableHeaderGroup>[
            PrintTableHeaderGroup(
              title: '数量与金额',
              columnKeys: <String>['qty', 'amount'],
            ),
          ],
          columns: const <PrintTableColumn>[
            PrintTableColumn(key: 'name', title: '品名', widthFlex: 2),
            PrintTableColumn(
              key: 'qty',
              title: '数量',
              alignment: PrintTextAlignment.right,
              enableSummary: true,
              summaryPrecision: 0,
            ),
            PrintTableColumn(
              key: 'amount',
              title: '金额',
              alignment: PrintTextAlignment.right,
              enableSummary: true,
              summaryPrecision: 2,
            ),
          ],
          rows: List<PrintTableRow>.generate(tableRowCount, (int i) {
            return PrintTableRow(
              cells: <String, PrintCellValue>{
                'name': PrintTextCell('标准物料 #${i + 1}'),
                'qty': const PrintNumberCell(1),
                'amount': PrintNumberCell(i.isEven ? 0.1 : 0.2, decimals: 2),
              },
              rawValues: <String, Object?>{
                'qty': 1,
                'amount': i.isEven ? 0.1 : 0.2,
              },
            );
          }),
          showSummaryRow: true,
        ),
        const PrintGalleryBlock(
          id: 'gallery',
          attachments: <PrintAttachmentItem>[
            PrintAttachmentItem(name: '现场图.svg', url: tinySvgDataUri),
            PrintAttachmentItem(
              name: '质检报告.pdf',
              sizeBytes: 245760,
              mimeType: 'application/pdf',
            ),
          ],
        ),
        const PrintApprovalBlock(
          id: 'approval',
          records: <PrintApprovalRecord>[
            PrintApprovalRecord(
              nodeName: '仓管验收',
              approver: '赵六',
              time: '2026-12-29 15:30:00',
              actionCode: 1,
              opinion: '实收无误',
              signature: PrintImageSource.url(tinySvgDataUri),
            ),
          ],
        ),
        const PrintFooterBlock(
          id: 'footer',
          items: <PrintFooterItem>[
            PrintFooterItem(key: 'maker', label: '制单', value: PrintTextCell('张三')),
            PrintFooterItem(key: 'checker', label: '复核', value: PrintTextCell('李四')),
            PrintFooterItem(key: 'keeper', label: '保管', value: PrintTextCell('赵六')),
          ],
          declarationText: '本单据由系统自动生成，涂改无效。',
        ),
      ],
    );
  }

  group('PdfDocumentEngine, Themes & SpanGridRenderer', () {
    test('all 4 enterprise themes render valid %PDF- bytes offline', () async {
      const PdfDocumentEngine engine = PdfDocumentEngine();
      for (final PrintThemePreset preset in PrintThemePreset.values) {
        final Uint8List bytes = await engine.build(
          buildRichDocument(PrintThemeData.fromPreset(preset)),
        );
        expect(bytes.length, greaterThan(1500), reason: 'theme=${preset.name}');
        expect(String.fromCharCodes(bytes.sublist(0, 5)), '%PDF-');
      }
    });

    test('multi-page table repeats merged header and computes exact fixed-point summary (0.1 + 0.2 == 0.30)', () async {
      final PrintTableColumn amountCol = const PrintTableColumn(
        key: 'amount',
        title: '金额',
        enableSummary: true,
        summaryPrecision: 2,
      );
      final String sum = PrintBlockRenderers.computeFixedPointSummary(
        amountCol,
        const <PrintTableRow>[
          PrintTableRow(
            cells: <String, PrintCellValue>{'amount': PrintNumberCell(0.1)},
            rawValues: <String, Object?>{'amount': 0.1},
          ),
          PrintTableRow(
            cells: <String, PrintCellValue>{'amount': PrintNumberCell(0.2)},
            rawValues: <String, Object?>{'amount': 0.2},
          ),
        ],
      );
      expect(sum, '0.30');

      // 60 行触发真实跨页分页与跨页重复表头
      final Uint8List bytes = await const PdfDocumentEngine().build(
        buildRichDocument(PrintThemeData.erpGrid(), tableRowCount: 60),
      );
      expect(String.fromCharCodes(bytes.sublist(0, 5)), '%PDF-');
      // PDF 中至少包含多个 /Type /Page 对象
      final String ascii = latin1.decode(bytes, allowInvalid: true);
      expect(RegExp(r'/Type\s*/Page\b').allMatches(ascii).length, greaterThanOrEqualTo(2));
    });

    test('SpanGridRenderer handles arbitrary colspan & rowspan layout and renders cleanly', () async {
      const PrintSpanGridBlock complexGrid = PrintSpanGridBlock(
        id: 'complex_span',
        columnWeights: <double>[1, 2, 1, 2],
        rows: <PrintSpanGridRow>[
          PrintSpanGridRow(
            isHeader: true,
            cells: <PrintSpanGridCell>[
              PrintSpanGridCell(
                value: PrintTextCell('跨两行标题', bold: true),
                rowSpan: 2,
                isHeader: true,
              ),
              PrintSpanGridCell(
                value: PrintTextCell('合并三列组头', bold: true),
                colSpan: 3,
                isHeader: true,
              ),
            ],
          ),
          PrintSpanGridRow(
            isHeader: true,
            cells: <PrintSpanGridCell>[
              PrintSpanGridCell(value: PrintTextCell('子列A'), isHeader: true),
              PrintSpanGridCell(value: PrintTextCell('子列B'), isHeader: true),
              PrintSpanGridCell(value: PrintTextCell('子列C'), isHeader: true),
            ],
          ),
          PrintSpanGridRow(
            cells: <PrintSpanGridCell>[
              PrintSpanGridCell(value: PrintTextCell('左侧纵向合并'), rowSpan: 2),
              PrintSpanGridCell(value: PrintTextCell('R1C2')),
              PrintSpanGridCell(value: PrintTextCell('R1C3-C4'), colSpan: 2),
            ],
          ),
          PrintSpanGridRow(
            cells: <PrintSpanGridCell>[
              PrintSpanGridCell(value: PrintTextCell('R2C2')),
              PrintSpanGridCell(value: PrintTextCell('R2C3')),
              PrintSpanGridCell(value: PrintTextCell('R2C4')),
            ],
          ),
        ],
      );

      final plan = SpanGridRenderer.layoutBands(complexGrid.rows);
      expect(plan.columnCount, 4);
      expect(plan.bands.length, 2); // band 0: rows 0..1 (header), band 1: rows 2..3
      expect(plan.bands[0].isHeader, isTrue);
      expect(plan.bands[1].rowCount, 2);

      final PrintDocument doc = PrintDocument(
        id: 'span-test',
        title: '合并单元格测试',
        blocks: const <PrintBlock>[complexGrid],
      );
      final Uint8List bytes = await const PdfDocumentEngine().build(doc);
      expect(String.fromCharCodes(bytes.sublist(0, 5)), '%PDF-');
    });

    test('IO-05: buildBatch returns complete / partial / failed with isolated error details', () async {
      const PdfDocumentEngine engine = PdfDocumentEngine();
      final PrintDocument good1 = buildRichDocument(PrintThemeData.minimal());
      final PrintDocument good2 = buildRichDocument(PrintThemeData.cleanDetail());
      final PrintDocument broken = PrintDocument(
        id: 'broken-doc',
        title: '空单据(失败项)',
        blocks: const <PrintBlock>[],
      );

      // 1. 全部成功
      final BatchPrintResult allOk = await engine.buildBatch(<PrintDocument>[good1, good2]);
      expect(allOk.status, BatchPrintStatus.complete);
      expect(allOk.isComplete, isTrue);
      expect(allOk.succeededIds, <String>[good1.id, good2.id]);
      expect(allOk.failures, isEmpty);
      expect(allOk.hasPdf, isTrue);

      // 2. 部分失败（绝不伪装成 complete）
      final BatchPrintResult partial = await engine.buildBatch(
        <PrintDocument>[good1, broken, good2],
      );
      expect(partial.status, BatchPrintStatus.partial);
      expect(partial.isPartial, isTrue);
      expect(partial.succeededIds, <String>[good1.id, good2.id]);
      expect(partial.failures.length, 1);
      expect(partial.failures.first.documentId, 'broken-doc');
      expect(partial.failures.first.index, 1);
      expect(partial.hasPdf, isTrue);

      // 3. 全部失败
      final BatchPrintResult failed = await engine.buildBatch(<PrintDocument>[broken]);
      expect(failed.status, BatchPrintStatus.failed);
      expect(failed.isFailed, isTrue);
      expect(failed.pdfBytes, isNull);
      expect(failed.failures.length, 1);
    });
  });

  group('PdfFontRegistry race & custom font skip', () {
    tearDown(PdfFontRegistry.resetForTesting);

    test('skips built-in font loading when theme supplies full custom fonts', () async {
      PdfFontRegistry.resetForTesting();
      int loaderCalls = 0;
      PdfFontRegistry.registerFontLoader((int weight) async {
        loaderCalls++;
        return null;
      });

      final pw.Font courier = pw.Font.courier();
      final PrintDocument doc = PrintDocument(
        id: 'custom-font-doc',
        title: 'Custom Font Doc',
        theme: PrintThemeData.minimal(
          regularFont: courier,
          boldFont: courier,
          titleFont: courier,
        ),
        blocks: const <PrintBlock>[
          PrintHeaderBlock(id: 'h', title: 'ASCII Title'),
        ],
      );

      final Uint8List bytes = await const PdfDocumentEngine().build(doc);
      expect(String.fromCharCodes(bytes.sublist(0, 5)), '%PDF-');
      expect(loaderCalls, 0);
    });

    test('releaseFonts protects against in-flight loader race condition', () async {
      PdfFontRegistry.resetForTesting();
      final Completer<ByteData?> gate = Completer<ByteData?>();
      PdfFontRegistry.registerFontLoader((int weight) => gate.future);

      final Future<void> firstLoad = PdfFontRegistry.ensureLoaded();
      PdfFontRegistry.releaseFonts();
      gate.complete(null);
      await firstLoad;

      expect(PdfFontRegistry.isInitialized, isFalse);
    });
  });

  group('PdfImageLoader limits, LRU, headers & SVG detection', () {
    test('enforces maxImageBytes, LRU maxTotalCacheBytes, headers & preprocessor', () async {
      // 精确 60 字节的合法 SVG 图像载荷（满足魔数与解析校验）
      final Uint8List valid60 = Uint8List.fromList(
        utf8.encode('<svg xmlns="http://www.w3.org/2000/svg" width="1"><g/></svg>'),
      );
      expect(valid60.length, 60);

      final List<Map<String, String>> capturedHeaders = <Map<String, String>>[];
      final MockClient mockClient = MockClient((http.Request req) async {
        capturedHeaders.add(Map<String, String>.from(req.headers));
        if (req.url.path == '/too-big.svg') {
          final Uint8List bigSvg = Uint8List.fromList(
            utf8.encode('<svg xmlns="http://www.w3.org/2000/svg">${' ' * 160}</svg>'),
          );
          return http.Response.bytes(bigSvg, 200);
        }
        return http.Response.bytes(valid60, 200);
      });

      final PdfImageLoader loader = PdfImageLoader(
        client: mockClient,
        maxImageBytes: 100,
        maxTotalCacheBytes: 100,
        headers: const <String, String>{'Authorization': 'Bearer test-token'},
        imagePreprocessor: (Uint8List bytes) => bytes,
      );

      // 超出单图限制被拒绝
      final Uint8List? rejected = await loader.load('https://cdn.test/too-big.svg');
      expect(rejected, isNull);
      expect(capturedHeaders.first['Authorization'], 'Bearer test-token');

      // 写入两张 60B 图片触发 100B 总缓存 LRU 淘汰
      final Uint8List? first = await loader.load('https://cdn.test/img1.svg');
      expect(first?.length, 60);
      expect(loader.cachedBytes, 60);

      final Uint8List? second = await loader.load('https://cdn.test/img2.svg');
      expect(second?.length, 60);
      expect(loader.cachedBytes, 60);
      expect(loader.getCached('https://cdn.test/img1.svg'), isNull);
      expect(loader.getCached('https://cdn.test/img2.svg'), isNotNull);

      loader.dispose();
    });

    test('detects SVG zero-copy via header bytes and URL', () {
      final Uint8List svgBytes = Uint8List.fromList(
        utf8.encode('  <?xml version="1.0"?><svg></svg>'),
      );
      expect(PdfImageLoader.isSvg('https://x.test/file', svgBytes), isTrue);
      expect(PdfImageLoader.isSvg('https://x.test/icon.svg', Uint8List(0)), isTrue);
      expect(
        PdfImageLoader.isSvg('https://x.test/a.png', Uint8List.fromList(<int>[137, 80, 78, 71])),
        isFalse,
      );
    });
  });
}
