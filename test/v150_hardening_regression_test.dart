import 'dart:async';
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

Future<Uint8List> _createTransparentWhitePng({
  int width = 24,
  int height = 12,
}) {
  final Uint8List pixels = Uint8List(width * height * 4);
  for (int y = 0; y < height; y++) {
    for (int x = 0; x < width; x++) {
      final int offset = (y * width + x) * 4;
      final bool center =
          x >= width ~/ 4 &&
          x < width * 3 ~/ 4 &&
          y >= height ~/ 4 &&
          y < height * 3 ~/ 4;
      if (center) {
        pixels[offset] = 255;
        pixels[offset + 1] = 255;
        pixels[offset + 2] = 255;
        pixels[offset + 3] = 255;
      }
    }
  }
  return PdfRasterBase(width, height, true, pixels).toPng();
}

Uint8List _fakePngWithIhdrDimensions(int width, int height) {
  final Uint8List bytes = Uint8List(45);
  bytes.setAll(0, <int>[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
  bytes.setAll(12, <int>[0x49, 0x48, 0x44, 0x52]); // IHDR
  final ByteData bd = ByteData.sublistView(bytes, 16, 24);
  bd.setUint32(0, width, Endian.big);
  bd.setUint32(4, height, Endian.big);
  bytes.setAll(37, <int>[0x49, 0x45, 0x4E, 0x44]); // IEND
  return bytes;
}

int _countImageXObjects(Uint8List pdfBytes) {
  final String latin = latin1.decode(pdfBytes, allowInvalid: true);
  return RegExp(r'/Subtype\s*/Image\b').allMatches(latin).length;
}

int _countPdfPages(Uint8List pdfBytes) {
  final String latin = latin1.decode(pdfBytes, allowInvalid: true);
  return RegExp(r'/Type\s*/Page\b').allMatches(latin).length;
}

void _collectBlockSummary(
  PrintBlock block,
  StringBuffer textOut,
  List<String> imageUrlsOut,
) {
  if (block is PrintParagraphBlock) {
    for (final PrintRichSpan s in block.spans) {
      textOut.write(s.text);
    }
  } else if (block is PrintSpanGridBlock) {
    for (final PrintSpanGridRow r in block.rows) {
      for (final PrintSpanGridCell c in r.cells) {
        textOut.write(c.value.plainText);
        final PrintCellValue val = c.value;
        if (val is PrintImageCell) {
          for (final PrintImageSource src in val.images) {
            if (src.url != null) imageUrlsOut.add(src.url!);
          }
        }
        if (c.nestedBlocks != null) {
          for (final PrintBlock nb in c.nestedBlocks!) {
            _collectBlockSummary(nb, textOut, imageUrlsOut);
          }
        }
      }
    }
  } else if (block is PrintRichHtmlBlock) {
    for (final PrintBlock child in block.blocks) {
      _collectBlockSummary(child, textOut, imageUrlsOut);
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final Uint8List validSvg60 = Uint8List.fromList(
    utf8.encode('<svg xmlns="http://www.w3.org/2000/svg" width="1"><g/></svg>'),
  );

  group('P0-2: HTML injection guard, URL sanitization & PdfImageLoader redirect/SSRF defense', () {
    test('blocks HTML, data-tag, escaped <img> and {secret} injection via {systemPrinter}', () async {
      const String maliciousPrinter =
          '<img src="https://evil.example/leak.png">'
          '<span data-tag="headTable.secret">{secret}</span>'
          '&lt;img&gt;https://evil.example/escaped.png&lt;/img&gt;{secret}';
      const String html = '''
        <p>打印人：{systemPrinter}</p>
        <table><tr><td>{systemPrinter}</td><td>{systemPrintTime}</td></tr></table>
      ''';

      final PrintRichHtmlBlock compiled = const HtmlTemplateCompiler().compileBlock(
        html,
        HtmlTemplateCompileContext(
          printerName: maliciousPrinter,
          printTime: DateTime(2026, 12, 30, 9, 30, 0),
          printData: const <String, dynamic>{'secret': 'TOP_SECRET_VALUE'},
        ),
      );

      final StringBuffer text = StringBuffer();
      final List<String> urls = <String>[];
      _collectBlockSummary(compiled, text, urls);

      expect(urls, isEmpty, reason: 'injected <img> must never become PrintImageCell');
      expect(
        text.toString(),
        isNot(contains('TOP_SECRET_VALUE')),
        reason: 'injected {secret} / data-tag must not leak printData',
      );
      expect(text.toString(), contains('<img src="https://evil.example/leak.png">'));
      expect(text.toString(), contains('2026-12-30 09:30:00'));

      final Uint8List pdf = await const PdfDocumentEngine().build(
        PrintDocument(
          id: 'p02-printer-injection',
          title: 'Injection Guard',
          blocks: <PrintBlock>[compiled],
        ),
      );
      expect(String.fromCharCodes(pdf.take(5)), '%PDF-');
    });

    test('sanitizes control chars in image URLs and resolves relative paths via Uri.resolve', () {
      const String html = '''
        <img src="https://cdn.example.com/\r\n\tlogo.png" />
        <img src="  ja\tva\nscript:alert(1)" />
        <img src="//evil.example.org/hijack.png" />
        <img src="../shared/stamp.png" />
        <img src="sub/photo.png" />
        <p>&lt;img width="40" height="40"&gt;[{"url":"\t/files/a\r\n.png"},{"url":"rel/b.png"}]&lt;/img&gt;</p>
      ''';

      final PrintRichHtmlBlock compiled = const HtmlTemplateCompiler().compileBlock(
        html,
        const HtmlTemplateCompileContext(
          baseUrl: 'https://api.example.com/v1/app/',
        ),
      );

      final StringBuffer text = StringBuffer();
      final List<String> urls = <String>[];
      _collectBlockSummary(compiled, text, urls);

      expect(
        urls,
        <String>[
          'https://cdn.example.com/logo.png',
          'https://api.example.com/v1/shared/stamp.png',
          'https://api.example.com/v1/app/sub/photo.png',
          'https://api.example.com/files/a.png',
          'https://api.example.com/v1/app/rel/b.png',
        ],
      );
    });

    test('strips Authorization/Cookie on cross-origin redirect, preserves on same-origin & enforces 5-hop cap', () async {
      final List<({Uri uri, Map<String, String> headers})> requests =
          <({Uri uri, Map<String, String> headers})>[];

      final MockClient client = MockClient((http.Request req) async {
        expect(req.followRedirects, isFalse);
        requests.add((
          uri: req.url,
          headers: Map<String, String>.from(req.headers),
        ));

        if (req.url.toString() == 'https://origin-a.example/cross') {
          return http.Response(
            '',
            302,
            headers: <String, String>{
              'location': 'https://origin-b.example/final.svg',
            },
          );
        }
        if (req.url.toString() == 'https://origin-a.example/same') {
          return http.Response(
            '',
            302,
            headers: <String, String>{'location': '/same-final.svg'},
          );
        }
        if (req.url.path.startsWith('/loop-')) {
          final int n = int.parse(req.url.path.substring(6));
          return http.Response(
            '',
            302,
            headers: <String, String>{'location': '/loop-${n + 1}'},
          );
        }
        if (req.url.toString() == 'https://origin-a.example/ssrf-redirect') {
          return http.Response(
            '',
            302,
            headers: <String, String>{'location': 'http://127.0.0.1:8080/internal.svg'},
          );
        }
        return http.Response.bytes(
          validSvg60,
          200,
          headers: <String, String>{'content-type': 'image/svg+xml'},
        );
      });

      final PdfImageLoader loader = PdfImageLoader(
        client: client,
        headers: const <String, String>{
          'Authorization': 'Bearer secret-jwt',
          'Cookie': 'sid=abc',
          'X-Auth-Token': 'tok-123',
          'Accept': 'image/*',
        },
      );
      addTearDown(loader.dispose);

      // 1. 跨域重定向：首跳带鉴权头，次跳严格剥离敏感头，保留普通头 Accept
      final Uint8List? crossBytes = await loader.load(
        'https://origin-a.example/cross',
      );
      expect(crossBytes, isNotNull);
      expect(requests.length, 2);
      expect(requests[0].headers['Authorization'], 'Bearer secret-jwt');
      expect(requests[0].headers['Cookie'], 'sid=abc');
      expect(requests[1].uri.host, 'origin-b.example');
      expect(requests[1].headers.containsKey('Authorization'), isFalse);
      expect(requests[1].headers.containsKey('Cookie'), isFalse);
      expect(requests[1].headers.containsKey('X-Auth-Token'), isFalse);
      expect(requests[1].headers['Accept'], 'image/*');

      // 2. 同源重定向：保留鉴权头
      requests.clear();
      final Uint8List? sameBytes = await loader.load(
        'https://origin-a.example/same',
      );
      expect(sameBytes, isNotNull);
      expect(requests.length, 2);
      expect(requests[1].headers['Authorization'], 'Bearer secret-jwt');
      expect(requests[1].headers['Cookie'], 'sid=abc');

      // 3. 超过 5 跳重定向拒绝
      requests.clear();
      final Uint8List? tooMany = await loader.load(
        'https://origin-a.example/loop-0',
      );
      expect(tooMany, isNull);
      expect(requests.length, PdfImageLoader.maxRedirects + 1);

      // 4. 重定向至私网/回环地址（SSRF 绕过）被拦截
      requests.clear();
      final Uint8List? ssrfRedir = await loader.load(
        'https://origin-a.example/ssrf-redirect',
      );
      expect(ssrfRedir, isNull);
      expect(requests.length, 1);
    });

    test('enforces allowedHeaderOrigins, headerProvider, allowPrivateNetworkHosts & log URL redaction', () async {
      final List<({Uri uri, Map<String, String> headers})> seen =
          <({Uri uri, Map<String, String> headers})>[];
      final MockClient client = MockClient((http.Request req) async {
        seen.add((uri: req.url, headers: Map<String, String>.from(req.headers)));
        return http.Response.bytes(
          validSvg60,
          200,
          headers: <String, String>{'content-type': 'image/svg+xml'},
        );
      });

      final PdfImageLoader restricted = PdfImageLoader(
        client: client,
        headers: const <String, String>{'Authorization': 'Bearer static'},
        allowedHeaderOrigins: const <String>['https://trusted.example.com'],
        headerProvider: (Uri uri) => uri.host == 'trusted.example.com'
            ? const <String, String>{'X-Dynamic': 'ok'}
            : const <String, String>{'X-Dynamic': 'public-ok'},
      );
      addTearDown(restricted.dispose);

      expect(
        await restricted.load('https://trusted.example.com/a.svg'),
        isNotNull,
      );
      expect(
        await restricted.load('https://other.example.com/b.svg'),
        isNotNull,
      );
      expect(seen[0].headers['Authorization'], 'Bearer static');
      expect(seen[0].headers['X-Dynamic'], 'ok');
      expect(seen[1].headers.containsKey('Authorization'), isFalse);
      expect(seen[1].headers['X-Dynamic'], 'public-ok');

      // 私网地址默认被阻断
      for (final String blocked in <String>[
        'http://127.0.0.1/a.svg',
        'http://localhost:8080/a.svg',
        'http://169.254.169.254/latest/meta-data/',
        'http://10.0.0.1/a.svg',
        'http://172.16.0.1/a.svg',
        'http://192.168.1.10/a.svg',
        'http://[::1]/a.svg',
        'http://2130706433/a.svg',
      ]) {
        expect(await restricted.load(blocked), isNull, reason: 'must block $blocked');
      }

      // 显式开启 allowPrivateNetworkHosts 允许内网部署拉取
      final PdfImageLoader intranet = PdfImageLoader(
        client: client,
        allowPrivateNetworkHosts: true,
      );
      addTearDown(intranet.dispose);
      expect(await intranet.load('http://192.168.1.10/logo.svg'), isNotNull);

      // 日志 URL 查询串与凭据脱敏
      expect(
        PdfImageLoader.sanitizeUrlForLog(
          'https://user:pwd@cdn.example.com/img/a.png?token=abc&sig=xyz#frag',
        ),
        'https://cdn.example.com/img/a.png?<redacted>',
      );
      expect(
        PdfImageLoader.sanitizeUrlForLog('data:image/png;base64,AAAABBBBCCCC'),
        'data:image/png;base64,<redacted:12B>',
      );
    });
  });

  group('P0-3: Deep nesting DoS guard, ignored tags & corrupt/HTML image graceful fallback', () {
    test('compiles and renders 500-level nested HTML divs/spans and 60-level nested tables without StackOverflowError', () async {
      final String deepDivs =
          '${'<div>' * 500}DEEP_DIV_CONTENT${'</div>' * 500}';
      final String deepSpans =
          '<p>${'<span>' * 500}DEEP_SPAN_CONTENT${'</span>' * 500}</p>';
      final String deepTables =
          '${'<table><tr><td>' * 60}DEEP_TABLE_CONTENT${'</td></tr></table>' * 60}';
      const String ignoredTags =
          '<svg><text>SVG_SECRET</text></svg>'
          '<math><mi>MATH_SECRET</mi></math>'
          '<textarea>TEXTAREA_SECRET</textarea>';

      final PrintRichHtmlBlock rich = const HtmlTemplateCompiler().compileBlock(
        '$deepDivs$deepSpans$deepTables$ignoredTags',
        const HtmlTemplateCompileContext(),
      );

      final StringBuffer text = StringBuffer();
      final List<String> urls = <String>[];
      _collectBlockSummary(rich, text, urls);

      expect(text.toString(), contains('DEEP_DIV_CONTENT'));
      expect(text.toString(), contains('DEEP_SPAN_CONTENT'));
      expect(text.toString(), contains('DEEP_TABLE_CONTENT'));
      expect(text.toString(), isNot(contains('SVG_SECRET')));
      expect(text.toString(), isNot(contains('MATH_SECRET')));
      expect(text.toString(), isNot(contains('TEXTAREA_SECRET')));

      final Uint8List pdf = await const PdfDocumentEngine().build(
        PrintDocument(
          id: 'deep-html-500',
          title: 'Deep Nesting Test',
          blocks: <PrintBlock>[rich],
        ),
      );
      expect(String.fromCharCodes(pdf.take(5)), '%PDF-');
    });

    test('guards PrintBlockRenderers and SpanGridRenderer against 60-level programmatic IR nesting', () async {
      PrintBlock nested = const PrintParagraphBlock(
        id: 'leaf',
        spans: <PrintRichSpan>[PrintRichSpan(text: 'LEAF')],
      );
      for (int i = 0; i < 60; i++) {
        nested = PrintSpanGridBlock(
          id: 'grid_$i',
          columnWeights: const <double>[1],
          rows: <PrintSpanGridRow>[
            PrintSpanGridRow(
              cells: <PrintSpanGridCell>[
                PrintSpanGridCell(
                  value: const PrintTextCell(''),
                  nestedBlocks: <PrintBlock>[nested],
                ),
              ],
            ),
          ],
        );
      }

      // 通过 PdfDocumentEngine().build 同时覆盖 collectImageUrls、renderBlocks 与 SpanGridRenderer.render 的深度上限守卫
      final Uint8List pdf = await const PdfDocumentEngine().build(
        PrintDocument(
          id: 'deep-ir-60',
          title: 'Deep IR Guard',
          blocks: <PrintBlock>[nested],
        ),
      );
      expect(String.fromCharCodes(pdf.take(5)), '%PDF-');
    });

    test('rejects HTML/JSON/text Content-Type, HEIC & corrupt payloads, and degrades single corrupt image safely', () async {
      final Uint8List heicBytes = Uint8List.fromList(<int>[
        0x00, 0x00, 0x00, 0x18,
        0x66, 0x74, 0x79, 0x70, // ftyp
        0x68, 0x65, 0x69, 0x63, // heic
        0x00, 0x00, 0x00, 0x00,
      ]);
      final Uint8List htmlLoginBytes = Uint8List.fromList(
        utf8.encode('<!DOCTYPE html><html><body>Login Required</body></html>'),
      );
      final Uint8List corruptBytes = Uint8List.fromList(<int>[1, 2, 3, 4, 5, 6]);
      final Uint8List brokenSvgBytes = Uint8List.fromList(
        utf8.encode('<svg xmlns="http://www.w3.org/2000/svg"><rect'),
      );

      final MockClient client = MockClient((http.Request req) async {
        switch (req.url.path) {
          case '/login.png':
            return http.Response.bytes(
              htmlLoginBytes,
              200,
              headers: <String, String>{'content-type': 'text/html; charset=utf-8'},
            );
          case '/error.json':
            return http.Response(
              '{"code":401}',
              200,
              headers: <String, String>{'content-type': 'application/json'},
            );
          case '/note.txt':
            return http.Response(
              'plain text',
              200,
              headers: <String, String>{'content-type': 'text/plain'},
            );
          case '/photo.heic':
            return http.Response.bytes(
              heicBytes,
              200,
              headers: <String, String>{'content-type': 'image/heic'},
            );
          case '/disguised-heic.jpg':
            return http.Response.bytes(heicBytes, 200);
          case '/disguised-html.png':
            return http.Response.bytes(htmlLoginBytes, 200);
          case '/corrupt.png':
            return http.Response.bytes(corruptBytes, 200);
          default:
            return http.Response.bytes(
              validSvg60,
              200,
              headers: <String, String>{'content-type': 'image/svg+xml'},
            );
        }
      });

      final PdfImageLoader loader = PdfImageLoader(client: client);
      addTearDown(loader.dispose);

      expect(await loader.load('https://cdn.example.com/login.png'), isNull);
      expect(await loader.load('https://cdn.example.com/error.json'), isNull);
      expect(await loader.load('https://cdn.example.com/note.txt'), isNull);
      expect(await loader.load('https://cdn.example.com/photo.heic'), isNull);
      expect(await loader.load('https://cdn.example.com/disguised-heic.jpg'), isNull);
      expect(await loader.load('https://cdn.example.com/disguised-html.png'), isNull);
      expect(await loader.load('https://cdn.example.com/corrupt.png'), isNull);
      expect(await loader.load('https://cdn.example.com/good.svg'), isNotNull);

      // 即使直接通过 PrintImageSource.bytes 绕过网络加载注入损坏图/HEIC/坏 SVG，
      // buildImageWidget 也必须安全降级为占位，绝不击垮整份 PDF
      final PrintDocument doc = PrintDocument(
        id: 'degrade-corrupt-images',
        title: '损坏图安全降级测试',
        blocks: <PrintBlock>[
          PrintHeaderBlock(
            id: 'hdr',
            title: '损坏图安全降级测试',
            logo: PrintImageSource.bytes(
              corruptBytes,
              name: 'bad_logo.png',
              altText: 'LOGO占位',
            ),
          ),
          PrintGridBlock(
            id: 'grid',
            items: <PrintGridItem>[
              PrintGridItem(
                key: 'imgs',
                label: '异常附件',
                value: PrintImageCell(
                  <PrintImageSource>[
                    PrintImageSource.bytes(
                      heicBytes,
                      name: 'ios.heic',
                      altText: 'HEIC降级',
                    ),
                    PrintImageSource.bytes(
                      brokenSvgBytes,
                      name: 'broken.svg',
                      altText: 'SVG降级',
                    ),
                    PrintImageSource.bytes(
                      htmlLoginBytes,
                      name: 'login.png',
                      altText: 'HTML降级',
                    ),
                  ],
                ),
                span: 24,
              ),
            ],
          ),
        ],
      );

      final Uint8List pdfBytes = await const PdfDocumentEngine().build(doc);
      expect(String.fromCharCodes(pdfBytes.take(5)), '%PDF-');
      expect(pdfBytes.length, greaterThan(1000));
    });
  });

  group('P0-4: PNG IHDR 64-bit multiplication overflow & bomb guard', () {
    test('safely rejects 0x80000000 x 4, 0xFFFFFFFF x 0xFFFFFFFF, 0x80000000 x 0x80000000 & >4096 edges', () async {
      final List<(int, int)> maliciousDims = <(int, int)>[
        (0x80000000, 4),
        (4, 0x80000000),
        (0xFFFFFFFF, 0xFFFFFFFF),
        (0x80000000, 0x80000000),
        (5000, 1),
        (1, 5000),
        (0, 100),
        (100, 0),
      ];

      for (final (int w, int h) in maliciousDims) {
        final Uint8List crafted = _fakePngWithIhdrDimensions(w, h);
        expect(
          await PdfDocumentEngine.adaptWhiteTransparentLogoForPaper(crafted),
          isNull,
          reason: 'must reject IHDR ${w}x$h safely without overflow',
        );
      }
    });
  });

  group('P1-3: buildBatch logo/XObject dedup, isolate offload, prefetch map & negative cache TTL/cap', () {
    test('buildBatch deduplicates logo adaptation & embeds single Image XObject across 20 docs', () async {
      final Uint8List whiteLogo = await _createTransparentWhitePng(
        width: 32,
        height: 16,
      );

      PrintDocument buildDoc(int idx) => PrintDocument(
        id: 'batch_logo_$idx',
        title: '批量单据 #$idx',
        blocks: <PrintBlock>[
          PrintHeaderBlock(
            id: 'h_$idx',
            title: '批量单据 #$idx',
            logo: PrintImageSource.bytes(whiteLogo, width: 64, height: 32),
          ),
          PrintGridBlock(
            id: 'g_$idx',
            items: <PrintGridItem>[
              PrintGridItem(
                key: 'no',
                label: '编号',
                value: PrintTextCell('NO-$idx'),
                span: 24,
              ),
            ],
          ),
        ],
      );

      const PdfDocumentEngine engine = PdfDocumentEngine(
        isolateBatchDocThreshold: 0,
        isolateRowThreshold: 0,
      );

      // 基线：单份文档的 Image XObject 数量（RGB Image + Alpha SMask = 2）
      final BatchPrintResult singleRes = await engine.buildBatch(<PrintDocument>[
        buildDoc(0),
      ]);
      expect(singleRes.isComplete, isTrue);
      final int singleImageObjCount = _countImageXObjects(singleRes.pdfBytes!);
      expect(singleImageObjCount, greaterThanOrEqualTo(1));

      // 20 份同 Logo 单据：adaptWhiteTransparentLogoForPaper 仅实际解码 1 次，且 XObject 数量与单份完全相同
      PdfDocumentEngine.debugLogoAdaptDecodeCount = 0;
      final List<PrintDocument> batch20 = List<PrintDocument>.generate(
        20,
        buildDoc,
      );
      final BatchPrintResult batchRes = await engine.buildBatch(batch20);

      expect(batchRes.isComplete, isTrue);
      expect(batchRes.succeededIds.length, 20);
      expect(_countPdfPages(batchRes.pdfBytes!), 20);
      expect(
        PdfDocumentEngine.debugLogoAdaptDecodeCount,
        1,
        reason: '20 docs sharing identical white PNG logo must adapt only once',
      );
      expect(
        _countImageXObjects(batchRes.pdfBytes!),
        singleImageObjCount,
        reason: '20 docs must share single PDF Image XObject without 20x bloat',
      );

      // 25 份触发后台 Isolate 卸荷路径也能稳定输出 25 页与单份 XObject
      final BatchPrintResult isolateBatchRes = await const PdfDocumentEngine(
        isolateBatchDocThreshold: 20,
      ).buildBatch(List<PrintDocument>.generate(25, buildDoc));
      expect(isolateBatchRes.isComplete, isTrue);
      expect(_countPdfPages(isolateBatchRes.pdfBytes!), 25);
      expect(_countImageXObjects(isolateBatchRes.pdfBytes!), singleImageObjCount);
    });

    test('prefetch returns all fetched bytes directly even when total exceeds LRU maxTotalCacheBytes', () async {
      final MockClient client = MockClient((http.Request req) async {
        return http.Response.bytes(
          validSvg60,
          200,
          headers: <String, String>{'content-type': 'image/svg+xml'},
        );
      });

      // maxTotalCacheBytes=80 只能容纳 1 张 60B 图片，但 prefetch 必须完整返回本次 3 张图片
      final PdfImageLoader loader = PdfImageLoader(
        client: client,
        maxTotalCacheBytes: 80,
      );
      addTearDown(loader.dispose);

      final Map<String, Uint8List> prefetched = await loader.prefetch(<String>[
        'https://cdn.example.com/1.svg',
        'https://cdn.example.com/2.svg',
        'https://cdn.example.com/3.svg',
      ]);

      expect(prefetched.length, 3);
      expect(prefetched['https://cdn.example.com/1.svg']?.length, 60);
      expect(prefetched['https://cdn.example.com/2.svg']?.length, 60);
      expect(prefetched['https://cdn.example.com/3.svg']?.length, 60);
      expect(loader.cachedBytes, lessThanOrEqualTo(80));
    });

    test('negative cache expires after 30s TTL and enforces 500-entry cap', () async {
      DateTime fakeNow = DateTime(2026, 12, 30, 10, 0, 0);
      int fetchCount = 0;
      bool recoverFlaky = false;

      final MockClient client = MockClient((http.Request req) async {
        fetchCount++;
        if (req.url.path == '/flaky.svg' && recoverFlaky) {
          return http.Response.bytes(
            validSvg60,
            200,
            headers: <String, String>{'content-type': 'image/svg+xml'},
          );
        }
        return http.Response('not found', 404);
      });

      final PdfImageLoader loader = PdfImageLoader(
        client: client,
        clock: () => fakeNow,
      );
      addTearDown(loader.dispose);

      // 首次 404 写入负缓存
      expect(await loader.load('https://cdn.example.com/flaky.svg'), isNull);
      expect(fetchCount, 1);

      // 10s 后仍在 30s TTL 内，命中负缓存不重发请求
      recoverFlaky = true;
      fakeNow = fakeNow.add(const Duration(seconds: 10));
      expect(await loader.load('https://cdn.example.com/flaky.svg'), isNull);
      expect(fetchCount, 1);

      // 31s 后负缓存过期，重新发起请求并成功恢复加载
      fakeNow = fakeNow.add(const Duration(seconds: 21));
      expect(await loader.load('https://cdn.example.com/flaky.svg'), isNotNull);
      expect(fetchCount, 2);

      // 连续 520 个不同 404 URL，负缓存严格限制 <= 500 条
      for (int i = 0; i < 520; i++) {
        await loader.load('https://cdn.example.com/missing-$i.svg');
      }
      expect(
        loader.negativeCacheEntryCount,
        lessThanOrEqualTo(PdfImageLoader.defaultMaxNegativeCacheEntries),
      );
    });
  });

  group('P1-5: LayoutConfigPanel clear title/company, sheetSetState after close & dispose persist', () {
    PrintDocument buildUiDoc() => const DefaultLayoutBuilder().build(
      const PrintFormSnapshot(
        id: 'p15_ui_doc',
        title: '原始单据标题',
        companyName: '原始公司抬头',
        sections: <PrintFormSection>[
          PrintFormSection(id: 'base', title: '基础信息', order: 1),
        ],
        fields: <PrintFormField>[
          PrintFormField(
            key: 'no',
            label: '单据号',
            value: 'DOC-001',
            sectionId: 'base',
          ),
        ],
      ),
    );

    Widget stubPreview(
      BuildContext context,
      Future<Uint8List> Function() buildPdf,
      PrintDocument doc,
      PrintPageSetup setup,
    ) {
      return Center(
        child: Text(
          'PREVIEW|title=${doc.title}|ox=${setup.offsetXMm}|oy=${setup.offsetYMm}',
        ),
      );
    }

    testWidgets('allows clearing title and company name without forced refill, while supporting rewrite, template switch & reset', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(1100, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final List<PrintLayoutPreset> templates = <PrintLayoutPreset>[
        const PrintLayoutPreset(
          id: 'tpl_b',
          name: '模板B',
          titleOverride: '模板B标题',
          companyNameOverride: '模板B公司',
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: PrintPreviewStudio(
            document: buildUiDoc(),
            availablePresets: templates,
            localizations: const PrintStudioLocalizations.zh(),
            previewBuilder: stubPreview,
            debounceDuration: Duration.zero,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final Finder titleFinder = find.byKey(
        const ValueKey<String>('studio_title_input'),
      );
      final Finder companyFinder = find.byKey(
        const ValueKey<String>('studio_company_input'),
      );

      // 清空标题和公司抬头：输入框必须保持空串不被强制回填
      await tester.scrollUntilVisible(
        titleFinder,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(titleFinder, '');
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(titleFinder).controller!.text,
        isEmpty,
        reason: 'clearing title must not be overwritten by didUpdateWidget',
      );

      await tester.scrollUntilVisible(
        companyFinder,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(companyFinder, '');
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(companyFinder).controller!.text,
        isEmpty,
        reason: 'clearing company name must not be overwritten by didUpdateWidget',
      );

      // 清空后重写新标题生效
      await tester.enterText(titleFinder, '重写后的标题');
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(titleFinder).controller!.text, '重写后的标题');
      expect(find.textContaining('title=重写后的标题'), findsOneWidget);

      // 再次清空后切换模板 -> 必须响应模板切换更新为新模板标题与公司名
      await tester.enterText(titleFinder, '');
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(titleFinder).controller!.text, isEmpty);

      final Finder tplBtn = find.text('模板B');
      await tester.scrollUntilVisible(
        tplBtn,
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(tplBtn);
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        titleFinder,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(tester.widget<TextField>(titleFinder).controller!.text, '模板B标题');
      await tester.scrollUntilVisible(
        companyFinder,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(tester.widget<TextField>(companyFinder).controller!.text, '模板B公司');

      // 再次清空后点击「恢复默认」 -> 必须恢复回文档默认标题与公司名
      await tester.enterText(titleFinder, '');
      await tester.enterText(companyFinder, '');
      await tester.pumpAndSettle();

      await tester.tap(find.text('恢复默认'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(titleFinder).controller!.text, '原始单据标题');
      expect(tester.widget<TextField>(companyFinder).controller!.text, '原始公司抬头');
    });

    testWidgets('closing narrow mobile config sheet during pending async template/save does not throw setState after dispose', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(380, 700);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final Completer<PrintLayoutPreset?> templateGate =
          Completer<PrintLayoutPreset?>();
      final Completer<void> saveGate = Completer<void>();

      await tester.pumpWidget(
        MaterialApp(
          home: PrintPreviewStudio(
            document: buildUiDoc(),
            availablePresets: const <PrintLayoutPreset>[
              PrintLayoutPreset(
                id: 'async_tpl',
                name: '异步慢模板',
                titleOverride: '异步模板标题',
              ),
            ],
            onPresetSelected: (PrintLayoutPreset sel) => templateGate.future,
            onSavePreset: (PrintLayoutPreset _) => saveGate.future,
            localizations: const PrintStudioLocalizations.zh(),
            previewBuilder: stubPreview,
            debounceDuration: Duration.zero,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. 打开底部抽屉并触发异步模板切换
      await tester.tap(find.text('配置'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('异步慢模板'));
      await tester.pump();

      // 2. 在异步回调未完成前立即关闭抽屉
      await tester.tap(find.text('完成'));
      await tester.pumpAndSettle();

      // 3. 此时异步模板回调返回：不应触发 setState() called after dispose()
      templateGate.complete(
        const PrintLayoutPreset(
          id: 'async_tpl',
          name: '异步慢模板',
          titleOverride: '异步返回标题',
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.textContaining('title=异步返回标题'), findsOneWidget);

      // 4. 再测异步保存中途关闭抽屉
      await tester.tap(find.text('配置'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存配置'));
      await tester.pump();
      await tester.tap(find.text('完成'));
      await tester.pumpAndSettle();

      saveGate.complete();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('dispose flushes pending debounced presetStore.save before cancelling timer', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(1100, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final InMemoryPrintPresetStore store = InMemoryPrintPresetStore();
      const String key = 'dispose_flush_pref';

      await tester.pumpWidget(
        MaterialApp(
          home: PrintPreviewStudio(
            document: buildUiDoc(),
            presetStore: store,
            persistenceKey: key,
            debounceDuration: const Duration(milliseconds: 500),
            localizations: const PrintStudioLocalizations.zh(),
            previewBuilder: stubPreview,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 切换主题触发 500ms 防抖落盘，此时尚未落盘
      await tester.tap(find.text('公文红头'));
      await tester.pump(const Duration(milliseconds: 50));
      expect(store.containsKey(key), isFalse);

      // 立即销毁 PrintPreviewStudio：dispose() 必须先把最新设置落盘
      await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
      await tester.pumpAndSettle();

      expect(store.containsKey(key), isTrue);
      final PrintLayoutPreset? saved = store.load(key);
      expect(saved?.themePreset, PrintThemePreset.officialDoc);
    });
  });

  group('P2-2: fontFallback, missing font error, balanced-paren functions, linear tag scan & offset UI', () {
    tearDown(PdfFontRegistry.resetForTesting);

    test('throws clear diagnostic StateError when regularFont == null, and passes fontFallback cleanly', () async {
      PdfFontRegistry.resetForTesting();
      PdfFontRegistry.registerFontLoader((int weight) async => null);

      final PrintDocument doc = PrintDocument(
        id: 'missing-font',
        title: '缺失中文字体测试',
        blocks: const <PrintBlock>[
          PrintHeaderBlock(id: 'h', title: '中文标题'),
        ],
      );

      // 默认严格拦截：抛出清晰诊断异常而非静默退化 Helvetica
      await expectLater(
        () => const PdfDocumentEngine().build(doc),
        throwsA(
          isA<StateError>().having(
            (StateError e) => e.message,
            'message',
            contains('regularFont == null'),
          ),
        ),
      );

      // 显式 allowFallbackWithoutFont: true 时兼容无字体单测场景
      final Uint8List asciiPdf = await const PdfDocumentEngine(
        allowFallbackWithoutFont: true,
      ).build(
        PrintDocument(
          id: 'allow-missing-font',
          title: 'ASCII Only',
          chrome: const PrintPageChrome(showPageNumbers: false),
          blocks: const <PrintBlock>[
            PrintHeaderBlock(id: 'h', title: 'ASCII Only'),
          ],
        ),
      );
      expect(String.fromCharCodes(asciiPdf.take(5)), '%PDF-');

      // 透传 fontFallback（主题级 + 全局注册表级）
      PdfFontRegistry.resetForTesting();
      final pw.Font fallbackFont = pw.Font.courier();
      PdfFontRegistry.registerFallbackFont(fallbackFont);
      expect(PdfFontRegistry.fontFallback, contains(fallbackFont));

      final PrintDocument withFallbackDoc = PrintDocument(
        id: 'with-fallback',
        title: '回退字体测试',
        theme: PrintThemeData.cleanDetail(
          fontFallback: <pw.Font>[pw.Font.helvetica()],
        ),
        blocks: const <PrintBlock>[
          PrintHeaderBlock(id: 'h', title: '回退字体测试 ABC'),
        ],
      );
      final Uint8List fallbackPdf = await const PdfDocumentEngine().build(
        withFallbackDoc,
      );
      expect(String.fromCharCodes(fallbackPdf.take(5)), '%PDF-');
    });

    test('balanced-paren _replaceFunctionCall handles parentheses in args and linear unclosed &lt;qrCode avoids O(N^2)', () {
      const String html = '''
        <table>
          <tr>
            <td>静态选项(<span data-tag="headTable.s1">{s1}</span>, "1:正常(A),2:异常(B)")</td>
            <td>静态选项({s2}, '1:正常(A),2:异常(B)')</td>
            <td>静态选项(<span data-tag="headTable.s1">{s1}</span>, &quot;1:正常(A),2:异常(B)&quot;)</td>
            <td>静态选项({s2}, 1:正常(A),2:异常(B))</td>
          </tr>
        </table>
      ''';

      final PrintRichHtmlBlock rich = const HtmlTemplateCompiler().compileBlock(
        html,
        const HtmlTemplateCompileContext(
          printData: <String, dynamic>{'s1': 1, 's2': 2},
        ),
      );
      final PrintSpanGridBlock table =
          rich.blocks.whereType<PrintSpanGridBlock>().single;
      expect(table.rows.first.cells[0].value.plainText, '正常(A)');
      expect(table.rows.first.cells[1].value.plainText, '异常(B)');
      expect(table.rows.first.cells[2].value.plainText, '正常(A)');
      expect(table.rows.first.cells[3].value.plainText, '异常(B)');

      // 2000 个未闭合 &lt;qrCode width="80"&gt; 必须在线性时间内完成，无正则回溯卡死
      final String maliciousUnclosed =
          '<p>${'&lt;qrCode width="80"&gt;payload ' * 2000}</p>';
      final Stopwatch sw = Stopwatch()..start();
      final PrintRichHtmlBlock unclosedCompiled =
          const HtmlTemplateCompiler().compileBlock(
            maliciousUnclosed,
            const HtmlTemplateCompileContext(),
          );
      sw.stop();
      expect(unclosedCompiled.blocks, isNotEmpty);
      expect(
        sw.elapsedMilliseconds,
        lessThan(1000),
        reason: 'unclosed &lt;qrCode scan must run in linear O(N) time',
      );
    });

    testWidgets('LayoutConfigPanel offsetXMm/offsetYMm steppers update setup, reset to zero & have zero overflow at 320x640 @ 2.0x', (
      WidgetTester tester,
    ) async {
      final PrintDocument doc = const DefaultLayoutBuilder().build(
        const PrintFormSnapshot(
          id: 'offset_ui_doc',
          title: '套打偏移测试单',
          sections: <PrintFormSection>[
            PrintFormSection(id: 's1', title: '基础信息'),
          ],
          fields: <PrintFormField>[
            PrintFormField(key: 'f1', label: '单号', value: 'V001', sectionId: 's1'),
          ],
        ),
      );

      for (final Brightness brightness in <Brightness>[
        Brightness.light,
        Brightness.dark,
      ]) {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        PrintLayoutPreset preset = PrintLayoutPreset.fromDocument(doc);

        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(
              useMaterial3: true,
              brightness: brightness,
              colorSchemeSeed: const Color(0xFF2F6BFF),
            ),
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

        final Finder xInc = find.byKey(const ValueKey<String>('offset_x_inc'));
        final Finder yDec = find.byKey(const ValueKey<String>('offset_y_dec'));
        await tester.scrollUntilVisible(
          yDec,
          120,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(xInc);
        await tester.pumpAndSettle();
        await tester.tap(xInc);
        await tester.pumpAndSettle();
        await tester.ensureVisible(xInc);
        await tester.pumpAndSettle();
        await tester.tap(xInc);
        await tester.pumpAndSettle();

        await tester.ensureVisible(yDec);
        await tester.pumpAndSettle();
        await tester.tap(yDec);
        await tester.pumpAndSettle();

        expect(preset.pageSetup?.offsetXMm, closeTo(1.0, 0.001));
        expect(preset.pageSetup?.offsetYMm, closeTo(-0.5, 0.001));
        expect(
          tester.widget<Text>(find.byKey(const ValueKey<String>('offset_x_value'))).data,
          '+1',
        );
        expect(
          tester.widget<Text>(find.byKey(const ValueKey<String>('offset_y_value'))).data,
          '-0.5',
        );

        final Finder resetBtn = find.byKey(
          const ValueKey<String>('offset_reset_btn'),
        );
        await tester.drag(find.byType(ListView).first, const Offset(0, 120));
        await tester.pumpAndSettle();
        await tester.ensureVisible(resetBtn);
        await tester.pumpAndSettle();
        await tester.tap(resetBtn);
        await tester.pumpAndSettle();

        expect(preset.pageSetup?.offsetXMm, 0.0);
        expect(preset.pageSetup?.offsetYMm, 0.0);
        expect(tester.takeException(), isNull);
      }
    });
  });
}
