import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

// 验证：无前缀同时导入 flutter/material.dart 与 pdf_export_print.dart 不再产生
// Widget / Text / Alignment / EdgeInsets / FontWeight 等符号冲突。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_export_print/pdf_export_print.dart';
import 'package:pdf_export_print/pdf_widgets.dart' as pw;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(DefaultTheme.resetForTesting);

  group('pdf_export_print export boundary', () {
    test('does not clash with flutter/material symbols while exposing core PDF types', () {
      // Material symbols resolve unambiguously without hide/show.
      const EdgeInsets materialInsets = EdgeInsets.all(8);
      const Alignment materialAlign = Alignment.center;
      const FontWeight materialWeight = FontWeight.bold;
      expect(materialInsets.left, 8);
      expect(materialAlign, Alignment.center);
      expect(materialWeight, FontWeight.bold);

      // Core non-conflicting PDF types remain exported from main entrypoint.
      const PdfColor color = PdfColors.blue;
      const PdfPageFormat format = PdfPageFormat.a4;
      const PageOrientation orientation = PageOrientation.portrait;
      final Document doc = Document();
      expect(color, PdfColors.blue);
      expect(format, PdfPageFormat.a4);
      expect(orientation, PageOrientation.portrait);
      expect(doc, isA<pw.Document>());

      // Explicit pdf_widgets.dart entrypoint provides pw.EdgeInsets / pw.Alignment / pw.FontWeight.
      const pw.EdgeInsets pdfInsets = pw.EdgeInsets.all(20);
      expect(pdfInsets.left, 20);
    });
  });

  group('DefaultTheme Chinese font lifecycle', () {
    test('failed initChineseFont does not lock state and allows retry', () async {
      int attempts = 0;
      DefaultTheme.registerFontLoader((int weight) async {
        attempts += 1;
        throw StateError('transient font load failure');
      });

      await DefaultTheme.initChineseFont();
      expect(DefaultTheme.isFontsInitialized, isFalse);
      expect(DefaultTheme.getFontByWeight(400), isNull);
      expect(attempts, 2); // 尝试了 400 和 700

      // 再次调用可重新触发加载（未被永久锁死）
      await DefaultTheme.initChineseFont();
      expect(DefaultTheme.isFontsInitialized, isFalse);
      expect(attempts, 4);

      // 手动注册字体后立即可用，且后续 initChineseFont 命中短路不再触发 loader
      final pw.Font courier = pw.Font.courier();
      final pw.Font courierBold = pw.Font.courierBold();
      DefaultTheme.registerChineseFont(400, courier);
      DefaultTheme.registerChineseFont(700, courierBold);

      expect(DefaultTheme.isFontsInitialized, isTrue);
      expect(DefaultTheme.getFontByWeight(300), same(courier));
      expect(DefaultTheme.getFontByWeight(400), same(courier));
      expect(DefaultTheme.getFontByWeight(700), same(courierBold));
      expect(DefaultTheme.getFontByWeight(900), same(courierBold));

      await DefaultTheme.initChineseFont();
      expect(attempts, 4);
    });

    test('concurrent initChineseFont calls share a single in-flight future', () async {
      int calls = 0;
      final Completer<ByteData?> gate = Completer<ByteData?>();

      DefaultTheme.registerFontLoader((int weight) {
        calls += 1;
        return gate.future;
      });

      final Future<void> f1 = DefaultTheme.initChineseFont();
      final Future<void> f2 = DefaultTheme.initChineseFont();

      gate.complete(null);
      await Future.wait(<Future<void>>[f1, f2]);

      // 仅执行了一轮 400 + 700（2 次），而非 4 次
      expect(calls, 2);
      expect(DefaultTheme.isFontsInitialized, isFalse);
    });

    test('single registered weight falls back across regular/bold lookups', () {
      final pw.Font regular = pw.Font.helvetica();
      DefaultTheme.registerChineseFont(400, regular);
      expect(DefaultTheme.getFontByWeight(400), same(regular));
      expect(DefaultTheme.getFontByWeight(700), same(regular));

      DefaultTheme.resetForTesting();
      expect(DefaultTheme.isFontsInitialized, isFalse);
      expect(DefaultTheme.getFontByWeight(400), isNull);
    });

    test('bundled offline subset fonts stay compact (<2.5 MB each) and render Chinese PDF bytes', () async {
      final File regularFile = File('assets/fonts/AlibabaPuHuiTi-3-55-Regular.ttf');
      final File boldFile = File('assets/fonts/AlibabaPuHuiTi-3-85-Bold.ttf');
      expect(regularFile.existsSync(), isTrue);
      expect(boldFile.existsSync(), isTrue);

      final Uint8List regularBytes = await regularFile.readAsBytes();
      final Uint8List boldBytes = await boldFile.readAsBytes();
      expect(regularBytes.length, lessThan(2500 * 1024));
      expect(boldBytes.length, lessThan(2500 * 1024));

      final pw.Font regularFont = pw.Font.ttf(ByteData.sublistView(regularBytes));
      final pw.Font boldFont = pw.Font.ttf(ByteData.sublistView(boldBytes));
      DefaultTheme.registerChineseFont(400, regularFont);
      DefaultTheme.registerChineseFont(700, boldFont);

      final pw.Document doc = pw.Document();
      doc.addPage(
        pw.Page(
          build: (_) => pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: <pw.Widget>[
              pw.Text(
                '工程支付申请单（审批编号：PO-2026-001）',
                style: pw.TextStyle(font: boldFont, fontSize: 16),
              ),
              pw.Text(
                '金额：￥128,450.00元 · 砼浇筑 150㎡ · 审核通过 ✓',
                style: pw.TextStyle(font: regularFont, fontSize: 12),
              ),
            ],
          ),
        ),
      );
      final Uint8List pdfBytes = await doc.save();
      expect(pdfBytes.length, greaterThan(1024));
      expect(String.fromCharCodes(pdfBytes.take(5)), '%PDF-');
    });
  });
}
