import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_export_print/pdf_export_print.dart';
import 'package:pdf_export_print/ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const String tinySvgDataUri =
      'data:image/svg+xml;utf8,<svg xmlns="http://www.w3.org/2000/svg" width="32" height="16"><rect width="32" height="16" fill="#2F6BFF"/></svg>';

  PrintDocument buildMultiSectionDocument({
    bool includeLogo = true,
    bool includeFooter = false,
  }) {
    return const DefaultLayoutBuilder().build(
      PrintFormSnapshot(
        id: 'po_v130',
        title: '物资采购申请单',
        companyName: '原始科技有限公司',
        logo: includeLogo ? const PrintImageSource.url(tinySvgDataUri) : null,
        barcode: const PrintBarcodeSpec.qr('PO-V130-001', size: 42),
        sections: const <PrintFormSection>[
          PrintFormSection(id: 'section_0', title: '基础信息', order: 1),
          PrintFormSection(id: 'section_1', title: '财务信息', order: 2),
        ],
        fields: const <PrintFormField>[
          PrintFormField(
            key: 'docNo',
            label: '单据编号',
            value: 'CG-2026-001',
            sectionId: 'section_0',
            order: 1,
          ),
          PrintFormField(
            key: 'applicant',
            label: '申请人',
            value: '张明',
            sectionId: 'section_0',
            order: 2,
          ),
          PrintFormField(
            key: 'secretCost',
            label: '内部成本价',
            value: '8888.00',
            sectionId: 'section_0',
            order: 3,
            visible: true,
            authorizedVisible: false, // IO-02 权限隐藏
          ),
          PrintFormField(
            key: 'amount',
            label: '申请总金额',
            value: 15200.50,
            fieldType: PrintFieldType.currency,
            sectionId: 'section_1',
            order: 4,
          ),
          PrintFormField(
            key: 'remark',
            label: '备注说明',
            value: '',
            sectionId: 'section_1',
            order: 5,
          ),
        ],
        subtables: const <PrintFormSubtable>[
          PrintFormSubtable(
            id: 'table_materialList',
            title: '物资明细表',
            columns: <PrintFormSubtableColumn>[
              PrintFormSubtableColumn(key: 'materialName', title: '物资名称'),
              PrintFormSubtableColumn(
                key: 'qty',
                title: '数量',
                enableSummary: true,
              ),
              PrintFormSubtableColumn(
                key: 'secretUnitCost',
                title: '成本单价',
                authorizedVisible: false, // IO-02 权限隐藏列
              ),
              PrintFormSubtableColumn(
                key: 'subtotal',
                title: '小计金额',
                enableSummary: true,
              ),
            ],
            rows: <Map<String, Object?>>[
              <String, Object?>{
                'materialName': '钢筋 HRB400',
                'qty': 10,
                'secretUnitCost': 99,
                'subtotal': 4500,
              },
              <String, Object?>{
                'materialName': '水泥 P.O 42.5',
                'qty': 20,
                'secretUnitCost': 50,
                'subtotal': 10700.5,
              },
            ],
          ),
        ],
        approvals: const <PrintApprovalRecord>[
          PrintApprovalRecord(
            nodeName: '项目经理审批',
            approver: '陈工',
            time: '2026-12-30 10:00:00',
            actionCode: 1,
            opinion: '同意采购',
          ),
        ],
        footerItems: includeFooter
            ? PrintFooterPresets.standard3
            : const <PrintFooterItem>[],
        metadata: const <String, Object?>{
          'projectCode': 'PRJ-GZ-2026',
          'docNo': 'CG-2026-001',
        },
      ),
    );
  }

  group('1. WebFrameworkTemplateCodec real protocol & multi-section applyTo', () {
    test('decodes real web_framework printContent JSON & applies cleanly to multi-section DefaultLayoutBuilder doc', () {
      const WebFrameworkTemplateCodec codec = WebFrameworkTemplateCodec();
      final Map<String, dynamic> realPrintContent = <String, dynamic>{
        'printing': <String, dynamic>{
          'isPortrait': false,
          'borderList': <String>['01', '02', '03'],
        },
        'printMainList': <Map<String, dynamic>>[
          <String, dynamic>{
            'show': true,
            'sorts': 1,
            'columnName': '表头描述',
            'columnCode': 'companyFullName',
            'columnValue': '广州联君建设集团有限公司',
            'statusCode': '01',
          },
          <String, dynamic>{
            'show': true,
            'sorts': 2,
            'columnName': '单据名称',
            'columnCode': 'title',
            'columnValue': '物资采购审批单（标准版）',
            'statusCode': '01',
          },
          <String, dynamic>{
            'show': true,
            'sorts': 3,
            'columnName': '审批记录',
            'columnCode': 'approvalRecord',
            'columnValue': '',
            'statusCode': '01',
          },
          <String, dynamic>{
            'show': false,
            'sorts': 4,
            'columnName': '是否显示图标',
            'columnCode': 'logoShow',
            'columnValue': '',
            'statusCode': '01',
          },
          <String, dynamic>{
            'show': false,
            'sorts': 5,
            'columnName': '启用水印',
            'columnCode': 'enableWatermark',
            'columnValue': '',
            'statusCode': '01',
          },
        ],
        'masterDataList': <Map<String, dynamic>>[
          <String, dynamic>{
            'show': true,
            'sorts': 2,
            'columnName': '单据编号',
            'columnCode': 'docNo',
            'statusCode': '01',
            'width': 8,
            'labelWidth': 160,
          },
          <String, dynamic>{
            'show': true,
            'sorts': 1,
            'columnName': '申请人',
            'columnCode': 'applicant',
            'statusCode': '01',
            'width': 16,
            'labelWidth': 160,
          },
          <String, dynamic>{
            // 试图通过模板打开无权限字段，必须被 IO-02 拦截
            'show': true,
            'sorts': 3,
            'columnName': '内部成本价',
            'columnCode': 'secretCost',
            'statusCode': '01',
            'width': 12,
          },
          <String, dynamic>{
            'show': false,
            'sorts': 4,
            'columnName': '备注说明',
            'columnCode': 'remark',
            'statusCode': '01',
            'width': 24,
          },
          <String, dynamic>{
            'show': true,
            'sorts': 5,
            'columnName': '所属项目编码',
            'columnCode': 'customProjCode',
            'columnValue': 'projectCode',
            'statusCode': '02',
            'typeCode': '01', // 动态取数据
            'width': 12,
          },
          <String, dynamic>{
            'show': true,
            'sorts': 6,
            'columnName': '保密声明',
            'columnCode': 'customFixedNotice',
            'columnValue': '内部流转专用',
            'statusCode': '02',
            'typeCode': '02', // 固定文案
            'width': 24,
          },
        ],
        'list': <Map<String, dynamic>>[
          <String, dynamic>{
            'valueCode': 'materialList',
            'subTableName': '物资明细表',
            'tableList': <Map<String, dynamic>>[
              <String, dynamic>{
                'show': true,
                'sorts': 2,
                'columnCode': 'materialName',
                'width': 2.0,
              },
              <String, dynamic>{
                'show': true,
                'sorts': 1,
                'columnCode': 'qty',
                'width': 0.8,
              },
              <String, dynamic>{
                // 试图打开无权限子表列，必须被 IO-02 拦截
                'show': true,
                'sorts': 3,
                'columnCode': 'secretUnitCost',
                'width': 1.0,
              },
              <String, dynamic>{
                'show': false,
                'sorts': 4,
                'columnCode': 'subtotal',
                'width': 1.4,
              },
            ],
          },
        ],
        'approvalRecordList': <Map<String, dynamic>>[
          <String, dynamic>{
            'show': true,
            'sorts': 2,
            'columnCode': 'assigneeName',
            'width': 15,
          },
          <String, dynamic>{
            'show': true,
            'sorts': 1,
            'columnCode': 'nodeName',
            'width': 25,
          },
          <String, dynamic>{
            'show': false,
            'sorts': 3,
            'columnCode': 'autograph',
            'width': 15,
          },
          <String, dynamic>{
            'show': true,
            'sorts': 4,
            'columnCode': 'executeDate',
            'width': 15,
          },
          <String, dynamic>{
            'show': true,
            'sorts': 5,
            'columnCode': 'comment',
            'width': 30,
          },
        ],
        'printFooterList': <Map<String, dynamic>>[],
      };

      final PrintLayoutPreset preset = codec.decode(realPrintContent);
      expect(preset.pageSetup?.orientation, PrintOrientation.landscape);
      expect(preset.borderRegions?.main, isTrue);
      expect(preset.borderRegions?.table, isTrue);
      expect(preset.borderRegions?.approval, isTrue);
      expect(preset.borderRegions?.footer, isFalse);

      // 表头配置分离解析
      expect(preset.companyNameOverride, '广州联君建设集团有限公司');
      expect(preset.showCompanyName, isTrue);
      expect(preset.titleOverride, '物资采购审批单（标准版）');
      expect(preset.showHeaderLogo, isFalse);
      expect(preset.mainLabelWidthRatio, closeTo(0.4, 0.001)); // 160 / 400

      // 自定义字段解析
      final PrintBlockPreset mainBp = preset.blocks.firstWhere(
        (PrintBlockPreset b) => b.id == 'main_grid',
      );
      expect(mainBp.fieldOrder!.first, 'applicant'); // sorts: 1 < 2
      expect(mainBp.fieldOrder![1], 'docNo');
      expect(mainBp.fieldSpans['docNo'], 8);
      expect(mainBp.fieldSpans['applicant'], 16);
      expect(mainBp.customFields.length, 2);
      expect(mainBp.customFields[0].isDynamic, isTrue);
      expect(mainBp.customFields[0].value, 'projectCode');
      expect(mainBp.customFields[1].isDynamic, isFalse);
      expect(mainBp.customFields[1].value, '内部流转专用');

      // 应用到多 Section DefaultLayoutBuilder 文档
      final PrintDocument baseDoc = buildMultiSectionDocument();
      final PrintDocument applied = preset.applyTo(baseDoc);

      // 抬头覆盖生效 & Logo 已隐藏
      expect(applied.title, '物资采购审批单（标准版）');
      final PrintHeaderBlock header =
          applied.blocks.whereType<PrintHeaderBlock>().single;
      expect(header.title, '物资采购审批单（标准版）');
      expect(header.companyName, '广州联君建设集团有限公司');
      expect(header.logo, isNull);

      // 多 Section 主表均命中 main_grid 回退匹配
      final List<PrintGridBlock> grids =
          applied.blocks.whereType<PrintGridBlock>().toList();
      expect(grids.length, 2);
      final PrintGridBlock sec0 = grids[0];
      final PrintGridBlock sec1 = grids[1];
      expect(sec0.labelWidthRatio, closeTo(0.4, 0.001));
      expect(sec1.labelWidthRatio, closeTo(0.4, 0.001));

      // sec0 字段按 sorts 排序（applicant 在 docNo 之前），且自定义字段不重复出现在 sec0
      expect(sec0.items[0].key, 'applicant');
      expect(sec0.items[0].span, 16);
      expect(sec0.items[1].key, 'docNo');
      expect(sec0.items[1].span, 8);
      expect(sec0.items.any((PrintGridItem e) => e.key == 'customProjCode'), isFalse);

      // IO-02 严守：secretCost 即使在模板中 show:true，effectiveVisible 仍为 false
      final PrintGridItem secretItem = sec0.items.firstWhere(
        (PrintGridItem e) => e.key == 'secretCost',
      );
      expect(secretItem.authorizedVisible, isFalse);
      expect(secretItem.effectiveVisible, isFalse);

      // sec1（最后一个可见主表区块）：remark 隐藏，且 2 个自定义字段挂在末尾并正确解析动态/固定值
      final PrintGridItem remarkItem = sec1.items.firstWhere(
        (PrintGridItem e) => e.key == 'remark',
      );
      expect(remarkItem.effectiveVisible, isFalse);
      final PrintGridItem customDyn = sec1.items.firstWhere(
        (PrintGridItem e) => e.key == 'customProjCode',
      );
      expect(customDyn.value.plainText, 'PRJ-GZ-2026');
      final PrintGridItem customFixed = sec1.items.firstWhere(
        (PrintGridItem e) => e.key == 'customFixedNotice',
      );
      expect(customFixed.value.plainText, '内部流转专用');
      expect(customFixed.span, 24);

      // 子表 table_materialList 成功匹配 materialList
      final PrintTableBlock table =
          applied.blocks.whereType<PrintTableBlock>().single;
      expect(table.columns[0].key, 'qty'); // sorts: 1
      expect(table.columns[1].key, 'materialName'); // sorts: 2
      expect(table.columns[1].widthFlex, 2.0);
      // IO-02 严守：子表无权列 secretUnitCost 仍为不可见
      final PrintTableColumn secretCol = table.columns.firstWhere(
        (PrintTableColumn c) => c.key == 'secretUnitCost',
      );
      expect(secretCol.effectiveVisible, isFalse);
      final PrintTableColumn subTotalCol = table.columns.firstWhere(
        (PrintTableColumn c) => c.key == 'subtotal',
      );
      expect(subTotalCol.effectiveVisible, isFalse);

      // 审批记录列别名归一（autograph->signature 隐藏，nodeName 排第一，approver 排第二，time 宽度生效）
      final PrintApprovalBlock approval =
          applied.blocks.whereType<PrintApprovalBlock>().single;
      expect(approval.visible, isTrue);
      expect(approval.columns[0].key, 'nodeName');
      expect(approval.columns[1].key, 'approver');
      expect(
        approval.columns
            .firstWhere((PrintApprovalColumn c) => c.key == 'signature')
            .visible,
        isFalse,
      );
      expect(
        approval.columns
            .firstWhere((PrintApprovalColumn c) => c.key == 'opinion')
            .widthFlex,
        30,
      );

      // 编码往返一致性校验
      final Map<String, dynamic> encoded = codec.encode(preset);
      final PrintLayoutPreset roundTripped = codec.decode(encoded);
      expect(roundTripped.titleOverride, preset.titleOverride);
      expect(roundTripped.companyNameOverride, preset.companyNameOverride);
      expect(roundTripped.showHeaderLogo, isFalse);
      expect(roundTripped.borderRegions, preset.borderRegions);
    });

    test('approvalRecord.show == false in printMainList hides PrintApprovalBlock even without approvalRecordList', () {
      const WebFrameworkTemplateCodec codec = WebFrameworkTemplateCodec();
      final PrintLayoutPreset preset = codec.decode(<String, dynamic>{
        'printMainList': <Map<String, dynamic>>[
          <String, dynamic>{
            'columnCode': 'approvalRecord',
            'show': false,
          },
          <String, dynamic>{
            'columnCode': 'companyFullName',
            'show': false,
          },
        ],
      });

      final PrintDocument applied = preset.applyTo(buildMultiSectionDocument());
      final PrintHeaderBlock header =
          applied.blocks.whereType<PrintHeaderBlock>().single;
      expect(header.companyName, isNull);
      final PrintApprovalBlock approval =
          applied.blocks.whereType<PrintApprovalBlock>().single;
      expect(approval.visible, isFalse);
    });
  });

  group('2. PrintLayoutPreset serialization, sign-off footer synthesis & IO-02', () {
    test('new preset fields round-trip losslessly via toJson/fromJson & synthesize sign-off footer', () {
      final PrintLayoutPreset preset = PrintLayoutPreset(
        id: 'tpl_finance',
        name: '财务审批模板',
        titleOverride: '财务付款单',
        companyNameOverride: '联小君财务部',
        showCompanyName: true,
        showHeaderLogo: false,
        mainLabelWidthRatio: 0.42,
        showSignOffFooter: true,
        customFooterItems: PrintFooterPresets.finance4,
        blocks: const <PrintBlockPreset>[
          PrintBlockPreset(
            id: 'main_grid',
            customFields: <PrintCustomFieldSpec>[
              PrintCustomFieldSpec(
                key: 'cf_1',
                label: '自定义固定栏',
                value: '加急件',
                isDynamic: false,
                span: 12,
              ),
            ],
          ),
        ],
      );

      final Map<String, dynamic> json = preset.toJson();
      final PrintLayoutPreset restored = PrintLayoutPreset.fromJson(json);

      expect(restored.titleOverride, '财务付款单');
      expect(restored.companyNameOverride, '联小君财务部');
      expect(restored.showCompanyName, isTrue);
      expect(restored.showHeaderLogo, isFalse);
      expect(restored.mainLabelWidthRatio, closeTo(0.42, 0.0001));
      expect(restored.showSignOffFooter, isTrue);
      expect(restored.customFooterItems?.length, 4);
      expect(restored.customFooterItems?.map((PrintFooterItem e) => e.label), <String>[
        '制单人',
        '审核',
        '财务审核',
        '批准',
      ]);
      expect(restored.blocks.single.customFields.single, preset.blocks.single.customFields.single);

      // 原文档无 PrintFooterBlock，applyTo 自动在末尾合成 4 栏签字栏
      final PrintDocument baseWithoutFooter = buildMultiSectionDocument(
        includeFooter: false,
      );
      expect(baseWithoutFooter.blocks.whereType<PrintFooterBlock>(), isEmpty);

      final PrintDocument applied = restored.applyTo(baseWithoutFooter);
      final PrintFooterBlock footer =
          applied.blocks.whereType<PrintFooterBlock>().single;
      expect(footer.visible, isTrue);
      expect(footer.items.length, 4);
      expect(footer.items[2].label, '财务审核');

      // showSignOffFooter = false 隐藏已有 footer
      final PrintDocument hiddenFooterDoc = restored
          .copyWith(showSignOffFooter: false)
          .applyTo(buildMultiSectionDocument(includeFooter: true));
      expect(
        hiddenFooterDoc.blocks.whereType<PrintFooterBlock>().single.visible,
        isFalse,
      );
    });
  });

  group('3. PrintStudioLocalizationsDelegate & JunnyLocalizationBridge signature', () {
    testWidgets('mounts on MaterialApp and resolves locale & overrideResolver', (
      WidgetTester tester,
    ) async {
      late PrintStudioLocalizations capturedZh;
      late PrintStudioLocalizations capturedEn;

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          supportedLocales: const <Locale>[Locale('en')],
          localizationsDelegates: <LocalizationsDelegate<dynamic>>[
            PrintStudioLocalizationsDelegate(
              overrideResolver: (Locale locale, String key) {
                if (key == 'actionSave') {
                  return locale.languageCode == 'en' ? 'Persist Now' : '立即存模板';
                }
                return null;
              },
            ),
            DefaultMaterialLocalizations.delegate,
            DefaultWidgetsLocalizations.delegate,
          ],
          home: Builder(
            builder: (BuildContext context) {
              capturedEn = PrintStudioLocalizations.of(context);
              return Localizations.override(
                context: context,
                locale: const Locale('zh'),
                delegates: <LocalizationsDelegate<dynamic>>[
                  PrintStudioLocalizationsDelegate(
                    overrideResolver: (Locale locale, String key) {
                      if (key == 'actionSave') {
                        return locale.languageCode == 'en'
                            ? 'Persist Now'
                            : '立即存模板';
                      }
                      return null;
                    },
                  ),
                  DefaultWidgetsLocalizations.delegate,
                ],
                child: Builder(
                  builder: (BuildContext zhCtx) {
                    capturedZh = PrintStudioLocalizations.of(zhCtx);
                    return Column(
                      children: <Widget>[
                        Text(capturedEn.actionSave),
                        Text(capturedZh.actionSave),
                      ],
                    );
                  },
                ),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(capturedZh.actionSave, '立即存模板');
      expect(capturedZh.headerAndSignOffSection, '抬头与签字栏');
      expect(find.text('立即存模板'), findsOneWidget);
      expect(capturedEn.actionSave, 'Persist Now');
      expect(capturedEn.headerAndSignOffSection, 'Header & Sign-Off');
      expect(find.text('Persist Now'), findsOneWidget);
    });
  });

  group('4. PrintPreviewStudio & LayoutConfigPanel v1.3.0 interactive workflows', () {
    Widget stubPreview(
      BuildContext context,
      Future<Uint8List> Function() buildPdf,
      PrintDocument doc,
      PrintPageSetup setup,
    ) {
      final PrintHeaderBlock? h =
          doc.blocks.whereType<PrintHeaderBlock>().firstOrNull;
      final PrintFooterBlock? f =
          doc.blocks.whereType<PrintFooterBlock>().firstOrNull;
      final PrintGridBlock g0 = doc.blocks.whereType<PrintGridBlock>().first;
      final PrintTableBlock t = doc.blocks.whereType<PrintTableBlock>().first;
      return Center(
        child: Text(
          'DOC|title=${doc.title}|co=${h?.companyName ?? 'NONE'}'
          '|logo=${h?.logo != null}|footer=${f?.visible == true ? f!.items.map((e) => e.label).join(",") : "OFF"}'
          '|g0=${g0.items.where((e) => e.effectiveVisible).map((e) => "${e.key}:${e.span}").join(",")}'
          '|t=${t.columns.where((e) => e.effectiveVisible).map((e) => "${e.key}:${e.widthFlex}").join(",")}',
          key: const ValueKey<String>('v130_preview_probe'),
        ),
      );
    }

    testWidgets(
      'template switch, header edit, sign-off footer CRUD, field/col reorder & width/span, store persistence & reset',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final InMemoryPrintPresetStore store = InMemoryPrintPresetStore();
        PrintLayoutPreset? savedByCallback;
        final List<PrintLayoutPreset> templates = <PrintLayoutPreset>[
          const PrintLayoutPreset(
            id: 'tpl_compact_land',
            name: '财务横向模板',
            titleOverride: '财务专用采购单',
            pageSetup: PrintPageSetup.a4(
              orientation: PrintOrientation.landscape,
            ),
          ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            home: PrintPreviewStudio(
              document: buildMultiSectionDocument(),
              availablePresets: templates,
              onPresetSelected: (PrintLayoutPreset sel) async {
                return sel.copyWith(companyNameOverride: '异步拉取公司名');
              },
              onSavePreset: (PrintLayoutPreset preset) {
                savedByCallback = preset;
              },
              presetStore: store,
              persistenceKey: 'po_v130_pref',
              localizations: const PrintStudioLocalizations.zh(),
              previewBuilder: stubPreview,
              debounceDuration: Duration.zero,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. 切换后端模板（含异步 onPresetSelected）
        await tester.tap(find.text('财务横向模板'));
        await tester.pumpAndSettle();
        expect(find.textContaining('title=财务专用采购单'), findsOneWidget);
        expect(find.textContaining('co=异步拉取公司名'), findsOneWidget);
        expect(store.containsKey('po_v130_pref'), isTrue);

        // 2. 编辑单据标题
        final Finder titleInput = find.byKey(
          const ValueKey<String>('studio_title_input'),
        );
        await tester.ensureVisible(titleInput);
        await tester.enterText(titleInput, '自定义采购单V2');
        await tester.pumpAndSettle();
        expect(find.textContaining('title=自定义采购单V2'), findsOneWidget);

        // 3. 开启底部纸质签字栏 -> 切 4 栏 -> 新增「项目经理」-> 删除「审核」
        final Finder signOffSwitch = find.text('底部纸质签字栏');
        await tester.ensureVisible(signOffSwitch);
        await tester.tap(signOffSwitch);
        await tester.pumpAndSettle();
        expect(find.textContaining('footer=制单人,复核,审批'), findsOneWidget);

        final Finder preset4Btn = find.text('4 栏：制单/审核/财务/批准');
        await tester.ensureVisible(preset4Btn);
        await tester.tap(preset4Btn);
        await tester.pumpAndSettle();
        expect(find.textContaining('footer=制单人,审核,财务审核,批准'), findsOneWidget);

        final Finder addSignBtn = find.byKey(
          const ValueKey<String>('sign_off_add_btn'),
        );
        await tester.ensureVisible(addSignBtn);
        await tester.tap(addSignBtn);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey<String>('sign_off_add_input')),
          '项目经理',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('sign_off_confirm_btn')),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('项目经理'), findsWidgets);

        // 4. 切换至 Tab 1「区块与字段」，测试主表字段排序 & 跨度切换、子表列排序 & 宽度权重切换
        await tester.tap(find.text('区块与字段'));
        await tester.pumpAndSettle();

        // 展开第一个主表区块 grid_section_0
        final Finder expandMain = find.byKey(
          const ValueKey<String>('expand_block_grid_section_0'),
        );
        await tester.ensureVisible(expandMain);
        await tester.tap(expandMain);
        await tester.pumpAndSettle();

        // 下移 docNo 使 applicant 排到第一位
        final Finder docNoDown = find.byKey(
          const ValueKey<String>('field_down_grid_section_0_docNo'),
        );
        await tester.ensureVisible(docNoDown);
        await tester.tap(docNoDown);
        await tester.pumpAndSettle();
        expect(find.textContaining('g0=applicant:12,docNo:12'), findsOneWidget);

        // 点击 docNo 跨度 Pill：自动 -> 1/3 (span=8)
        final Finder spanPill = find.byKey(
          const ValueKey<String>('field_span_grid_section_0_docNo'),
        );
        await tester.ensureVisible(spanPill);
        await tester.tap(spanPill);
        await tester.pumpAndSettle();
        expect(find.textContaining('docNo:8'), findsOneWidget);

        // 展开子表 table_materialList
        final Finder expandTable = find.byKey(
          const ValueKey<String>('expand_block_table_materialList'),
        );
        await tester.ensureVisible(expandTable);
        await tester.tap(expandTable);
        await tester.pumpAndSettle();

        // 上移 qty 到第一位
        final Finder qtyUp = find.byKey(
          const ValueKey<String>('col_up_table_materialList_qty'),
        );
        await tester.ensureVisible(qtyUp);
        await tester.tap(qtyUp);
        await tester.pumpAndSettle();
        expect(
          find.textContaining('t=qty:1.0,materialName:1.0,subtotal:1.0'),
          findsOneWidget,
        );

        // 点击 qty 宽度 Pill：标准 1.0× -> 宽 1.4×
        final Finder widthPill = find.byKey(
          const ValueKey<String>('col_width_table_materialList_qty'),
        );
        await tester.ensureVisible(widthPill);
        await tester.tap(widthPill);
        await tester.pumpAndSettle();
        expect(find.textContaining('qty:1.4'), findsOneWidget);

        // 5. 点击底部「保存配置」并确认回调与提示
        await tester.tap(find.text('保存配置'));
        await tester.pumpAndSettle();
        expect(savedByCallback?.titleOverride, '自定义采购单V2');
        expect(find.text('配置已保存'), findsOneWidget);

        // 等待 SnackBar 自动关闭避免遮挡底部按钮
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();

        // 6. 重建 Studio 验证 presetStore 自动恢复上次偏好
        await tester.pumpWidget(
          MaterialApp(
            home: PrintPreviewStudio(
              document: buildMultiSectionDocument(),
              availablePresets: templates,
              presetStore: store,
              persistenceKey: 'po_v130_pref',
              localizations: const PrintStudioLocalizations.zh(),
              previewBuilder: stubPreview,
              debounceDuration: Duration.zero,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('title=自定义采购单V2'), findsOneWidget);
        expect(find.textContaining('qty:1.4'), findsOneWidget);

        // 7. 点击「恢复默认」自动清除 presetStore 对应 key
        await tester.tap(find.text('恢复默认'));
        await tester.pumpAndSettle();
        expect(store.containsKey('po_v130_pref'), isFalse);
        expect(find.textContaining('title=物资采购申请单'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    for (final Brightness brightness in <Brightness>[
      Brightness.light,
      Brightness.dark,
    ]) {
      testWidgets(
        '320x640 @ TextScaler.linear(2.0) (${brightness.name}) zero overflow on both tabs with all v1.3.0 controls expanded',
        (WidgetTester tester) async {
          tester.view.physicalSize = const Size(320, 640);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);

          final PrintDocument doc = buildMultiSectionDocument(
            includeLogo: true,
            includeFooter: true,
          );
          PrintLayoutPreset preset = PrintLayoutPreset.fromDocument(doc)
              .copyWith(
                showSignOffFooter: true,
                customFooterItems: PrintFooterPresets.standard3,
                watermark: const PrintWatermarkConfig(
                  enabled: true,
                  text: '机密单据',
                ),
              );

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
                    availablePresets: const <PrintLayoutPreset>[
                      PrintLayoutPreset(id: 'tpl_1', name: '财务标准模板'),
                      PrintLayoutPreset(id: 'tpl_2', name: '项目部横向汇总模板'),
                    ],
                    selectedPresetId: 'tpl_1',
                    onTemplateSelected: (_) {},
                    onSave: () {},
                    localizations: const PrintStudioLocalizations.zh(),
                    onPresetChanged: (PrintLayoutPreset next) {
                      setState(() => preset = next);
                    },
                    onReset: () {
                      setState(
                        () => preset = PrintLayoutPreset.fromDocument(doc),
                      );
                    },
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          // 滚遍 Tab 0
          await tester.drag(find.byType(ListView).first, const Offset(0, -500));
          await tester.pumpAndSettle();
          await tester.drag(find.byType(ListView).first, const Offset(0, -500));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          // 切至 Tab 1 并展开主表、子表、审批记录三个区块
          await tester.tap(find.text('区块与字段'));
          await tester.pumpAndSettle();
          for (final String blockId in <String>[
            'grid_section_0',
            'table_materialList',
            'approval',
          ]) {
            final Finder btn = find.byKey(
              ValueKey<String>('expand_block_$blockId'),
            );
            await tester.scrollUntilVisible(
              btn,
              200,
              scrollable: find.byType(Scrollable).first,
            );
            await tester.pumpAndSettle();
            await tester.tap(btn);
            await tester.pumpAndSettle();
          }
          await tester.drag(find.byType(ListView).first, const Offset(0, -400));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        },
      );
    }
  });

  group('5. Native background Isolate build protection for large tables', () {
    test('200-row table builds valid multi-page vector PDF via background Isolate', () async {
      final PrintDocument largeDoc = PrintDocument(
        id: 'isolate_200_rows',
        title: '200行物资清单隔离构建验证',
        theme: PrintThemeData.erpGrid(),
        blocks: <PrintBlock>[
          const PrintHeaderBlock(
            id: 'header',
            companyName: '联小君工程集团',
            title: '200行物资清单隔离构建验证',
          ),
          PrintTableBlock(
            id: 'items_200',
            title: '大宗物资明细',
            showSummaryRow: true,
            columns: const <PrintTableColumn>[
              PrintTableColumn(key: 'name', title: '名称', widthFlex: 2.0),
              PrintTableColumn(key: 'spec', title: '规格', widthFlex: 1.2),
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
            rows: List<PrintTableRow>.generate(
              200,
              (int i) => PrintTableRow(
                cells: <String, PrintCellValue>{
                  'name': PrintTextCell('钢筋建材批次 #${i + 1}'),
                  'spec': PrintTextCell('HRB400E Φ${12 + (i % 10)}'),
                  'qty': PrintNumberCell(i + 1),
                  'amount': PrintNumberCell((i + 1) * 125.5, decimals: 2),
                },
                rawValues: <String, Object?>{
                  'qty': i + 1,
                  'amount': (i + 1) * 125.5,
                },
              ),
            ),
          ),
        ],
      );

      // 200 >= 120 触发 Native 后台 Isolate 构建
      const PdfDocumentEngine engine = PdfDocumentEngine(
        isolateRowThreshold: 120,
      );
      final Uint8List pdfBytes = await engine.build(largeDoc);

      expect(pdfBytes.length, greaterThan(10000));
      expect(String.fromCharCodes(pdfBytes.take(5)), '%PDF-');
      final String ascii = latin1.decode(pdfBytes, allowInvalid: true);
      expect(
        RegExp(r'/Type\s*/Page\b').allMatches(ascii).length,
        greaterThanOrEqualTo(3),
      );
    });
  });
}
