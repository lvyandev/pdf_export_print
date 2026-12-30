import 'package:junny_form/junny_form.dart';
import 'package:pdf_export_print/pdf_export_print.dart';

/// 附件 URL 解析回调：允许宿主为相对路径或 `fileId` 补齐签名或公网地址。
typedef JunnyPrintAttachmentUrlResolver = String? Function(
  JunnyFormAttachmentItemSnapshot item,
);

/// 将 `junny_form` 导出的纯数据 [JunnyFormSnapshot] 无损映射为
/// `pdf_export_print` 的 [PrintFormSnapshot] 与 [PrintDocument]。
class JunnyFormPrintMapper {
  const JunnyFormPrintMapper._();

  /// 将 [JunnyFormSnapshot] 转换为 [PrintFormSnapshot]。
  ///
  /// - 严格保留权限可见与业务可见双字段（[authorizedVisible] 与 [visible]，免疫 IO-02）；
  /// - 严格保留 `0` / `false` 原值与格式化展示文本（免疫 IO-03）；
  /// - 主表自动跳过 `subtable` 与 `attachment` 字段以避免重复，交由专用子表/画廊块渲染；
  /// - 支持叠加企业抬头、Logo、二维码/条码、审批流记录、页脚与附件 URL 解析器。
  static PrintFormSnapshot toPrintSnapshot(
    JunnyFormSnapshot snapshot, {
    String? id,
    String? title,
    String? subtitle,
    String? companyName,
    PrintImageSource? logo,
    PrintBarcodeSpec? barcode,
    Map<String, bool>? subtableVisibilityOverrides,
    List<PrintApprovalRecord> approvals = const <PrintApprovalRecord>[],
    List<PrintFooterItem> footerItems = const <PrintFooterItem>[],
    JunnyPrintAttachmentUrlResolver? attachmentUrlResolver,
    bool includeAttachmentsGallery = true,
    Map<String, Object?> metadata = const <String, Object?>{},
  }) {
    final List<PrintFormSection> sections = snapshot.sections
        .map(
          (JunnyFormSectionSnapshot s) => PrintFormSection(
            id: s.id,
            title: s.title,
            order: s.order,
            visible: s.printable,
          ),
        )
        .toList();

    final List<PrintFormField> fields = <PrintFormField>[];
    for (final JunnyFormFieldSnapshot f in snapshot.fields) {
      if (!f.printable) {
        continue;
      }
      if (f.kind == JunnyFormFieldKind.subtable ||
          f.kind == JunnyFormFieldKind.attachment) {
        continue;
      }
      final PrintFieldType fieldType = _mapFieldKind(f.kind, f.printMeta);
      final Object? mappedValue = f.kind == JunnyFormFieldKind.image
          ? _extractImageValues(f, attachmentUrlResolver)
          : f.rawValue;
      fields.add(
        PrintFormField(
          key: f.name,
          label: f.printMeta?.printLabel ?? f.label,
          value: mappedValue,
          displayText: _resolveFieldDisplayText(f),
          sectionId: f.sectionId,
          fieldType: fieldType,
          span: f.span.clamp(1, 24),
          order: f.order,
          visible: f.visible,
          authorizedVisible: f.authorizedVisible,
          alignment: _mapAlignment(f.printMeta?.columnAlignment),
        ),
      );
    }

    final List<PrintFormSubtable> subtables = snapshot.subtables
        .map(
          (JunnyFormSubtableSnapshot t) => _mapSubtable(
            t,
            visibilityOverrides: subtableVisibilityOverrides,
          ),
        )
        .toList();

    final List<PrintAttachmentItem> attachments = <PrintAttachmentItem>[];
    if (includeAttachmentsGallery) {
      for (final JunnyFormAttachmentSnapshot group in snapshot.attachments) {
        if (!group.effectiveVisible) {
          continue;
        }
        if (group.printMeta != null && !group.printMeta!.printable) {
          continue;
        }
        for (final JunnyFormAttachmentItemSnapshot item in group.items) {
          final String? resolvedUrl =
              attachmentUrlResolver?.call(item) ?? item.url;
          attachments.add(
            PrintAttachmentItem(
              name: item.name,
              url: resolvedUrl,
              sizeBytes: item.size,
              mimeType: item.mimeType,
              isImage: item.isImage,
            ),
          );
        }
      }
    }

    final String effectiveTitle =
        (title ?? snapshot.title ?? '').trim();

    return PrintFormSnapshot(
      id: id ??
          snapshot.rawFormData['id']?.toString() ??
          snapshot.rawFormData['docNo']?.toString() ??
          'form_snapshot',
      title: effectiveTitle,
      subtitle: subtitle,
      companyName: companyName,
      logo: logo,
      barcode: barcode,
      sections: sections,
      fields: fields,
      subtables: subtables,
      attachments: attachments,
      approvals: approvals,
      footerItems: footerItems,
      metadata: <String, Object?>{
        ...snapshot.rawFormData,
        ...metadata,
      },
    );
  }

  /// 将 [JunnyFormSnapshot] 直接构建为可渲染的 [PrintDocument]。
  static PrintDocument toPrintDocument(
    JunnyFormSnapshot snapshot, {
    String? id,
    String? title,
    String? subtitle,
    String? companyName,
    PrintImageSource? logo,
    PrintBarcodeSpec? barcode,
    Map<String, bool>? subtableVisibilityOverrides,
    List<PrintApprovalRecord> approvals = const <PrintApprovalRecord>[],
    List<PrintFooterItem> footerItems = const <PrintFooterItem>[],
    JunnyPrintAttachmentUrlResolver? attachmentUrlResolver,
    bool includeAttachmentsGallery = true,
    PrintThemeData? theme,
    PrintPageSetup? pageSetup,
    PrintPageChrome? chrome,
    PrintLayoutPreset? preset,
    DefaultLayoutBuilder layoutBuilder = const DefaultLayoutBuilder(),
    Map<String, Object?> metadata = const <String, Object?>{},
  }) {
    final PrintFormSnapshot printSnapshot = toPrintSnapshot(
      snapshot,
      id: id,
      title: title,
      subtitle: subtitle,
      companyName: companyName,
      logo: logo,
      barcode: barcode,
      subtableVisibilityOverrides: subtableVisibilityOverrides,
      approvals: approvals,
      footerItems: footerItems,
      attachmentUrlResolver: attachmentUrlResolver,
      includeAttachmentsGallery: includeAttachmentsGallery,
      metadata: metadata,
    );
    return layoutBuilder.build(
      printSnapshot,
      theme: theme,
      pageSetup: pageSetup,
      chrome: chrome,
      preset: preset,
    );
  }

  static String? _resolveFieldDisplayText(JunnyFormFieldSnapshot f) {
    if (f.kind == JunnyFormFieldKind.image) {
      return null;
    }
    if (f.displayText.isNotEmpty) {
      return f.displayText;
    }
    // 明确保留空串以避免 null 导致回退丢失原值语义；rawValue 非空时让底层处理。
    return f.rawValue == null ? '' : null;
  }

  static Object? _extractImageValues(
    JunnyFormFieldSnapshot field,
    JunnyPrintAttachmentUrlResolver? resolver,
  ) {
    final List<JunnyFormAttachmentItemSnapshot>? items = field.attachments;
    if (items != null && items.isNotEmpty) {
      return items
          .map(
            (JunnyFormAttachmentItemSnapshot item) => PrintImageSource.url(
              resolver?.call(item) ?? item.url ?? item.path ?? '',
              name: item.name,
              altText: item.name,
            ),
          )
          .where((PrintImageSource src) => src.hasSource)
          .toList();
    }
    return field.rawValue;
  }

  static PrintFormSubtable _mapSubtable(
    JunnyFormSubtableSnapshot subtable, {
    Map<String, bool>? visibilityOverrides,
  }) {
    final List<PrintFormSubtableColumn> columns = subtable.columns
        .map(
          (JunnyFormSubtableColumnSnapshot c) => PrintFormSubtableColumn(
            key: c.key,
            title: c.title,
            widthFlex: c.widthFlex,
            alignment: _mapAlignment(c.alignment) ??
                (c.valueType == JunnySubtableColumnValueType.number ||
                        c.valueType == JunnySubtableColumnValueType.currency
                    ? PrintTextAlignment.right
                    : PrintTextAlignment.left),
            enableSummary: c.enableSummary,
            summaryMode: _mapSummaryMode(c.summaryMode),
            fieldType: _mapColumnValueType(c.valueType),
          ),
        )
        .toList();

    final List<Map<String, Object?>> rows = subtable.rows.map((
      JunnyFormSubtableRowSnapshot row,
    ) {
      final Map<String, Object?> mapped = <String, Object?>{};
      for (final JunnyFormSubtableColumnSnapshot col in subtable.columns) {
        final JunnyFormSubtableCellSnapshot? cell = row.cells[col.key];
        if (cell == null) {
          mapped[col.key] = row.rawRow[col.key];
          continue;
        }
        final bool isNumericCol =
            col.valueType == JunnySubtableColumnValueType.number ||
            col.valueType == JunnySubtableColumnValueType.currency;
        if (isNumericCol) {
          final num? numericValue = PrintFormatters.tryParseNum(cell.rawValue);
          if (numericValue != null) {
            mapped[col.key] = PrintNumberCell(
              numericValue,
              formattedText:
                  cell.displayText.isNotEmpty ? cell.displayText : null,
              alignment: _mapAlignment(col.alignment) ?? PrintTextAlignment.right,
            );
            continue;
          }
        }
        mapped[col.key] =
            cell.displayText.isNotEmpty ? cell.displayText : cell.rawValue;
      }
      return mapped;
    }).toList();

    final String subtableId = subtable.tableCode.isNotEmpty
        ? subtable.tableCode
        : subtable.fieldName;
    final bool defaultVisible = subtable.visible &&
        (subtable.printMeta == null || subtable.printMeta!.printable);
    final bool? visOverride = visibilityOverrides?[subtableId] ??
        visibilityOverrides?[subtable.fieldName];

    return PrintFormSubtable(
      id: subtableId,
      title: subtable.label,
      sectionId: subtable.sectionId,
      columns: columns,
      rows: rows,
      order: subtable.order,
      visible: visOverride ?? defaultVisible,
      // 严守 IO-02：subtableVisibilityOverrides 仅影响业务 visible，绝不突破 authorizedVisible
      authorizedVisible: subtable.authorizedVisible,
    );
  }

  static PrintFieldType _mapFieldKind(
    JunnyFormFieldKind kind,
    JunnyFieldPrintMeta? printMeta,
  ) {
    final String? hint = printMeta?.formatHint?.toLowerCase();
    if (hint == 'currency' || hint == 'money' || hint == 'amount') {
      return PrintFieldType.currency;
    }
    if (hint == 'barcode' || hint == 'qrcode' || hint == 'qr') {
      return PrintFieldType.barcode;
    }
    if (hint == 'signature') {
      return PrintFieldType.signature;
    }
    switch (kind) {
      case JunnyFormFieldKind.multiline:
        return PrintFieldType.multiline;
      case JunnyFormFieldKind.number:
        return PrintFieldType.number;
      case JunnyFormFieldKind.date:
      case JunnyFormFieldKind.dateRange:
        return PrintFieldType.date;
      case JunnyFormFieldKind.boolean:
        return PrintFieldType.boolean;
      case JunnyFormFieldKind.image:
        return PrintFieldType.image;
      case JunnyFormFieldKind.attachment:
        return PrintFieldType.attachment;
      case JunnyFormFieldKind.text:
      case JunnyFormFieldKind.selection:
      case JunnyFormFieldKind.dict:
      case JunnyFormFieldKind.chips:
      case JunnyFormFieldKind.address:
      case JunnyFormFieldKind.subtable:
      case JunnyFormFieldKind.custom:
        return PrintFieldType.text;
    }
  }

  static PrintFieldType _mapColumnValueType(JunnySubtableColumnValueType type) {
    switch (type) {
      case JunnySubtableColumnValueType.text:
        return PrintFieldType.text;
      case JunnySubtableColumnValueType.number:
        return PrintFieldType.number;
      case JunnySubtableColumnValueType.currency:
        return PrintFieldType.currency;
      case JunnySubtableColumnValueType.date:
        return PrintFieldType.date;
      case JunnySubtableColumnValueType.image:
        return PrintFieldType.image;
      case JunnySubtableColumnValueType.attachment:
        return PrintFieldType.attachment;
    }
  }

  static PrintSummaryMode _mapSummaryMode(JunnySubtableSummaryMode mode) {
    switch (mode) {
      case JunnySubtableSummaryMode.sum:
        return PrintSummaryMode.sum;
      case JunnySubtableSummaryMode.count:
        return PrintSummaryMode.count;
      case JunnySubtableSummaryMode.avg:
        return PrintSummaryMode.average;
    }
  }

  static PrintTextAlignment? _mapAlignment(JunnyFieldPrintAlignment? align) {
    if (align == null) return null;
    switch (align) {
      case JunnyFieldPrintAlignment.start:
        return PrintTextAlignment.left;
      case JunnyFieldPrintAlignment.center:
        return PrintTextAlignment.center;
      case JunnyFieldPrintAlignment.end:
        return PrintTextAlignment.right;
    }
  }
}
