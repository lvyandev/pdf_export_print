import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:junny_form/junny_form.dart';
import 'package:pdf_export_print/pdf_export_print.dart';
import 'package:pdf_export_print/pdf_widgets.dart' as pw;
import 'package:pdf_export_print_form/pdf_export_print_form.dart';

class _OpaquePayload {
  const _OpaquePayload(this.code);
  final int code;
}

void main() {
  PrintThemeData offlineTestTheme() {
    return PrintThemeData.erpGrid(
      regularFont: pw.Font.helvetica(),
      boldFont: pw.Font.helveticaBold(),
    );
  }

  final String validSvgDataUri =
      'data:image/svg+xml;base64,${base64Encode(utf8.encode('<svg xmlns="http://www.w3.org/2000/svg" width="20" height="10"><rect width="20" height="10" fill="black"/></svg>'))}';

  group('P1-4 Task 1: Subtable image & attachment columns + attachmentUrlResolver passthrough', () {
    test('resolves subtable image cells from rawValue via attachmentUrlResolver instead of displayText filenames', () async {
      final List<JunnyFormAttachmentItemSnapshot> resolvedInputs =
          <JunnyFormAttachmentItemSnapshot>[];

      final JunnyFormSchema schema = JunnyFormSchema(
        title: 'Inspection Report',
        sections: const <JunnyFormSectionSchema>[
          JunnyFormSectionSchema(id: 'detail', title: 'Items', order: 1),
        ],
        fields: <JunnyFormFieldSchema>[
          JunnyFormFieldSchema(
            name: 'items',
            title: 'Check Items',
            kind: JunnyFormFieldKind.subtable,
            sectionId: 'detail',
            order: 1,
            subtableCode: 'check_items',
            subtableColumns: <JunnySubtableColumnSchema>[
              const JunnySubtableColumnSchema(key: 'title', title: 'Item'),
              JunnySubtableColumnSchema(
                key: 'photos',
                title: 'Photos',
                valueType: JunnySubtableColumnValueType.image,
                // Simulate UI formatter displaying comma-separated filenames
                formatter: (dynamic value, Map<String, dynamic> row) =>
                    'a.jpg, b.jpg',
              ),
            ],
          ),
        ],
      );

      final Map<String, dynamic> data = <String, dynamic>{
        'id': 'INSP-001',
        'items': <Map<String, dynamic>>[
          <String, dynamic>{
            'title': 'v3 map list with fileId',
            'photos': <Map<String, dynamic>>[
              <String, dynamic>{'id': 'img-1', 'originalName': 'a.jpg'},
              <String, dynamic>{'sysFileMetadataId': 'img-2', 'fileName': 'b.jpg'},
            ],
          },
          <String, dynamic>{
            'title': 'relative path & comma fileIds',
            'photos': <dynamic>['/uploads/c.png', 'f-10, f-11'],
          },
          <String, dynamic>{
            'title': 'data URI must stay intact without comma splitting',
            'photos': validSvgDataUri,
          },
        ],
      };

      final PrintDocument doc = schema.toPrintDocument(
        data,
        theme: offlineTestTheme(),
        attachmentUrlResolver: (JunnyFormAttachmentItemSnapshot item) {
          resolvedInputs.add(item);
          if (item.url != null && item.url!.startsWith('data:')) {
            return item.url;
          }
          if (item.id != null && item.id!.isNotEmpty) {
            return 'https://cdn.example.com/files/${item.id}';
          }
          if (item.path != null && item.path!.isNotEmpty) {
            return 'https://cdn.example.com${item.path}';
          }
          return null;
        },
      );

      final PrintTableBlock table =
          doc.blocks.whereType<PrintTableBlock>().single;
      expect(table.rows.length, 3);
      expect(resolvedInputs.length, 6);

      // Row 0: resolved structured PrintImageSource list, never "a.jpg, b.jpg"
      final PrintCellValue cell0 = table.rows[0].cells['photos']!;
      expect(cell0, isA<PrintImageCell>());
      final PrintImageCell imgCell0 = cell0 as PrintImageCell;
      expect(
        imgCell0.images.map((PrintImageSource s) => s.url).toList(),
        <String>[
          'https://cdn.example.com/files/img-1',
          'https://cdn.example.com/files/img-2',
        ],
      );
      expect(
        imgCell0.images.map((PrintImageSource s) => s.name).toList(),
        <String>['a.jpg', 'b.jpg'],
      );

      // Row 1: relative path + comma fileIds resolved
      final PrintImageCell imgCell1 =
          table.rows[1].cells['photos']! as PrintImageCell;
      expect(
        imgCell1.images.map((PrintImageSource s) => s.url).toList(),
        <String>[
          'https://cdn.example.com/uploads/c.png',
          'https://cdn.example.com/files/f-10',
          'https://cdn.example.com/files/f-11',
        ],
      );

      // Row 2: data URI preserved verbatim
      final PrintImageCell imgCell2 =
          table.rows[2].cells['photos']! as PrintImageCell;
      expect(imgCell2.images.length, 1);
      expect(imgCell2.images.first.url, validSvgDataUri);

      // Failure / offline boundary: without attachmentUrlResolver, bare fileId/filenames
      // must NOT become invalid relative URLs like "a.jpg, b.jpg"
      final PrintDocument noResolverDoc = schema.toPrintDocument(
        <String, dynamic>{
          'items': <Map<String, dynamic>>[
            <String, dynamic>{
              'title': 'unresolved ids only',
              'photos': <Map<String, dynamic>>[
                <String, dynamic>{'id': 'img-1', 'originalName': 'a.jpg'},
              ],
            },
            <String, dynamic>{
              'title': 'bare filename string',
              'photos': 'a.jpg, b.jpg',
            },
          ],
        },
        theme: offlineTestTheme(),
      );
      final PrintTableBlock noResolverTable =
          noResolverDoc.blocks.whereType<PrintTableBlock>().single;
      expect(noResolverTable.rows[0].cells['photos'], isA<PrintTextCell>());
      expect(noResolverTable.rows[0].cells['photos']!.plainText, isEmpty);
      expect(noResolverTable.rows[1].cells['photos'], isA<PrintTextCell>());
      expect(noResolverTable.rows[1].cells['photos']!.plainText, isEmpty);
    });

    test('maps subtable attachment column into PrintAttachmentListCell without raw List/Map dump', () async {
      final JunnyFormSchema schema = JunnyFormSchema(
        title: 'Contract Subtable Attachments',
        sections: const <JunnyFormSectionSchema>[
          JunnyFormSectionSchema(id: 'detail', title: 'Items', order: 1),
        ],
        fields: <JunnyFormFieldSchema>[
          JunnyFormFieldSchema(
            name: 'items',
            title: 'Deliverables',
            kind: JunnyFormFieldKind.subtable,
            sectionId: 'detail',
            order: 1,
            subtableCode: 'deliverables',
            subtableColumns: const <JunnySubtableColumnSchema>[
              JunnySubtableColumnSchema(key: 'name', title: 'Deliverable'),
              JunnySubtableColumnSchema(
                key: 'docs',
                title: 'Attachments',
                valueType: JunnySubtableColumnValueType.attachment,
              ),
            ],
          ),
        ],
      );

      final PrintDocument doc = schema.toPrintDocument(
        <String, dynamic>{
          'items': <Map<String, dynamic>>[
            <String, dynamic>{
              'name': 'Phase 1',
              'docs': <Map<String, dynamic>>[
                <String, dynamic>{
                  'id': 'att-1',
                  'originalName': 'report.pdf',
                  'fileSize': 20480,
                },
                <String, dynamic>{
                  'id': 'att-2',
                  'fileName': 'sheet.xlsx',
                },
              ],
            },
            <String, dynamic>{
              'name': 'Phase 2',
              'docs': <String, dynamic>{
                'id': 'att-3',
                'originalName': 'amendment.docx',
              },
            },
            <String, dynamic>{
              'name': 'Phase 3',
              'docs': <Map<String, dynamic>>[],
            },
          ],
        },
        theme: offlineTestTheme(),
        attachmentUrlResolver: (JunnyFormAttachmentItemSnapshot item) =>
            item.id != null ? 'https://cdn.example.com/dl/${item.id}' : null,
      );

      final PrintTableBlock table =
          doc.blocks.whereType<PrintTableBlock>().single;
      final PrintCellValue row0Docs = table.rows[0].cells['docs']!;
      expect(row0Docs, isA<PrintAttachmentListCell>());
      final PrintAttachmentListCell list0 = row0Docs as PrintAttachmentListCell;
      expect(list0.items.length, 2);
      expect(list0.items[0].name, 'report.pdf');
      expect(list0.items[0].url, 'https://cdn.example.com/dl/att-1');
      expect(list0.items[1].name, 'sheet.xlsx');
      expect(list0.items[1].url, 'https://cdn.example.com/dl/att-2');
      expect(row0Docs.plainText, contains('report.pdf (20.0 KB)'));
      expect(row0Docs.plainText, contains('sheet.xlsx'));
      expect(row0Docs.plainText, isNot(contains('{')));

      final PrintCellValue row1Docs = table.rows[1].cells['docs']!;
      expect(row1Docs, isA<PrintAttachmentListCell>());
      expect(row1Docs.plainText, 'amendment.docx');

      final PrintCellValue row2Docs = table.rows[2].cells['docs']!;
      expect(row2Docs, isA<PrintTextCell>());
      expect(row2Docs.plainText, isEmpty);

      final Uint8List pdfBytes = await const PdfDocumentEngine().build(doc);
      expect(String.fromCharCodes(pdfBytes.take(5)), '%PDF-');
    });
  });

  group('P1-4 Task 2: Signature fields (attachment/custom) + unified attachmentUrlResolver', () {
    test('keeps attachment/custom signature fields in main grid, resolves fileId/relative path & avoids gallery duplication', () async {
      final JunnyFormSchema schema = JunnyFormSchema(
        title: 'Signature Approval Form',
        sections: const <JunnyFormSectionSchema>[
          JunnyFormSectionSchema(id: 'sign', title: 'Signatures', order: 1),
        ],
        fields: const <JunnyFormFieldSchema>[
          JunnyFormFieldSchema(
            name: 'approverSign',
            title: 'Approver Signature',
            kind: JunnyFormFieldKind.attachment,
            sectionId: 'sign',
            order: 1,
            printMeta: JunnyFieldPrintMeta(formatHint: 'signature'),
          ),
          JunnyFormFieldSchema(
            name: 'customIdSign',
            title: 'Custom FileId Signature',
            kind: JunnyFormFieldKind.custom,
            sectionId: 'sign',
            order: 2,
            printMeta: JunnyFieldPrintMeta(formatHint: 'signature'),
          ),
          JunnyFormFieldSchema(
            name: 'customRelSign',
            title: 'Custom Relative Path Signature',
            kind: JunnyFormFieldKind.custom,
            sectionId: 'sign',
            order: 3,
            printMeta: JunnyFieldPrintMeta(formatHint: 'signature'),
          ),
          JunnyFormFieldSchema(
            name: 'customMapSign',
            title: 'Custom Map Signature',
            kind: JunnyFormFieldKind.custom,
            sectionId: 'sign',
            order: 4,
            printMeta: JunnyFieldPrintMeta(formatHint: 'signature'),
          ),
          JunnyFormFieldSchema(
            name: 'normalDocs',
            title: 'General Attachments',
            kind: JunnyFormFieldKind.attachment,
            sectionId: 'sign',
            order: 5,
          ),
        ],
      );

      final Map<String, dynamic> data = <String, dynamic>{
        'approverSign': <Map<String, dynamic>>[
          <String, dynamic>{'id': 'sig-att-1', 'originalName': 'ceo_sign.png'},
        ],
        'customIdSign': 'sig-custom-2',
        'customRelSign': '/signs/2026/cfo.png',
        'customMapSign': <String, dynamic>{
          'fileId': 'sig-map-3',
          'originalName': 'gm_sign.png',
        },
        'normalDocs': <Map<String, dynamic>>[
          <String, dynamic>{'id': 'doc-9', 'originalName': 'spec.pdf'},
        ],
      };

      String? resolver(JunnyFormAttachmentItemSnapshot item) {
        if (item.id != null && item.id!.isNotEmpty) {
          return 'https://cdn.example.com/files/${item.id}';
        }
        if (item.path != null && item.path!.isNotEmpty) {
          return 'https://cdn.example.com${item.path}';
        }
        return null;
      }

      final PrintFormSnapshot printSnap = schema.toPrintSnapshot(
        data,
        attachmentUrlResolver: resolver,
      );

      // All 4 signature fields present in fields; normalDocs skipped from fields
      expect(
        printSnap.fields.map((PrintFormField f) => f.key).toList(),
        <String>[
          'approverSign',
          'customIdSign',
          'customRelSign',
          'customMapSign',
        ],
      );
      expect(
        printSnap.fields.every((PrintFormField f) => f.fieldType == PrintFieldType.signature),
        isTrue,
      );

      // Bottom gallery contains ONLY normalDocs (signature attachment not duplicated)
      expect(printSnap.attachments.length, 1);
      expect(printSnap.attachments.single.name, 'spec.pdf');
      expect(
        printSnap.attachments.single.url,
        'https://cdn.example.com/files/doc-9',
      );

      final PrintDocument doc = schema.toPrintDocument(
        data,
        theme: offlineTestTheme(),
        attachmentUrlResolver: resolver,
      );
      final PrintGridBlock grid = doc.blocks.whereType<PrintGridBlock>().single;
      final Map<String, PrintGridItem> byKey = <String, PrintGridItem>{
        for (final PrintGridItem item in grid.items) item.key: item,
      };

      final PrintSignatureCell sigAtt =
          byKey['approverSign']!.value as PrintSignatureCell;
      expect(sigAtt.image?.url, 'https://cdn.example.com/files/sig-att-1');
      expect(sigAtt.signerName, 'ceo_sign.png');

      final PrintSignatureCell sigCustomId =
          byKey['customIdSign']!.value as PrintSignatureCell;
      expect(sigCustomId.image?.url, 'https://cdn.example.com/files/sig-custom-2');

      final PrintSignatureCell sigCustomRel =
          byKey['customRelSign']!.value as PrintSignatureCell;
      expect(sigCustomRel.image?.url, 'https://cdn.example.com/signs/2026/cfo.png');

      final PrintSignatureCell sigCustomMap =
          byKey['customMapSign']!.value as PrintSignatureCell;
      expect(sigCustomMap.image?.url, 'https://cdn.example.com/files/sig-map-3');
      expect(sigCustomMap.signerName, 'gm_sign.png');
      expect(sigCustomMap.signerName, isNot(contains('{')));

      // Render real PDF bytes with offline data-URI signature image (zero network latency)
      final PrintDocument offlinePdfDoc = schema.toPrintDocument(
        data,
        theme: offlineTestTheme(),
        attachmentUrlResolver: (JunnyFormAttachmentItemSnapshot _) =>
            validSvgDataUri,
      );
      final Uint8List pdfBytes =
          await const PdfDocumentEngine().build(offlinePdfDoc);
      expect(String.fromCharCodes(pdfBytes.take(5)), '%PDF-');
    });
  });

  group('P1-4 Task 3: richText mapping, customFieldValueMapper / safe degradation & precomputed summaries', () {
    test('maps richText formatHints to PrintFieldType.richText with full-width 24-grid span', () {
      final JunnyFormSchema schema = JunnyFormSchema(
        title: 'RichText Schema',
        sections: const <JunnyFormSectionSchema>[
          JunnyFormSectionSchema(id: 'base', title: 'Base', order: 1),
        ],
        fields: const <JunnyFormFieldSchema>[
          JunnyFormFieldSchema(
            name: 'rt1',
            title: 'Terms 1',
            sectionId: 'base',
            order: 1,
            printMeta: JunnyFieldPrintMeta(formatHint: 'richText'),
          ),
          JunnyFormFieldSchema(
            name: 'rt2',
            title: 'Terms 2',
            sectionId: 'base',
            order: 2,
            printMeta: JunnyFieldPrintMeta(formatHint: 'rich_text'),
          ),
          JunnyFormFieldSchema(
            name: 'rt3',
            title: 'Terms 3',
            sectionId: 'base',
            order: 3,
            printMeta: JunnyFieldPrintMeta(formatHint: 'html'),
          ),
        ],
      );

      final Map<String, dynamic> data = <String, dynamic>{
        'rt1': '<p>Clause A</p>',
        'rt2': '<b>Clause B</b>',
        'rt3': '<i>Clause C</i>',
      };

      final PrintFormSnapshot printSnap = schema.toPrintSnapshot(data);
      for (final PrintFormField f in printSnap.fields) {
        expect(f.fieldType, PrintFieldType.richText);
      }

      final PrintDocument doc = schema.toPrintDocument(
        data,
        theme: offlineTestTheme(),
      );
      final PrintGridBlock grid = doc.blocks.whereType<PrintGridBlock>().single;
      for (final PrintGridItem item in grid.items) {
        expect(item.span, 24);
        expect(item.value, isA<PrintTextCell>());
      }
      expect(grid.items[0].value.plainText, '<p>Clause A</p>');
    });

    test('supports customFieldValueMapper and safely extracts or degrades Map/List custom fields', () {
      final JunnyFormSchema schema = JunnyFormSchema(
        title: 'Custom Fields Form',
        sections: const <JunnyFormSectionSchema>[
          JunnyFormSectionSchema(id: 'base', title: 'Base', order: 1),
        ],
        fields: const <JunnyFormFieldSchema>[
          JunnyFormFieldSchema(
            name: 'mappedCustom',
            title: 'Mapped Custom',
            kind: JunnyFormFieldKind.custom,
            sectionId: 'base',
            order: 1,
          ),
          JunnyFormFieldSchema(
            name: 'readableMap',
            title: 'Readable Map',
            kind: JunnyFormFieldKind.custom,
            sectionId: 'base',
            order: 2,
          ),
          JunnyFormFieldSchema(
            name: 'readableList',
            title: 'Readable List',
            kind: JunnyFormFieldKind.custom,
            sectionId: 'base',
            order: 3,
          ),
          JunnyFormFieldSchema(
            name: 'opaqueMap',
            title: 'Opaque Map',
            kind: JunnyFormFieldKind.custom,
            sectionId: 'base',
            order: 4,
          ),
          JunnyFormFieldSchema(
            name: 'opaqueObj',
            title: 'Opaque Object',
            kind: JunnyFormFieldKind.custom,
            sectionId: 'base',
            order: 5,
          ),
          JunnyFormFieldSchema(
            name: 'zeroCustom',
            title: 'Zero Custom',
            kind: JunnyFormFieldKind.custom,
            sectionId: 'base',
            order: 6,
          ),
        ],
      );

      final Map<String, dynamic> data = <String, dynamic>{
        'mappedCustom': <String, dynamic>{'dept': 'R&D', 'level': 3},
        'readableMap': <String, dynamic>{'id': 10, 'name': 'East China Region'},
        'readableList': <Map<String, dynamic>>[
          <String, dynamic>{'label': 'Urgent'},
          <String, dynamic>{'label': 'VIP'},
        ],
        'opaqueMap': <String, dynamic>{
          'internalFlag': 1,
          'nested': <String, dynamic>{'x': 2},
        },
        'opaqueObj': const _OpaquePayload(7),
        'zeroCustom': 0,
      };

      String? customMapper(JunnyFormFieldSnapshot field) {
        if (field.name == 'mappedCustom' && field.rawValue is Map) {
          final Map<dynamic, dynamic> m = field.rawValue as Map<dynamic, dynamic>;
          return '${m['dept']}-L${m['level']}';
        }
        return null;
      }

      // Test both schema extension & controller extension
      final PrintDocument schemaDoc = schema.toPrintDocument(
        data,
        theme: offlineTestTheme(),
        customFieldValueMapper: customMapper,
      );
      final JunnyFormController controller = JunnyFormController(
        initialValue: data,
        schema: schema,
      );
      addTearDown(controller.dispose);
      final PrintDocument ctrlDoc = controller.toPrintDocument(
        theme: offlineTestTheme(),
        customFieldValueMapper: customMapper,
      );

      for (final PrintDocument doc in <PrintDocument>[schemaDoc, ctrlDoc]) {
        final PrintGridBlock grid =
            doc.blocks.whereType<PrintGridBlock>().single;
        final Map<String, PrintGridItem> byKey = <String, PrintGridItem>{
          for (final PrintGridItem item in grid.items) item.key: item,
        };

        expect(byKey['mappedCustom']!.value.plainText, 'R&D-L3');
        expect(byKey['readableMap']!.value.plainText, 'East China Region');
        expect(byKey['readableList']!.value.plainText, 'Urgent, VIP');
        // Opaque Map and Opaque Dart Object MUST degrade to empty string, never Map.toString() / Instance of
        expect(byKey['opaqueMap']!.value.plainText, isEmpty);
        expect(byKey['opaqueObj']!.value.plainText, isEmpty);
        // IO-03: numeric 0 preserved
        expect(byKey['zeroCustom']!.value.plainText, '0');
      }

      // Also verify manual snapshot with empty displayText and raw Map/List
      final JunnyFormSnapshot manualSnap = JunnyFormSnapshot(
        title: 'Manual Custom',
        fields: <JunnyFormFieldSnapshot>[
          JunnyFormFieldSnapshot(
            name: 'manualOpaque',
            label: 'Manual Opaque',
            kind: JunnyFormFieldKind.custom,
            rawValue: const <String, dynamic>{'secret': 1, 'k': 2},
            displayText: '',
          ),
          JunnyFormFieldSnapshot(
            name: 'manualReadable',
            label: 'Manual Readable',
            kind: JunnyFormFieldKind.custom,
            rawValue: const <String, dynamic>{'title': 'Readable Title'},
            displayText: '',
          ),
        ],
      );
      final PrintDocument manualDoc = JunnyFormPrintMapper.toPrintDocument(
        manualSnap,
        theme: offlineTestTheme(),
      );
      final PrintGridBlock manualGrid =
          manualDoc.blocks.whereType<PrintGridBlock>().single;
      expect(manualGrid.items[0].value.plainText, isEmpty);
      expect(manualGrid.items[1].value.plainText, 'Readable Title');
    });

    test('preserves authoritative JunnyFormSubtableSnapshot summaries & summaryTexts into PrintFormSubtable & PDF summary row', () async {
      final JunnyFormSnapshot snapshot = JunnyFormSnapshot(
        title: 'Authoritative Summary Form',
        subtables: <JunnyFormSubtableSnapshot>[
          JunnyFormSubtableSnapshot(
            fieldName: 'items',
            tableCode: 'order_items',
            label: 'Order Details',
            columns: const <JunnyFormSubtableColumnSnapshot>[
              JunnyFormSubtableColumnSnapshot(key: 'name', title: 'Item'),
              JunnyFormSubtableColumnSnapshot(
                key: 'qty',
                title: 'Qty',
                valueType: JunnySubtableColumnValueType.number,
                enableSummary: true,
                summaryValue: 5,
                summaryText: '5 pcs',
              ),
              JunnyFormSubtableColumnSnapshot(
                key: 'amount',
                title: 'Amount',
                valueType: JunnySubtableColumnValueType.currency,
                enableSummary: true,
              ),
            ],
            rows: <JunnyFormSubtableRowSnapshot>[
              JunnyFormSubtableRowSnapshot(
                index: 0,
                rawRow: const <String, dynamic>{'name': 'Steel', 'qty': 2, 'amount': 100},
                cells: const <String, JunnyFormSubtableCellSnapshot>{
                  'name': JunnyFormSubtableCellSnapshot(
                    columnKey: 'name',
                    rawValue: 'Steel',
                    displayText: 'Steel',
                  ),
                  'qty': JunnyFormSubtableCellSnapshot(
                    columnKey: 'qty',
                    rawValue: 2,
                    displayText: '2',
                  ),
                  'amount': JunnyFormSubtableCellSnapshot(
                    columnKey: 'amount',
                    rawValue: 100,
                    displayText: '100.00',
                  ),
                },
              ),
              JunnyFormSubtableRowSnapshot(
                index: 1,
                rawRow: const <String, dynamic>{'name': 'Cement', 'qty': 3, 'amount': 200},
                cells: const <String, JunnyFormSubtableCellSnapshot>{
                  'name': JunnyFormSubtableCellSnapshot(
                    columnKey: 'name',
                    rawValue: 'Cement',
                    displayText: 'Cement',
                  ),
                  'qty': JunnyFormSubtableCellSnapshot(
                    columnKey: 'qty',
                    rawValue: 3,
                    displayText: '3',
                  ),
                  'amount': JunnyFormSubtableCellSnapshot(
                    columnKey: 'amount',
                    rawValue: 200,
                    displayText: '200.00',
                  ),
                },
              ),
            ],
            // Server authoritative summary overrides local sum (300 -> 318.88)
            summaries: const <String, num>{'amount': 318.88},
            summaryTexts: const <String, String>{
              'amount': 'CNY 318.88 (Server)',
            },
          ),
        ],
      );

      final PrintFormSnapshot printSnap =
          JunnyFormPrintMapper.toPrintSnapshot(snapshot);
      final PrintFormSubtable mappedSub = printSnap.subtables.single;
      expect(mappedSub.summaries, <String, num>{'qty': 5, 'amount': 318.88});
      expect(mappedSub.summaryTexts, <String, String>{
        'qty': '5 pcs',
        'amount': 'CNY 318.88 (Server)',
      });

      final PrintDocument doc = JunnyFormPrintMapper.toPrintDocument(
        snapshot,
        theme: offlineTestTheme(),
      );
      final PrintTableBlock table =
          doc.blocks.whereType<PrintTableBlock>().single;
      final Map<String, PrintTableColumn> colByKey = <String, PrintTableColumn>{
        for (final PrintTableColumn c in table.columns) c.key: c,
      };
      expect(
        PrintBlockRenderers.computeFixedPointSummary(colByKey['qty']!, table.rows),
        '5 pcs',
      );
      expect(
        PrintBlockRenderers.computeFixedPointSummary(
          colByKey['amount']!,
          table.rows,
        ),
        'CNY 318.88 (Server)',
      );

      final Uint8List pdfBytes = await const PdfDocumentEngine().build(doc);
      expect(String.fromCharCodes(pdfBytes.take(5)), '%PDF-');
    });
  });

  group('P1-4 Task 4: IO-02 metadata permission isolation', () {
    test('strips authorizedVisible==false main, subtable & attachment keys from metadata in all entry points', () {
      final JunnyFormSchema schema = JunnyFormSchema(
        title: 'Permission Isolation Form',
        sections: const <JunnyFormSectionSchema>[
          JunnyFormSectionSchema(id: 'base', title: 'Base', order: 1),
        ],
        fields: <JunnyFormFieldSchema>[
          const JunnyFormFieldSchema(
            name: 'docNo',
            title: 'Doc No',
            sectionId: 'base',
            order: 1,
          ),
          const JunnyFormFieldSchema(
            name: 'businessHiddenOnly',
            title: 'Biz Hidden',
            sectionId: 'base',
            order: 2,
            visible: false,
            authorizedVisible: true,
          ),
          const JunnyFormFieldSchema(
            name: 'secretMargin',
            title: 'Secret Margin',
            sectionId: 'base',
            order: 3,
            authorizedVisible: false,
          ),
          JunnyFormFieldSchema(
            name: 'dynamicSecret',
            title: 'Dynamic Secret',
            sectionId: 'base',
            order: 4,
            authorizedVisibleWhen: (Map<String, dynamic> d) => false,
          ),
          const JunnyFormFieldSchema(
            name: 'discount',
            title: 'Discount',
            sectionId: 'base',
            order: 5,
          ),
          JunnyFormFieldSchema(
            name: 'secretSub',
            title: 'Secret Cost Subtable',
            kind: JunnyFormFieldKind.subtable,
            sectionId: 'base',
            order: 6,
            subtableCode: 'secret_cost_list',
            authorizedVisible: false,
            subtableColumns: const <JunnySubtableColumnSchema>[
              JunnySubtableColumnSchema(key: 'cost', title: 'Cost'),
            ],
          ),
          const JunnyFormFieldSchema(
            name: 'secretContract',
            title: 'Secret Contract',
            kind: JunnyFormFieldKind.attachment,
            sectionId: 'base',
            order: 7,
            authorizedVisible: false,
          ),
          const JunnyFormFieldSchema(
            name: 'publicContract',
            title: 'Public Contract',
            kind: JunnyFormFieldKind.attachment,
            sectionId: 'base',
            order: 8,
            authorizedVisible: true,
          ),
        ],
      );

      final Map<String, dynamic> data = <String, dynamic>{
        'id': 'IO02-001',
        'docNo': 'DOC-IO02',
        'businessHiddenOnly': 'routing-token',
        'secretMargin': '42%',
        'dynamicSecret': 'TOP_SECRET',
        'discount': 15,
        'secretSub': <Map<String, dynamic>>[
          <String, dynamic>{'cost': 99999},
        ],
        'secret_cost_list': <Map<String, dynamic>>[
          <String, dynamic>{'cost': 99999},
        ],
        'attachments': <String, dynamic>{
          'secretContract': <Map<String, dynamic>>[
            <String, dynamic>{'id': 'sec-1', 'originalName': 'secret.pdf'},
          ],
          'publicContract': <Map<String, dynamic>>[
            <String, dynamic>{'id': 'pub-1', 'originalName': 'public.pdf'},
          ],
        },
      };

      void assertMetadataClean(Map<String, Object?> meta) {
        expect(meta.containsKey('secretMargin'), isFalse);
        expect(meta.containsKey('dynamicSecret'), isFalse);
        expect(meta.containsKey('discount'), isFalse);
        expect(meta.containsKey('secretSub'), isFalse);
        expect(meta.containsKey('secret_cost_list'), isFalse);
        expect(meta.containsKey('secretContract'), isFalse);

        // Nested v3 attachment container must also strip unauthorized attachment key
        final Object? attContainer = meta['attachments'];
        expect(attContainer, isA<Map<Object?, Object?>>());
        final Map<Object?, Object?> attMap =
            attContainer! as Map<Object?, Object?>;
        expect(attMap.containsKey('secretContract'), isFalse);
        expect(attMap.containsKey('publicContract'), isTrue);

        // Authorized fields (including business-hidden authorized field) preserved
        expect(meta['id'], 'IO02-001');
        expect(meta['docNo'], 'DOC-IO02');
        expect(meta['businessHiddenOnly'], 'routing-token');
      }

      // 1. Schema extension with default includeHidden=false
      final PrintFormSnapshot snapDefault = schema.toPrintSnapshot(
        data,
        authorizedVisibilityOverrides: const <String, bool>{'discount': false},
      );
      assertMetadataClean(snapDefault.metadata);

      // 2. Schema extension with includeHidden=true
      final PrintFormSnapshot snapIncludeHidden = schema.toPrintSnapshot(
        data,
        includeHidden: true,
        authorizedVisibilityOverrides: const <String, bool>{'discount': false},
      );
      assertMetadataClean(snapIncludeHidden.metadata);

      // 3. Direct JunnyFormPrintMapper.toPrintSnapshot on includeHidden=true JunnyFormSnapshot
      final JunnyFormSnapshot rawJunnySnap = schema.bindData(
        data,
        includeHidden: true,
        authorizedVisibilityOverrides: const <String, bool>{'discount': false},
      );
      final PrintFormSnapshot directSnap =
          JunnyFormPrintMapper.toPrintSnapshot(
        rawJunnySnap,
        // Even if caller passes rawFormData back into metadata, IO-02 strips unauthorized keys
        metadata: <String, Object?>{
          'secretMargin': 'LEAK_ATTEMPT',
          'extraTag': 'ok',
        },
      );
      assertMetadataClean(directSnap.metadata);
      expect(directSnap.metadata['extraTag'], 'ok');

      // 4. Controller extension with default includeHidden=false
      final JunnyFormController controller = JunnyFormController(
        initialValue: data,
        schema: schema,
      );
      addTearDown(controller.dispose);
      final PrintDocument ctrlDoc = controller.toPrintDocument(
        theme: offlineTestTheme(),
        authorizedVisibilityOverrides: const <String, bool>{'discount': false},
      );
      assertMetadataClean(ctrlDoc.metadata);
    });
  });
}
