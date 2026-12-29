import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_export_print/pdf_export_print.dart';

void main() {
  group('PrintFormatters', () {
    test('thousands formats integers, decimals, zero and negative numbers', () {
      expect(PrintFormatters.thousands(0), '0');
      expect(PrintFormatters.thousands(0, decimals: 2), '0.00');
      expect(PrintFormatters.thousands(1234567.89), '1,234,567.89');
      expect(PrintFormatters.thousands(1234567.8, decimals: 2), '1,234,567.80');
      expect(PrintFormatters.thousands(-9876543.21, decimals: 2), '-9,876,543.21');
      expect(PrintFormatters.thousands('10000.5'), '10,000.5');
      expect(PrintFormatters.thousands(null), '');
    });

    test('amountInWords accurately converts RMB with zero float drift', () {
      expect(PrintFormatters.amountInWords(0), '零元整');
      expect(PrintFormatters.amountInWords(0.00), '零元整');
      expect(PrintFormatters.amountInWords(100), '壹佰元整');
      expect(PrintFormatters.amountInWords(100.5), '壹佰元伍角整');
      expect(PrintFormatters.amountInWords(100.05), '壹佰元零伍分');
      expect(PrintFormatters.amountInWords(0.05), '伍分');
      expect(PrintFormatters.amountInWords(0.50), '伍角整');
      expect(PrintFormatters.amountInWords(10010.05), '壹万零壹拾元零伍分');
      expect(PrintFormatters.amountInWords(100000000), '壹亿元整');
      expect(PrintFormatters.amountInWords(-1234.56), '负壹仟贰佰叁拾肆元伍角陆分');
      expect(PrintFormatters.amountInWords('123456789.12'), '壹亿贰仟叁佰肆拾伍万陆仟柒佰捌拾玖元壹角贰分');
    });

    test('compactChineseAmount and percentage format accurately', () {
      expect(PrintFormatters.compactChineseAmount(125000), '12.50万');
      expect(PrintFormatters.compactChineseAmount(250000000), '2.50亿');
      expect(PrintFormatters.compactChineseAmount(880, decimals: 0), '880');
      expect(PrintFormatters.percentage(0.13), '13.00%');
      expect(PrintFormatters.percentage(13, alreadyPercent: true, decimals: 1), '13.0%');
    });

    test('formatDate supports DateTime, epoch ms/s and ISO strings', () {
      final DateTime dt = DateTime(2026, 12, 29, 9, 5, 3);
      expect(PrintFormatters.formatDate(dt), '2026-12-29 09:05:03');
      expect(PrintFormatters.formatDate(dt, pattern: 'YYYY/MM/DD'), '2026/12/29');
      expect(
        PrintFormatters.formatDate(dt.millisecondsSinceEpoch, pattern: 'yyyy-MM-dd HH:mm'),
        '2026-12-29 09:05',
      );
      expect(
        PrintFormatters.formatDate('2026-01-05 14:20:00', pattern: 'yyyy-MM-dd'),
        '2026-01-05',
      );
    });

    test('privacy masking masks phone, idCard and name', () {
      expect(PrintFormatters.maskPhone('13812345678'), '138****5678');
      expect(PrintFormatters.maskIdCard('310101199001011234'), '310101********1234');
      expect(PrintFormatters.maskName('张三'), '张*');
      expect(PrintFormatters.maskName('欧阳修'), '欧*修');
      expect(PrintFormatters.maskName('诸葛亮明'), '诸**明');
    });

    test('resolveDictionary matches both id and enCode, supports tree & multi-select', () {
      const List<PrintDictionaryEntry> entries = <PrintDictionaryEntry>[
        PrintDictionaryEntry(
          id: 'id-1',
          enCode: '01',
          fullName: '采购部',
          children: <PrintDictionaryEntry>[
            PrintDictionaryEntry(id: 'id-1-1', enCode: '0101', fullName: '华东采购组'),
          ],
        ),
        PrintDictionaryEntry(id: 'id-2', enCode: '02', fullName: '财务部'),
      ];

      expect(PrintFormatters.resolveDictionary('id-1', entries), '采购部');
      expect(PrintFormatters.resolveDictionary('02', entries), '财务部');
      expect(PrintFormatters.resolveDictionary('0101', entries), '华东采购组');
      expect(PrintFormatters.resolveDictionary('["id-1","02"]', entries), '采购部,财务部');
      expect(PrintFormatters.resolveDictionary('unknown', entries), 'unknown');
    });

    test('resolveStaticOptions preserves 0 and false and handles JSON arrays', () {
      expect(PrintFormatters.resolveStaticOptions(0, '1:是,0:否'), '否');
      expect(PrintFormatters.resolveStaticOptions('1', '1:是,0:否'), '是');
      expect(PrintFormatters.resolveStaticOptions(false, 'true:开启,false:关闭'), '关闭');
      expect(PrintFormatters.resolveStaticOptions('["1","0"]', '1:紧急,0:普通'), '紧急,普通');
    });

    test('approvalActionLabel maps all 0..13 WJC status codes', () {
      const Map<int, String> expected = <int, String>{
        0: '退回',
        1: '同意',
        2: '发起',
        3: '撤回',
        4: '终止',
        5: '指派',
        6: '后加签',
        7: '转办',
        8: '变更',
        9: '复活',
        10: '前加签',
        11: '挂起',
        12: '恢复',
        13: '转向',
      };
      for (final MapEntry<int, String> entry in expected.entries) {
        expect(PrintFormatters.approvalActionLabel(entry.key), entry.value);
        expect(PrintFormatters.approvalActionLabel('${entry.key}'), entry.value);
      }
    });
  });

  group('IR & Security Invariants (IO-02, IO-03, IO-04)', () {
    test('PrintPageSetup handles orientation without double inversion & JSON roundtrip', () {
      const PrintPageSetup landscape = PrintPageSetup.a4(
        orientation: PrintOrientation.landscape,
        margins: PrintPageMargins(topMm: 10, rightMm: 15, bottomMm: 10, leftMm: 15),
      );
      final PdfPageFormat fmt = landscape.toPdfPageFormat();
      expect(fmt.width, greaterThan(fmt.height));
      expect(fmt.width / PdfPageFormat.mm, closeTo(297, 0.1));
      expect(fmt.height / PdfPageFormat.mm, closeTo(210, 0.1));

      final PrintPageSetup roundtrip = PrintPageSetup.fromJson(landscape.toJson());
      expect(roundtrip, landscape);
    });

    test('IO-02: authorizedVisible=false cannot be bypassed by visible=true or preset', () {
      const PrintFormSnapshot snapshot = PrintFormSnapshot(
        id: 'doc-io02',
        title: '权限测试单',
        fields: <PrintFormField>[
          PrintFormField(
            key: 'publicField',
            label: '公开字段',
            value: '可见值',
            authorizedVisible: true,
            visible: true,
          ),
          PrintFormField(
            key: 'secretCost',
            label: '内部成本价',
            value: 9999,
            authorizedVisible: false,
            visible: true,
          ),
        ],
      );

      final PrintDocument doc = const DefaultLayoutBuilder().build(snapshot);
      final PrintGridBlock grid = doc.blocks.whereType<PrintGridBlock>().first;
      final PrintGridItem secretItem =
          grid.items.firstWhere((PrintGridItem i) => i.key == 'secretCost');
      expect(secretItem.effectiveVisible, isFalse);

      // 即便外部 preset 试图显式保留（不在 hiddenFields 中），仍不能突破 authorizedVisible=false
      const PrintLayoutPreset maliciousPreset = PrintLayoutPreset(
        id: 'p1',
        blocks: <PrintBlockPreset>[
          PrintBlockPreset(
            id: 'main_grid',
            visible: true,
            hiddenFields: <String>{},
          ),
        ],
      );
      final PrintDocument afterPreset = maliciousPreset.applyTo(doc);
      final PrintGridBlock gridAfter =
          afterPreset.blocks.whereType<PrintGridBlock>().first;
      expect(
        gridAfter.items
            .firstWhere((PrintGridItem i) => i.key == 'secretCost')
            .effectiveVisible,
        isFalse,
      );
    });

    test('IO-03: 0 and false are never swallowed as blank strings', () {
      expect(PrintTextCell.fromDynamic(0).text, '0');
      expect(PrintTextCell.fromDynamic(0.0).text, '0');
      expect(PrintTextCell.fromDynamic(false).text, '否');
      expect(PrintTextCell.fromDynamic(false, preserveBoolLiteral: true).text, 'false');
      expect(const PrintNumberCell(0).resolveDisplayText(), '0');
      expect(const PrintNumberCell(0, decimals: 2).resolveDisplayText(), '0.00');
    });

    test('IO-04: plain text fields keep raw HTML markup verbatim', () {
      const String payload = '<script>alert(1)</script><b>非富文本</b>';
      const PrintFormSnapshot snapshot = PrintFormSnapshot(
        id: 'doc-io04',
        title: '防注入单据',
        fields: <PrintFormField>[
          PrintFormField(key: 'note', label: '备注', value: payload),
        ],
      );
      final PrintDocument doc = const DefaultLayoutBuilder().build(snapshot);
      final PrintGridBlock grid = doc.blocks.whereType<PrintGridBlock>().first;
      expect(grid.items.first.value, isA<PrintTextCell>());
      expect(grid.items.first.value.plainText, payload);
    });

    test('PrintFormSnapshot JSON roundtrip preserves sections, fields, subtables, approvals', () {
      const PrintFormSnapshot original = PrintFormSnapshot(
        id: 'snap-1',
        title: '报销单',
        sections: <PrintFormSection>[
          PrintFormSection(id: 's1', title: '基础', order: 1),
        ],
        fields: <PrintFormField>[
          PrintFormField(
            key: 'count',
            label: '数量',
            value: 0,
            sectionId: 's1',
            authorizedVisible: true,
            visible: true,
          ),
        ],
        subtables: <PrintFormSubtable>[
          PrintFormSubtable(
            id: 'sub1',
            title: '费用明细',
            columns: <PrintFormSubtableColumn>[
              PrintFormSubtableColumn(key: 'amt', title: '金额', enableSummary: true),
            ],
            rows: <Map<String, Object?>>[
              <String, Object?>{'amt': 12.5},
            ],
          ),
        ],
        approvals: <PrintApprovalRecord>[
          PrintApprovalRecord(nodeName: '审核', approver: '王五', actionCode: 1),
        ],
      );

      final PrintFormSnapshot decoded = PrintFormSnapshot.fromJson(original.toJson());
      expect(decoded.id, original.id);
      expect(decoded.title, original.title);
      expect(decoded.sections.length, 1);
      expect(decoded.fields.first.value, 0);
      expect(decoded.subtables.first.rows.first['amt'], 12.5);
      expect(decoded.approvals.first.actionCode, 1);
    });
  });
}
