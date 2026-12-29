import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_export_print/pdf_export_print.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('WebFrameworkTemplateCodec & LegacyTenantTemplateCodec', () {
    test('WebFrameworkTemplateCodec decodes/encodes multi-subtables without collision', () {
      const WebFrameworkTemplateCodec codec = WebFrameworkTemplateCodec();
      final Map<String, dynamic> printContent = <String, dynamic>{
        'printing': <String, dynamic>{
          'isPortrait': false,
          'borderList': <String>['main', 'table', 'footer'],
        },
        'printMainList': <Map<String, dynamic>>[
          <String, dynamic>{'prop': 'code', 'show': true, 'span': 8},
          <String, dynamic>{'prop': 'hiddenField', 'show': false, 'span': 16},
        ],
        'list': <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'sub_materials',
            'show': true,
            'columns': <Map<String, dynamic>>[
              <String, dynamic>{'prop': 'name', 'show': true, 'width': 2.0},
              <String, dynamic>{'prop': 'cost', 'show': false, 'width': 1.0},
            ],
          },
          <String, dynamic>{
            'id': 'sub_payments',
            'show': true,
            'columns': <Map<String, dynamic>>[
              <String, dynamic>{'prop': 'stage', 'show': true},
              <String, dynamic>{'prop': 'amount', 'show': true},
            ],
          },
        ],
        'approvalRecordList': <Map<String, dynamic>>[
          <String, dynamic>{'prop': 'nodeName', 'show': true},
          <String, dynamic>{'prop': 'signature', 'show': false},
        ],
        'printFooterList': <Map<String, dynamic>>[
          <String, dynamic>{'prop': 'maker', 'show': true, 'span': 12},
        ],
      };

      final PrintLayoutPreset preset = codec.decode(printContent);
      expect(preset.pageSetup?.orientation, PrintOrientation.landscape);
      expect(preset.borderRegions?.main, isTrue);
      expect(preset.borderRegions?.table, isTrue);
      expect(preset.borderRegions?.approval, isFalse);
      expect(preset.borderRegions?.footer, isTrue);

      final PrintBlockPreset subMat =
          preset.blocks.firstWhere((PrintBlockPreset b) => b.id == 'sub_materials');
      final PrintBlockPreset subPay =
          preset.blocks.firstWhere((PrintBlockPreset b) => b.id == 'sub_payments');
      expect(subMat.hiddenColumns, contains('cost'));
      expect(subPay.hiddenColumns, isEmpty);

      final Map<String, dynamic> reencoded = codec.encode(preset);
      expect((reencoded['printing'] as Map)['isPortrait'], isFalse);
      expect((reencoded['list'] as List).length, 2);
    });

    test('LegacyTenantTemplateCodec isolates subtables via subtableKey', () {
      const LegacyTenantTemplateCodec codec = LegacyTenantTemplateCodec();
      final PrintLayoutPreset preset = codec.decode(
        sort: <Map<String, dynamic>>[
          <String, dynamic>{'code': 'b', 'sort': 1, 'show': true, 'span': 2},
          <String, dynamic>{'code': 'a', 'sort': 2, 'show': false, 'span': 1},
        ],
        detailShow: <String, dynamic>{'col1': true, 'col2': false},
        subtableKey: 'sub_orders',
      );

      final PrintBlockPreset main =
          preset.blocks.firstWhere((PrintBlockPreset b) => b.id == 'main_grid');
      expect(main.fieldOrder, <String>['b', 'a']);
      expect(main.hiddenFields, contains('a'));
      expect(main.fieldSpans['b'], 16);

      final PrintBlockPreset sub =
          preset.blocks.firstWhere((PrintBlockPreset b) => b.id == 'sub_orders');
      expect(sub.hiddenColumns, contains('col2'));
      expect(sub.hiddenColumns, isNot(contains('col1')));
    });
  });

  group('HtmlTemplateCompiler (WJC junny-low-code full pipeline)', () {
    test('mergeChangeData protects isFileJson, preserves 0/false and matches subtables by field overlap', () {
      final Map<String, dynamic> printData = <String, dynamic>{
        'deptId': 'D001',
        'zeroCount': 0,
        'photo': '[{"fileId":"f1","url":"/files/a.png"}]',
        'T1': <Map<String, dynamic>>[
          <String, dynamic>{
            'materialId': 'M1',
            'qty': 10,
            'img': '[{"fileId":"f2","url":"/files/b.png"}]',
          },
          <String, dynamic>{'materialId': 'M2', 'qty': 0},
        ],
      };
      final Map<String, dynamic> changeData = <String, dynamic>{
        'deptId': '采购部',
        'zeroCount': 0,
        'isUrgent': false,
        'photo': '已被转义的无效文本',
        'tableField101': <Map<String, dynamic>>[
          <String, dynamic>{'materialId': '高强螺栓', 'qty': 10, 'img': '被覆盖文本'},
          <String, dynamic>{'materialId': '螺母', 'qty': 0},
        ],
      };

      final Map<String, dynamic> merged = HtmlTemplateCompiler.mergeChangeData(
        printData,
        changeData,
      );

      expect(merged['deptId'], '采购部');
      expect(merged['zeroCount'], 0);
      expect(merged['isUrgent'], false);
      // isFileJson 受保护不被覆盖
      expect(merged['photo'], '[{"fileId":"f1","url":"/files/a.png"}]');

      final List<Map<String, dynamic>> t1 =
          (merged['T1'] as List).cast<Map<String, dynamic>>();
      expect(t1[0]['materialId'], '高强螺栓');
      expect(t1[0]['img'], '[{"fileId":"f2","url":"/files/b.png"}]');
      expect(t1[1]['materialId'], '螺母');
      expect(t1[1]['qty'], 0);
    });

    test('parsePageParam converts WJC mm dimensions, margins & landscape orientation', () {
      const String paramJson =
          '{"width":"210","height":"297","mt":"15","mb":"12","ml":"18","mr":"18","direction":"横向"}';
      final PrintPageSetup setup = HtmlTemplateCompiler.parsePageParam(paramJson);
      expect(setup.orientation, PrintOrientation.landscape);
      expect(setup.margins.topMm, 15);
      expect(setup.margins.bottomMm, 12);
      expect(setup.margins.leftMm, 18);
      expect(setup.margins.rightMm, 18);

      final PrintPageSetup custom = HtmlTemplateCompiler.parsePageParam(
        <String, dynamic>{'width': 180, 'height': 240, 'direction': '纵向'},
      );
      expect(custom.preset, PrintPaperPreset.custom);
      expect(custom.effectiveSizeMm, (180.0, 240.0));
    });

    test('compiles complete WJC HTML template (5 functions, T1 loop, QR/BarCode, img, approval, pagebreak) to valid PDF', () async {
      const String htmlTemplate = '''
<h1 style="text-align:center;">采购合同打印单</h1>
<p>打印人：{systemPrinter}　时间：{systemPrintTime}</p>
<table border="1" style="width:100%; border-collapse:collapse;">
  <tbody>
    <tr>
      <td style="width:20%; background-color:#f1f5f9;"><strong>单据编号</strong></td>
      <td style="width:30%;"><span class="junny-print-tag-span" data-tag="headTable.billNo">{billNo}</span></td>
      <td style="width:20%; background-color:#f1f5f9;"><strong>单据状态</strong></td>
      <td style="width:30%;">静态选项(<span data-tag="headTable.status">{status}</span>, "1:已审核,0:草稿")</td>
    </tr>
    <tr>
      <td><strong>所属部门</strong></td>
      <td>数据字典(<span data-tag="headTable.deptCode">{deptCode}</span>, "deptDict")</td>
      <td><strong>合同日期</strong></td>
      <td>日期选择(<span data-tag="headTable.signDate">{signDate}</span>, "yyyy-MM-dd")</td>
    </tr>
    <tr>
      <td><strong>含税总额</strong></td>
      <td>千位分隔符(<span data-tag="headTable.amount">{amount}</span>, 2)</td>
      <td><strong>人民币大写</strong></td>
      <td>大写金额(<span data-tag="headTable.amount">{amount}</span>)</td>
    </tr>
    <tr>
      <td><strong>零值保留</strong></td>
      <td><span data-tag="headTable.zeroVal">{zeroVal}</span></td>
      <td><strong>二维码与条码</strong></td>
      <td>&lt;qrCode width="48" height="48"&gt;<span data-tag="headTable.billNo">{billNo}</span>&lt;/qrCode&gt;</td>
    </tr>
    <tr>
      <td><strong>条形码</strong></td>
      <td>&lt;barCode width="110" height="32"&gt;<span data-tag="headTable.billNo">{billNo}</span>&lt;/barCode&gt;</td>
      <td><strong>附件图片</strong></td>
      <td>&lt;img width="40" height="40"&gt;<span data-tag="headTable.imgJson">{imgJson}</span>&lt;/img&gt;</td>
    </tr>
  </tbody>
</table>
<table border="1" style="width:100%; border-collapse:collapse;">
  <thead>
    <tr>
      <th style="width:50%;">物料名称</th>
      <th style="width:25%;">数量</th>
      <th style="width:25%;">金额</th>
    </tr>
  </thead>
  <tbody>
    <tr>
      <td><span data-tag="T1.name">{name}</span></td>
      <td style="text-align:right;"><span data-tag="T1.qty">{qty}</span></td>
      <td style="text-align:right;">千位分隔符(<span data-tag="T1.subtotal">{subtotal}</span>, 2)</td>
    </tr>
  </tbody>
</table>
<p><!-- pagebreak --></p>
<h3>审批流程记录</h3>
{systemApprovalContent}
''';

      const String svgDataUri =
          'data:image/svg+xml;utf8,<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24"><rect width="24" height="24" fill="blue"/></svg>';

      final HtmlTemplateCompileContext ctx = HtmlTemplateCompileContext(
        documentId: 'wjc-contract-1',
        documentTitle: '采购合同打印单',
        printerName: '李工/LG01',
        printTime: DateTime(2026, 12, 29, 15, 0, 0),
        baseUrl: 'https://api.example.com',
        pageParam: '{"width":"210","height":"297","mt":"10","mb":"10","ml":"12","mr":"12","direction":"纵向"}',
        dictionaries: const <String, List<PrintDictionaryEntry>>{
          'deptDict': <PrintDictionaryEntry>[
            PrintDictionaryEntry(id: 'd1', enCode: 'ENG', fullName: '工程交付部'),
          ],
        },
        printData: <String, dynamic>{
          'billNo': 'HT-2026-0099',
          'status': 0,
          'deptCode': 'ENG',
          'signDate': '2026-12-29 08:00:00',
          'amount': 12345.67,
          'zeroVal': 0,
          'imgJson': '[{"url":"$svgDataUri"}]',
          'T1': <Map<String, dynamic>>[
            <String, dynamic>{'name': '钢筋', 'qty': 10, 'subtotal': 6000.5},
            <String, dynamic>{'name': '水泥', 'qty': 0, 'subtotal': 6345.17},
          ],
        },
        approvalRecords: const <PrintApprovalRecord>[
          PrintApprovalRecord(
            nodeName: '部门审批',
            approver: '陈经理',
            time: '2026-12-29 14:10:00',
            actionCode: 1,
            opinion: '同意签订',
            signature: PrintImageSource.url(svgDataUri),
          ),
        ],
      );

      final PrintDocument doc = const HtmlTemplateCompiler().compileDocument(
        htmlTemplate,
        ctx,
      );
      final PrintRichHtmlBlock rich =
          doc.blocks.whereType<PrintRichHtmlBlock>().first;

      // 校验系统变量、5 大函数、T1 子表循环展开、条码、图片、分页符与审批块均精准编译
      final List<PrintSpanGridBlock> tables =
          rich.blocks.whereType<PrintSpanGridBlock>().toList();
      expect(tables.length, 2);

      // 表 1 校验 5 大函数与零值保留
      final PrintSpanGridBlock mainTable = tables[0];
      expect(mainTable.rows[0].cells[1].value.plainText, 'HT-2026-0099');
      expect(mainTable.rows[0].cells[3].value.plainText, '草稿');
      expect(mainTable.rows[1].cells[1].value.plainText, '工程交付部');
      expect(mainTable.rows[1].cells[3].value.plainText, '2026-12-29');
      expect(mainTable.rows[2].cells[1].value.plainText, '12,345.67');
      expect(mainTable.rows[2].cells[3].value.plainText, '壹万贰仟叁佰肆拾伍元陆角柒分');
      expect(mainTable.rows[3].cells[1].value.plainText, '0');
      expect(mainTable.rows[3].cells[3].value, isA<PrintBarcodeCell>());
      expect(mainTable.rows[4].cells[1].value, isA<PrintBarcodeCell>());
      expect(mainTable.rows[4].cells[3].value, isA<PrintImageCell>());

      // 表 2 校验 thead 保留 + T1 两行循环展开
      final PrintSpanGridBlock subTable = tables[1];
      expect(subTable.rows.length, 3); // 1 header + 2 data rows
      expect(subTable.rows[0].isHeader, isTrue);
      expect(subTable.rows[1].cells[0].value.plainText, '钢筋');
      expect(subTable.rows[1].cells[2].value.plainText, '6,000.50');
      expect(subTable.rows[2].cells[1].value.plainText, '0');

      // 校验 pagebreak 与 approval block
      expect(rich.blocks.whereType<PrintPageBreakBlock>().length, 1);
      expect(rich.blocks.whereType<PrintApprovalBlock>().length, 1);

      // 端到端矢量 PDF 编译验证
      final Uint8List pdfBytes = await const PdfDocumentEngine().build(doc);
      expect(pdfBytes.length, greaterThan(1000));
      expect(String.fromCharCodes(pdfBytes.sublist(0, 5)), '%PDF-');
    });
  });
}
