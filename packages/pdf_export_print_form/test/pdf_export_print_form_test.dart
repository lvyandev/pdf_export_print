import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:junny_form/junny_form.dart';
import 'package:pdf_export_print/pdf_export_print.dart';
import 'package:pdf_export_print/pdf_widgets.dart' as pw;
import 'package:pdf_export_print_form/pdf_export_print_form.dart';

void main() {
  JunnyFormSchema buildOrderSchema() {
    return JunnyFormSchema(
      title: '物资采购申请单',
      sections: const <JunnyFormSectionSchema>[
        JunnyFormSectionSchema(id: 'base', title: '基础信息', order: 1),
        JunnyFormSectionSchema(id: 'detail', title: '采购明细', order: 2),
      ],
      fields: <JunnyFormFieldSchema>[
        const JunnyFormFieldSchema(
          name: 'docNo',
          title: '单据编号',
          sectionId: 'base',
          order: 1,
        ),
        const JunnyFormFieldSchema(
          name: 'isUrgent',
          title: '是否加急',
          kind: JunnyFormFieldKind.boolean,
          sectionId: 'base',
          order: 2,
        ),
        const JunnyFormFieldSchema(
          name: 'discount',
          title: '折扣额',
          kind: JunnyFormFieldKind.number,
          sectionId: 'base',
          order: 3,
        ),
        const JunnyFormFieldSchema(
          name: 'secretMargin',
          title: '内部毛利',
          sectionId: 'base',
          order: 4,
          visible: true,
          authorizedVisible: false, // IO-02: 无权查看字段不得被脚本显隐突破
        ),
        const JunnyFormFieldSchema(
          name: 'remark',
          title: '备注说明',
          kind: JunnyFormFieldKind.multiline,
          sectionId: 'base',
          order: 5,
        ),
        JunnyFormFieldSchema(
          name: 'items',
          title: '物资明细表',
          kind: JunnyFormFieldKind.subtable,
          sectionId: 'detail',
          order: 10,
          subtableCode: 'order_items',
          subtableColumns: const <JunnySubtableColumnSchema>[
            JunnySubtableColumnSchema(key: 'name', title: '物资名称'),
            JunnySubtableColumnSchema(
              key: 'qty',
              title: '数量',
              valueType: JunnySubtableColumnValueType.number,
              alignment: JunnyFieldPrintAlignment.end,
              enableSummary: true,
            ),
            JunnySubtableColumnSchema(
              key: 'amount',
              title: '金额',
              valueType: JunnySubtableColumnValueType.currency,
              alignment: JunnyFieldPrintAlignment.end,
              enableSummary: true,
            ),
          ],
        ),
        const JunnyFormFieldSchema(
          name: 'attachments',
          title: '单据附件',
          kind: JunnyFormFieldKind.attachment,
          sectionId: 'detail',
          order: 11,
        ),
      ],
    );
  }

  Map<String, dynamic> buildSampleData() {
    return <String, dynamic>{
      'id': 'PO-2026-001',
      'docNo': 'CG-20261229-001',
      'isUrgent': false, // IO-03: false 不可吞空
      'discount': 0, // IO-03: 0 不可吞空
      'secretMargin': '35%', // IO-02: 权限隐藏不可输出
      'remark': '<b>纯文本不应被当HTML</b>', // IO-04: 纯文本安全渲染
      'items': <Map<String, dynamic>>[
        <String, dynamic>{'name': '钢筋 HRB400', 'qty': 2, 'amount': 0.1},
        <String, dynamic>{'name': '水泥 P.O 42.5', 'qty': 3, 'amount': 0.2},
      ],
      'attachments': <String, dynamic>{
        'attachments': <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'f-1',
            'originalName': '采购合同.pdf',
            'fileSize': 20480,
          },
        ],
      },
    };
  }

  PrintThemeData offlineTestTheme() {
    return PrintThemeData.erpGrid(
      regularFont: pw.Font.helvetica(),
      boldFont: pw.Font.helveticaBold(),
    );
  }

  group('pdf_export_print_form end-to-end bridge', () {
    test('JunnyFormSchemaPrintX builds valid PDF without mounting widgets & enforces IO-02/03/04', () async {
      final JunnyFormSchema schema = buildOrderSchema();
      final PrintDocument doc = schema.toPrintDocument(
        buildSampleData(),
        theme: offlineTestTheme(),
        approvals: const <PrintApprovalRecord>[
          PrintApprovalRecord(
            nodeName: '部门审批',
            approver: '李华',
            actionCode: 1,
            opinion: '同意采购',
          ),
        ],
      );

      // 校验主表网格字段
      final PrintGridBlock baseGrid = doc.blocks
          .whereType<PrintGridBlock>()
          .firstWhere((PrintGridBlock b) => b.id == 'grid_base');

      // IO-02: 无权限字段有效可见性为 false
      final PrintGridItem? secret = baseGrid.items
          .where((PrintGridItem i) => i.key == 'secretMargin')
          .firstOrNull;
      expect(secret == null || !secret.effectiveVisible, isTrue);

      // IO-03: 0 和 false 完整保留，不吞为空白
      final PrintGridItem discount = baseGrid.items.firstWhere(
        (PrintGridItem i) => i.key == 'discount',
      );
      expect(discount.value.plainText, '0');
      final PrintGridItem urgent = baseGrid.items.firstWhere(
        (PrintGridItem i) => i.key == 'isUrgent',
      );
      expect(urgent.value.plainText, isNotEmpty);

      // IO-04: 多行备注原样纯文本保留且自动占满 24 格
      final PrintGridItem remark = baseGrid.items.firstWhere(
        (PrintGridItem i) => i.key == 'remark',
      );
      expect(remark.span, 24);
      expect(remark.value.plainText, '<b>纯文本不应被当HTML</b>');

      // 子表块正确生成含 2 行与合计开启
      final PrintTableBlock table = doc.blocks.whereType<PrintTableBlock>().first;
      expect(table.id, 'order_items');
      expect(table.rows.length, 2);
      expect(table.showSummaryRow, isTrue);

      // 附件与审批块存在
      expect(doc.blocks.whereType<PrintGalleryBlock>().length, 1);
      expect(doc.blocks.whereType<PrintApprovalBlock>().length, 1);

      // 输出真实有效 %PDF- 字节流
      final Uint8List pdfBytes = await const PdfDocumentEngine().build(doc);
      expect(pdfBytes.length, greaterThan(500));
      expect(String.fromCharCodes(pdfBytes.take(5)), '%PDF-');
    });

    test('JunnyFormControllerPrintX exports mounted + headless fields and generates PDF', () async {
      final JunnyFormController controller = JunnyFormController(
        initialValue: buildSampleData(),
        schema: buildOrderSchema(),
      );
      addTearDown(controller.dispose);

      final Uint8List pdfBytes = await controller.buildPdfBytes(
        theme: offlineTestTheme(),
        companyName: '联小君工程科技有限公司',
        barcode: const PrintBarcodeSpec.qr('PO-2026-001'),
      );
      expect(pdfBytes.length, greaterThan(500));
      expect(String.fromCharCodes(pdfBytes.take(5)), '%PDF-');
    });

    test('JunnyFormSchemaPrintX builds batch documents and opens studio UI', () async {
      final JunnyFormSchema schema = buildOrderSchema();
      final List<PrintDocument> batchDocs = schema.buildBatchDocuments(
        <Map<String, dynamic>>[
          buildSampleData(),
          <String, dynamic>{...buildSampleData(), 'id': 'PO-2026-002', 'docNo': 'CG-002'},
        ],
        theme: offlineTestTheme(),
      );
      expect(batchDocs.length, 2);
      expect(batchDocs[0].id, 'PO-2026-001');
      expect(batchDocs[1].id, 'PO-2026-002');

      final BatchPrintResult batchRes = await const PdfDocumentEngine().buildBatch(batchDocs);
      expect(batchRes.isComplete, isTrue);
      expect(batchRes.succeededIds, <String>['PO-2026-001', 'PO-2026-002']);
      expect(String.fromCharCodes(batchRes.pdfBytes!.take(5)), '%PDF-');
    });

    testWidgets('controller.openPrintPreview launches PrintPreviewStudio in one line', (
      WidgetTester tester,
    ) async {
      final JunnyFormController controller = JunnyFormController(
        initialValue: buildSampleData(),
        schema: buildOrderSchema(),
      );
      addTearDown(controller.dispose);

      tester.view.physicalSize = const Size(900, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (BuildContext context) {
              return Scaffold(
                body: ElevatedButton(
                  onPressed: () {
                    controller.openPrintPreview(
                      context,
                      theme: offlineTestTheme(),
                      previewBuilder: (
                        BuildContext _,
                        Future<Uint8List> Function() _,
                        PrintDocument doc,
                        PrintPageSetup _,
                      ) => Center(child: Text('STUDIO:${doc.title}')),
                    );
                  },
                  child: const Text('打开打印预览'),
                ),
              );
            },
          ),
        ),
      );

      await tester.tap(find.text('打开打印预览'));
      await tester.pumpAndSettle();

      expect(find.text('STUDIO:物资采购申请单'), findsOneWidget);
    });

    test('subtableVisibilityOverrides hides conditional subtable while strictly enforcing IO-02', () {
      final JunnyFormSchema schemaWithTwoSubtables = JunnyFormSchema(
        title: '双子表条件打印单',
        sections: const <JunnyFormSectionSchema>[
          JunnyFormSectionSchema(id: 'base', title: '基础信息', order: 1),
        ],
        fields: <JunnyFormFieldSchema>[
          const JunnyFormFieldSchema(
            name: 'docNo',
            title: '单据编号',
            sectionId: 'base',
            order: 1,
          ),
          JunnyFormFieldSchema(
            name: 'deductions',
            title: '审核扣减明细',
            kind: JunnyFormFieldKind.subtable,
            sectionId: 'base',
            order: 2,
            subtableCode: 'deduction_list',
            subtableColumns: const <JunnySubtableColumnSchema>[
              JunnySubtableColumnSchema(key: 'reason', title: '扣减原因'),
            ],
          ),
          JunnyFormFieldSchema(
            name: 'secretSub',
            title: '内部保密成本子表',
            kind: JunnyFormFieldKind.subtable,
            sectionId: 'base',
            order: 3,
            subtableCode: 'secret_cost_list',
            authorizedVisible: false, // IO-02 权限隐藏
            subtableColumns: const <JunnySubtableColumnSchema>[
              JunnySubtableColumnSchema(key: 'cost', title: '内部成本'),
            ],
          ),
        ],
      );

      final Map<String, dynamic> data = <String, dynamic>{
        'docNo': 'DOC-100',
        'deductions': <Map<String, dynamic>>[
          <String, dynamic>{'reason': '延期扣款'},
        ],
        'secretSub': <Map<String, dynamic>>[
          <String, dynamic>{'cost': 9999},
        ],
      };

      // 默认可见 deduction_list，不可见 secret_cost_list
      final PrintDocument defaultDoc = schemaWithTwoSubtables.toPrintDocument(
        data,
        theme: offlineTestTheme(),
      );
      expect(
        defaultDoc.blocks
            .whereType<PrintTableBlock>()
            .map((PrintTableBlock t) => t.id)
            .toList(),
        <String>['deduction_list'],
      );

      // subtableVisibilityOverrides 隐藏 deduction_list 且尝试强制开启无权子表 secret_cost_list
      final PrintDocument overriddenDoc = schemaWithTwoSubtables.toPrintDocument(
        data,
        theme: offlineTestTheme(),
        subtableVisibilityOverrides: const <String, bool>{
          'deduction_list': false,
          'secret_cost_list': true, // IO-02 绝不允许突破
        },
      );
      expect(overriddenDoc.blocks.whereType<PrintTableBlock>(), isEmpty);

      // Controller 侧同步支持 subtableVisibilityOverrides
      final JunnyFormController controller = JunnyFormController(
        initialValue: data,
        schema: schemaWithTwoSubtables,
      );
      addTearDown(controller.dispose);
      final PrintDocument ctrlDoc = controller.toPrintDocument(
        theme: offlineTestTheme(),
        subtableVisibilityOverrides: const <String, bool>{
          'deduction_list': false,
        },
      );
      expect(ctrlDoc.blocks.whereType<PrintTableBlock>(), isEmpty);
    });

    testWidgets('openPrintPreview passes through availablePresets, onPresetSelected, onSavePreset & presetStore', (
      WidgetTester tester,
    ) async {
      final JunnyFormController controller = JunnyFormController(
        initialValue: buildSampleData(),
        schema: buildOrderSchema(),
      );
      addTearDown(controller.dispose);

      final InMemoryPrintPresetStore store = InMemoryPrintPresetStore();
      PrintLayoutPreset? savedPreset;

      tester.view.physicalSize = const Size(1280, 860);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (BuildContext context) {
              return Scaffold(
                body: ElevatedButton(
                  onPressed: () {
                    controller.openPrintPreview(
                      context,
                      theme: offlineTestTheme(),
                      localizations: const PrintStudioLocalizations.zh(),
                      availablePresets: const <PrintLayoutPreset>[
                        PrintLayoutPreset(
                          id: 'tpl_a',
                          name: '采购标准模板',
                          titleOverride: '采购模板标题A',
                        ),
                      ],
                      onPresetSelected: (PrintLayoutPreset p) => p,
                      onSavePreset: (PrintLayoutPreset p) => savedPreset = p,
                      presetStore: store,
                      persistenceKey: 'form_bridge_pref',
                      previewBuilder: (
                        BuildContext _,
                        Future<Uint8List> Function() _,
                        PrintDocument doc,
                        PrintPageSetup _,
                      ) => Center(child: Text('BRIDGE:${doc.title}')),
                    );
                  },
                  child: const Text('启动桥接预览'),
                ),
              );
            },
          ),
        ),
      );

      await tester.tap(find.text('启动桥接预览'));
      await tester.pumpAndSettle();

      // 切换透传的后端模板并保存
      await tester.tap(find.text('采购标准模板'));
      await tester.pumpAndSettle();
      expect(find.text('BRIDGE:采购模板标题A'), findsOneWidget);

      await tester.tap(find.text('保存配置'));
      await tester.pumpAndSettle();
      expect(savedPreset?.id, 'tpl_a');
      expect(store.containsKey('form_bridge_pref'), isTrue);
    });

    testWidgets('openBatchPrintPreview passes through onPrintBatch & onShareBatch callbacks', (
      WidgetTester tester,
    ) async {
      final JunnyFormSchema schema = buildOrderSchema();
      BatchPrintResult? sharedBatchResult;
      List<PrintDocument>? sharedBatchDocs;

      tester.view.physicalSize = const Size(1280, 860);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (BuildContext context) {
              return Scaffold(
                body: ElevatedButton(
                  onPressed: () {
                    schema.openBatchPrintPreview(
                      context,
                      records: <Map<String, dynamic>>[
                        buildSampleData(),
                        <String, dynamic>{
                          ...buildSampleData(),
                          'id': 'PO-2026-002',
                          'docNo': 'CG-2026-002',
                        },
                      ],
                      theme: offlineTestTheme(),
                      localizations: const PrintStudioLocalizations.zh(),
                      onShareBatch: (
                        BatchPrintResult result,
                        List<PrintDocument> docs,
                      ) {
                        sharedBatchResult = result;
                        sharedBatchDocs = docs;
                      },
                      previewBuilder: (
                        BuildContext _,
                        Future<Uint8List> Function() _,
                        PrintDocument doc,
                        PrintPageSetup _,
                      ) => Center(child: Text('BATCH_BRIDGE:${doc.id}')),
                    );
                  },
                  child: const Text('启动批量桥接预览'),
                ),
              );
            },
          ),
        ),
      );

      await tester.tap(find.text('启动批量桥接预览'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('导出 PDF'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('导出全部 2 份（合并 PDF）'));
      await tester.pumpAndSettle();

      expect(sharedBatchResult, isNotNull);
      expect(sharedBatchResult!.isComplete, isTrue);
      expect(sharedBatchResult!.succeededIds, <String>['PO-2026-001', 'PO-2026-002']);
      expect(sharedBatchDocs?.length, 2);
      expect(String.fromCharCodes(sharedBatchResult!.pdfBytes!.take(5)), '%PDF-');
    });
  });
}
