import 'package:flutter/material.dart';
import 'package:pdf_export_print/pdf_export_print.dart';
import 'package:pdf_export_print/ui.dart';

void main() {
  runApp(const PdfExportPrintExampleApp());
}

class PdfExportPrintExampleApp extends StatelessWidget {
  const PdfExportPrintExampleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'pdf_export_print 1.0.0 Example',
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: const Color(0xFF2F6BFF),
        brightness: Brightness.light,
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: const Color(0xFF2F6BFF),
        brightness: Brightness.dark,
      ),
      home: const ExampleHomePage(),
    );
  }
}

class ExampleHomePage extends StatelessWidget {
  const ExampleHomePage({super.key});

  PrintDocument _buildSampleDocument() {
    final PrintFormSnapshot snapshot = PrintFormSnapshot(
      id: 'PO-2026-0001',
      title: '采购申请单',
      subtitle: '单据编号：PO-2026-0001',
      companyName: '某某智慧科技有限公司',
      barcode: const PrintBarcodeSpec.qr('PO-2026-0001', size: 54),
      sections: const <PrintFormSection>[
        PrintFormSection(id: 'base', title: '基础信息', order: 1),
        PrintFormSection(id: 'details', title: '采购明细', order: 2),
      ],
      fields: const <PrintFormField>[
        PrintFormField(
          key: 'applicant',
          label: '申请人',
          value: '张明',
          sectionId: 'base',
          span: 8,
          order: 1,
        ),
        PrintFormField(
          key: 'department',
          label: '申请部门',
          value: '供应链中心',
          sectionId: 'base',
          span: 8,
          order: 2,
        ),
        PrintFormField(
          key: 'urgent',
          label: '是否加急',
          value: false,
          fieldType: PrintFieldType.boolean,
          sectionId: 'base',
          span: 8,
          order: 3,
        ),
        PrintFormField(
          key: 'totalAmount',
          label: '申请总金额',
          value: 12850.50,
          fieldType: PrintFieldType.currency,
          prefix: '¥',
          sectionId: 'base',
          span: 12,
          order: 4,
        ),
        PrintFormField(
          key: 'remark',
          label: '采购说明',
          value: '用于华东仓储中心第四季度自动化扫码终端升级项目，需按合同约定分批验收交付。',
          fieldType: PrintFieldType.multiline,
          sectionId: 'base',
          span: 24,
          order: 5,
        ),
      ],
      subtables: const <PrintFormSubtable>[
        PrintFormSubtable(
          id: 'items',
          title: '物料清单',
          sectionId: 'details',
          headerGroups: <PrintTableHeaderGroup>[
            PrintTableHeaderGroup(
              title: '价格信息',
              columnKeys: <String>['qty', 'price', 'amount'],
            ),
          ],
          columns: <PrintFormSubtableColumn>[
            PrintFormSubtableColumn(key: 'name', title: '物料名称', widthFlex: 2.0),
            PrintFormSubtableColumn(key: 'spec', title: '规格型号', widthFlex: 1.5),
            PrintFormSubtableColumn(
              key: 'qty',
              title: '数量',
              widthFlex: 0.9,
              alignment: PrintTextAlignment.right,
              fieldType: PrintFieldType.number,
              enableSummary: true,
              summaryPrecision: 0,
            ),
            PrintFormSubtableColumn(
              key: 'price',
              title: '单价',
              widthFlex: 1.1,
              alignment: PrintTextAlignment.right,
              fieldType: PrintFieldType.currency,
            ),
            PrintFormSubtableColumn(
              key: 'amount',
              title: '小计',
              widthFlex: 1.2,
              alignment: PrintTextAlignment.right,
              fieldType: PrintFieldType.currency,
              enableSummary: true,
              summaryPrecision: 2,
            ),
          ],
          rows: <Map<String, Object?>>[
            <String, Object?>{
              'name': '工业扫码枪',
              'spec': 'DS-9200',
              'qty': 5,
              'price': 1250.10,
              'amount': 6250.50,
            },
            <String, Object?>{
              'name': '热敏标签打印机',
              'spec': 'LP-400',
              'qty': 3,
              'price': 2200.00,
              'amount': 6600.00,
            },
          ],
        ),
      ],
      approvals: const <PrintApprovalRecord>[
        PrintApprovalRecord(
          nodeName: '部门主管审批',
          approver: '李华',
          time: '2026-12-29 09:30:00',
          actionCode: 1,
          opinion: '预算充足，同意采购。',
        ),
      ],
      footerItems: const <PrintFooterItem>[
        PrintFooterItem(key: 'maker', label: '制单人', value: PrintTextCell('张明')),
        PrintFooterItem(key: 'reviewer', label: '审核人', value: PrintTextCell('李华')),
        PrintFooterItem(
          key: 'date',
          label: '打印日期',
          value: PrintTextCell('2026-12-29'),
        ),
      ],
    );

    return const DefaultLayoutBuilder().build(
      snapshot,
      theme: PrintThemeData.cleanDetail(),
      chrome: const PrintPageChrome(
        showPageNumbers: true,
        watermark: PrintWatermarkConfig(
          enabled: false,
          text: '内部单据 · {userName}',
        ),
        variables: <String, String>{'userName': '张明'},
      ),
    );
  }

  PrintDocument _buildSampleHtmlDocument() {
    const String html = '''
<h2 style="text-align:center;">WJC 富文本模板示例</h2>
<table border="1" style="width:100%; border-collapse:collapse;">
  <tbody>
    <tr>
      <td style="width:25%; background-color:#f1f5f9;"><strong>单号</strong></td>
      <td style="width:25%;"><span data-tag="headTable.billNo">{billNo}</span></td>
      <td style="width:25%; background-color:#f1f5f9;"><strong>状态</strong></td>
      <td style="width:25%;">静态选项(<span data-tag="headTable.status">{status}</span>, "1:已审核,0:草稿")</td>
    </tr>
    <tr>
      <td style="background-color:#f1f5f9;"><strong>金额</strong></td>
      <td>千位分隔符(<span data-tag="headTable.amount">{amount}</span>, 2)</td>
      <td style="background-color:#f1f5f9;"><strong>大写</strong></td>
      <td>大写金额(<span data-tag="headTable.amount">{amount}</span>)</td>
    </tr>
  </tbody>
</table>
<p>打印人：{systemPrinter} | 打印时间：{systemPrintTime}</p>
''';
    return const HtmlTemplateCompiler().compileDocument(
      html,
      HtmlTemplateCompileContext(
        documentId: 'html-demo',
        documentTitle: 'WJC 模板示例',
        printerName: '张明/ZM001',
        printTime: DateTime(2026, 12, 29, 10, 30),
        printData: <String, dynamic>{
          'billNo': 'WJC-2026-888',
          'status': 0,
          'amount': 12345.67,
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('pdf_export_print 1.0.0')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              FilledButton.icon(
                icon: const Icon(Icons.description),
                label: const Text('打开表单快照打印工作台'),
                onPressed: () {
                  showPrintPreviewStudio(
                    context,
                    document: _buildSampleDocument(),
                  );
                },
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                icon: const Icon(Icons.code),
                label: const Text('打开 WJC HTML 模板矢量预览'),
                onPressed: () {
                  showPrintPreviewStudio(
                    context,
                    document: _buildSampleHtmlDocument(),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
