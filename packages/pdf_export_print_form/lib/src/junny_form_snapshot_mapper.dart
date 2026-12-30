import 'dart:typed_data';

import 'package:junny_form/junny_form.dart';
import 'package:pdf_export_print/pdf_export_print.dart';

/// 附件 URL 解析回调：允许宿主为相对路径或 `fileId` 补齐签名或公网地址。
typedef JunnyPrintAttachmentUrlResolver = String? Function(
  JunnyFormAttachmentItemSnapshot item,
);

/// 自定义字段展示值映射回调：用于 `JunnyFormFieldKind.custom` 等复杂结构字段。
///
/// 返回非 `null` 字符串时作为打印展示文本；返回 `null` 时回退到默认安全提取策略。
typedef JunnyPrintCustomFieldValueMapper = String? Function(
  JunnyFormFieldSnapshot field,
);

/// 将 `junny_form` 导出的纯数据 [JunnyFormSnapshot] 无损映射为
/// `pdf_export_print` 的 [PrintFormSnapshot] 与 [PrintDocument]。
class JunnyFormPrintMapper {
  const JunnyFormPrintMapper._();

  static const List<String> _customReadableKeys = <String>[
    'displayText',
    'displayName',
    'label',
    'title',
    'name',
    'text',
    'originalName',
    'fileName',
    'value',
    'desc',
    'description',
  ];

  static const List<String> _attachmentMapMarkerKeys = <String>[
    'id',
    'fileId',
    'sysFileMetadataId',
    'attachmentId',
    'originalName',
    'fileName',
    'name',
    'fileKey',
    'fileUrl',
    'url',
    'downloadUrl',
    'previewUrl',
    'filePath',
    'path',
    'src',
  ];

  /// 根据 Schema 与权限覆写表收集全部无权查看（`authorizedVisible == false`）的字段及子表键。
  ///
  /// 用于 `includeHidden: false` 导出时，即使快照本体已过滤掉隐藏字段，
  /// 仍能彻底剔除 `rawFormData` 中残留的敏感键（免疫 IO-02 旁路泄露）。
  static Set<String> collectUnauthorizedKeys({
    JunnyFormSchema? schema,
    Map<String, dynamic> formData = const <String, dynamic>{},
    Map<String, bool>? authorizedVisibilityOverrides,
  }) {
    final Set<String> keys = <String>{};
    if (schema != null) {
      for (final JunnyFormFieldSchema field in schema.fields) {
        final bool authorized =
            (authorizedVisibilityOverrides != null &&
                    authorizedVisibilityOverrides.containsKey(field.name))
                ? authorizedVisibilityOverrides[field.name]!
                : field.resolveAuthorizedVisible(formData);
        if (!authorized) {
          keys.add(field.name);
          if (field.subtableCode != null && field.subtableCode!.isNotEmpty) {
            keys.add(field.subtableCode!);
          }
        }
      }
    }
    if (authorizedVisibilityOverrides != null) {
      authorizedVisibilityOverrides.forEach((String k, bool allowed) {
        if (!allowed) {
          keys.add(k);
        }
      });
    }
    return keys;
  }

  /// 将 [JunnyFormSnapshot] 转换为 [PrintFormSnapshot]。
  ///
  /// - 严格保留权限可见与业务可见双字段（[authorizedVisible] 与 [visible]，免疫 IO-02），
  ///   并在构造 [PrintFormSnapshot.metadata] 时自动剔除无权查看的主表/子表/附件键；
  /// - 严格保留 `0` / `false` 原值与格式化展示文本（免疫 IO-03）；
  /// - 主表自动跳过 `subtable` 与普通 `attachment` 字段以避免重复（`formatHint == 'signature'` 的签名字段除外）；
  /// - 支持叠加企业抬头、Logo、二维码/条码、审批流记录、页脚、附件 URL 解析器与自定义字段映射器。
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
    JunnyPrintCustomFieldValueMapper? customFieldValueMapper,
    bool includeAttachmentsGallery = true,
    Map<String, Object?> metadata = const <String, Object?>{},
    Set<String> excludedMetadataKeys = const <String>{},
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
      if (f.kind == JunnyFormFieldKind.subtable) {
        continue;
      }
      final PrintFieldType fieldType = _mapFieldKind(f.kind, f.printMeta);
      if (f.kind == JunnyFormFieldKind.attachment &&
          fieldType != PrintFieldType.signature) {
        continue;
      }
      final Object? mappedValue =
          (fieldType == PrintFieldType.image ||
                  fieldType == PrintFieldType.signature)
              ? _extractImageValues(f, attachmentUrlResolver)
              : f.rawValue;
      fields.add(
        PrintFormField(
          key: f.name,
          label: f.printMeta?.printLabel ?? f.label,
          value: mappedValue,
          displayText: _resolveFieldDisplayText(
            f,
            fieldType: fieldType,
            mappedValue: mappedValue,
            customFieldValueMapper: customFieldValueMapper,
          ),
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
            attachmentUrlResolver: attachmentUrlResolver,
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
        if (_mapFieldKind(JunnyFormFieldKind.attachment, group.printMeta) ==
            PrintFieldType.signature) {
          continue;
        }
        for (final JunnyFormAttachmentItemSnapshot item in group.items) {
          attachments.add(_toAttachmentItem(item, attachmentUrlResolver));
        }
      }
    }

    final Set<String> unauthorizedKeys = _collectSnapshotUnauthorizedKeys(
      snapshot,
      excludedMetadataKeys,
    );
    final Map<String, Object?> sanitizedRawFormData = _sanitizeMetadata(
      snapshot.rawFormData,
      unauthorizedKeys,
    );
    final Map<String, Object?> sanitizedMetadata = _sanitizeMetadata(
      <String, Object?>{
        ...sanitizedRawFormData,
        ...metadata,
      },
      unauthorizedKeys,
    );

    final String effectiveTitle = (title ?? snapshot.title ?? '').trim();

    return PrintFormSnapshot(
      id: id ??
          sanitizedRawFormData['id']?.toString() ??
          sanitizedRawFormData['docNo']?.toString() ??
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
      metadata: sanitizedMetadata,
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
    JunnyPrintCustomFieldValueMapper? customFieldValueMapper,
    bool includeAttachmentsGallery = true,
    PrintThemeData? theme,
    PrintPageSetup? pageSetup,
    PrintPageChrome? chrome,
    PrintLayoutPreset? preset,
    DefaultLayoutBuilder layoutBuilder = const DefaultLayoutBuilder(),
    Map<String, Object?> metadata = const <String, Object?>{},
    Set<String> excludedMetadataKeys = const <String>{},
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
      customFieldValueMapper: customFieldValueMapper,
      includeAttachmentsGallery: includeAttachmentsGallery,
      metadata: metadata,
      excludedMetadataKeys: excludedMetadataKeys,
    );
    return layoutBuilder.build(
      printSnapshot,
      theme: theme,
      pageSetup: pageSetup,
      chrome: chrome,
      preset: preset,
    );
  }

  static Set<String> _collectSnapshotUnauthorizedKeys(
    JunnyFormSnapshot snapshot,
    Set<String> extraExcludedKeys,
  ) {
    final Set<String> keys = <String>{...extraExcludedKeys};

    void recordField(JunnyFormFieldSnapshot f) {
      if (!f.authorizedVisible) {
        keys.add(f.name);
        if (f.subtable != null) {
          keys.add(f.subtable!.fieldName);
          if (f.subtable!.tableCode.isNotEmpty) {
            keys.add(f.subtable!.tableCode);
          }
        }
      }
    }

    void recordSubtable(JunnyFormSubtableSnapshot t) {
      if (!t.authorizedVisible) {
        keys.add(t.fieldName);
        if (t.tableCode.isNotEmpty) {
          keys.add(t.tableCode);
        }
      }
    }

    void recordAttachment(JunnyFormAttachmentSnapshot a) {
      if (!a.authorizedVisible) {
        keys.add(a.fieldName);
      }
    }

    for (final JunnyFormFieldSnapshot f in snapshot.fields) {
      recordField(f);
    }
    for (final JunnyFormSubtableSnapshot t in snapshot.subtables) {
      recordSubtable(t);
    }
    for (final JunnyFormAttachmentSnapshot a in snapshot.attachments) {
      recordAttachment(a);
    }
    for (final JunnyFormSectionSnapshot s in snapshot.sections) {
      for (final JunnyFormFieldSnapshot f in s.fields) {
        recordField(f);
      }
      for (final JunnyFormSubtableSnapshot t in s.subtables) {
        recordSubtable(t);
      }
      for (final JunnyFormAttachmentSnapshot a in s.attachments) {
        recordAttachment(a);
      }
    }
    return keys;
  }

  static Map<String, Object?> _sanitizeMetadata(
    Map<String, Object?> source,
    Set<String> unauthorizedKeys,
  ) {
    if (unauthorizedKeys.isEmpty) {
      return Map<String, Object?>.from(source);
    }
    final Map<String, Object?> result = <String, Object?>{};
    source.forEach((String key, Object? value) {
      if (unauthorizedKeys.contains(key)) {
        return;
      }
      if (value is Map &&
          value.keys.any(
            (dynamic k) => unauthorizedKeys.contains(k.toString()),
          )) {
        final Map<String, Object?> filtered = <String, Object?>{};
        value.forEach((dynamic nestedKey, dynamic nestedValue) {
          final String ks = nestedKey.toString();
          if (!unauthorizedKeys.contains(ks)) {
            filtered[ks] = nestedValue;
          }
        });
        result[key] = filtered;
      } else {
        result[key] = value;
      }
    });
    return result;
  }

  static String? _resolveFieldDisplayText(
    JunnyFormFieldSnapshot f, {
    required PrintFieldType fieldType,
    required Object? mappedValue,
    JunnyPrintCustomFieldValueMapper? customFieldValueMapper,
  }) {
    if (fieldType == PrintFieldType.image) {
      return null;
    }

    if (f.kind == JunnyFormFieldKind.custom && customFieldValueMapper != null) {
      final String? mappedText = customFieldValueMapper(f);
      if (mappedText != null) {
        return mappedText;
      }
    }

    if (fieldType == PrintFieldType.signature) {
      if (f.displayText.isNotEmpty &&
          !_looksLikeRawObjectDump(f.displayText, f.rawValue)) {
        return f.displayText;
      }
      if (mappedValue is List<PrintImageSource> && mappedValue.isNotEmpty) {
        final String? firstName = mappedValue.first.name?.trim();
        if (firstName != null && firstName.isNotEmpty) {
          return firstName;
        }
      }
      if (f.rawValue is Map || f.rawValue is Iterable) {
        final String extracted = _extractReadableCustomValue(f.rawValue);
        return extracted.isNotEmpty ? extracted : null;
      }
      return null;
    }

    if (f.kind == JunnyFormFieldKind.custom) {
      final bool rawIsStructured = f.rawValue is Map || f.rawValue is Iterable;
      final bool isRawDump =
          _looksLikeRawObjectDump(f.displayText, f.rawValue);
      if (f.displayText.isNotEmpty && !isRawDump) {
        return f.displayText;
      }
      if (rawIsStructured) {
        return _extractReadableCustomValue(f.rawValue);
      }
      if (f.rawValue == null) {
        return '';
      }
      if (isRawDump ||
          f.rawValue.toString().trim().startsWith("Instance of '")) {
        return '';
      }
      return null;
    }

    if (f.displayText.isNotEmpty) {
      return f.displayText;
    }
    // 明确保留空串以避免 null 导致回退丢失原值语义；rawValue 非空时让底层处理。
    return f.rawValue == null ? '' : null;
  }

  static bool _looksLikeRawObjectDump(String text, Object? rawValue) {
    final String trimmed = text.trim();
    if (trimmed.isEmpty) {
      return false;
    }
    if (trimmed.startsWith("Instance of '")) {
      return true;
    }
    if (rawValue is Map) {
      return trimmed == rawValue.toString().trim();
    }
    if (rawValue is Iterable) {
      if (trimmed == rawValue.toString().trim()) {
        return true;
      }
      final bool hasComplexItem = rawValue.any(
        (Object? e) => e is Map || e is Iterable,
      );
      if (hasComplexItem) {
        final String joinedDump = rawValue
            .where((Object? e) => e != null)
            .map((Object? e) => e.toString())
            .where((String s) => s.isNotEmpty)
            .join(', ')
            .trim();
        if (trimmed == joinedDump) {
          return true;
        }
      }
    }
    return false;
  }

  static String _extractReadableCustomValue(
    Object? raw, {
    int depth = 0,
  }) {
    if (raw == null || depth > 4) {
      return '';
    }
    if (raw is String) {
      return raw.trim();
    }
    if (raw is bool) {
      return raw ? '是' : '否';
    }
    if (raw is num) {
      return raw == 0 ? '0' : raw.toString();
    }
    if (raw is DateTime) {
      return PrintFormatters.formatDate(raw);
    }
    if (raw is Map) {
      for (final String key in _customReadableKeys) {
        if (!raw.containsKey(key)) {
          continue;
        }
        final String extracted = _extractReadableCustomValue(
          raw[key],
          depth: depth + 1,
        );
        if (extracted.isNotEmpty) {
          return extracted;
        }
      }
      return '';
    }
    if (raw is Iterable) {
      final List<String> parts = <String>[];
      for (final Object? item in raw) {
        final String extracted = _extractReadableCustomValue(
          item,
          depth: depth + 1,
        );
        if (extracted.isNotEmpty) {
          parts.add(extracted);
        }
      }
      return parts.join(', ');
    }
    final String text = raw.toString().trim();
    if (text.startsWith("Instance of '")) {
      return '';
    }
    return text;
  }

  static List<PrintImageSource> _extractImageValues(
    JunnyFormFieldSnapshot field,
    JunnyPrintAttachmentUrlResolver? resolver,
  ) {
    final List<JunnyFormAttachmentItemSnapshot>? items = field.attachments;
    if (items != null && items.isNotEmpty) {
      return items
          .map(
            (JunnyFormAttachmentItemSnapshot item) =>
                _toImageSource(item, resolver),
          )
          .where((PrintImageSource src) => src.hasSource)
          .toList();
    }
    return _extractImageSourcesFromRaw(
      field.rawValue,
      columnCode: field.name,
      resolver: resolver,
    );
  }

  static String? _resolveItemUrl(
    JunnyFormAttachmentItemSnapshot item,
    JunnyPrintAttachmentUrlResolver? resolver,
  ) {
    final String? resolved = resolver?.call(item)?.trim();
    if (resolved != null && resolved.isNotEmpty) {
      return resolved;
    }
    final String? itemUrl = item.url?.trim();
    if (itemUrl != null && itemUrl.isNotEmpty) {
      return itemUrl;
    }
    final String? itemPath = item.path?.trim();
    if (itemPath != null && itemPath.isNotEmpty) {
      return itemPath;
    }
    final Object? rawSrc = item.raw?['src'];
    if (rawSrc is String && rawSrc.trim().isNotEmpty) {
      return rawSrc.trim();
    }
    return null;
  }

  static PrintImageSource _toImageSource(
    JunnyFormAttachmentItemSnapshot item,
    JunnyPrintAttachmentUrlResolver? resolver,
  ) {
    final String resolvedUrl = _resolveItemUrl(item, resolver) ?? '';
    return PrintImageSource.url(
      resolvedUrl,
      name: item.name,
      altText: item.name,
    );
  }

  static PrintAttachmentItem _toAttachmentItem(
    JunnyFormAttachmentItemSnapshot item,
    JunnyPrintAttachmentUrlResolver? resolver,
  ) {
    final String name = item.name.trim().isNotEmpty
        ? item.name.trim()
        : (item.id?.trim().isNotEmpty == true ? item.id!.trim() : '未命名附件');
    return PrintAttachmentItem(
      name: name,
      url: _resolveItemUrl(item, resolver),
      sizeBytes: item.size,
      mimeType: item.mimeType,
      isImage: item.isImage,
    );
  }

  static Object? _unwrapAttachmentContainerMap(
    Map<dynamic, dynamic> raw,
    String columnCode,
  ) {
    if (raw[columnCode] is Iterable) {
      return raw[columnCode];
    }
    if (raw['attachments'] is Iterable &&
        !raw.containsKey('id') &&
        !raw.containsKey('fileId') &&
        !raw.containsKey('sysFileMetadataId') &&
        !raw.containsKey('url') &&
        !raw.containsKey('fileUrl')) {
      return raw['attachments'];
    }
    return raw;
  }

  static bool _hasAttachmentMapKeys(Map<dynamic, dynamic> raw) {
    for (final String key in _attachmentMapMarkerKeys) {
      final Object? val = raw[key];
      if (val != null && val.toString().trim().isNotEmpty) {
        return true;
      }
    }
    return false;
  }

  static List<PrintImageSource> _extractImageSourcesFromRaw(
    Object? raw, {
    required String columnCode,
    JunnyPrintAttachmentUrlResolver? resolver,
  }) {
    if (raw == null) {
      return const <PrintImageSource>[];
    }
    if (raw is PrintImageSource) {
      return raw.hasSource
          ? <PrintImageSource>[raw]
          : const <PrintImageSource>[];
    }
    if (raw is Uint8List) {
      return raw.isNotEmpty
          ? <PrintImageSource>[PrintImageSource.bytes(raw)]
          : const <PrintImageSource>[];
    }
    if (raw is JunnyFormAttachmentItemSnapshot) {
      final PrintImageSource src = _toImageSource(raw, resolver);
      return src.hasSource
          ? <PrintImageSource>[src]
          : const <PrintImageSource>[];
    }
    if (raw is String) {
      final String trimmed = raw.trim();
      if (trimmed.isEmpty) {
        return const <PrintImageSource>[];
      }
      if (trimmed.toLowerCase().startsWith('data:')) {
        final JunnyFormAttachmentItemSnapshot item =
            JunnyFormAttachmentItemSnapshot(
          name: '',
          url: trimmed,
          isImage: true,
        );
        final PrintImageSource src = _toImageSource(item, resolver);
        return src.hasSource
            ? <PrintImageSource>[src]
            : const <PrintImageSource>[];
      }
      final List<Map<String, dynamic>> normalized =
          JunnyAttachmentCodec.normalize(trimmed, columnCode: columnCode);
      return normalized
          .map(
            (Map<String, dynamic> m) => _toImageSource(
              JunnyFormAttachmentItemSnapshot.fromMap(m, forceImage: true),
              resolver,
            ),
          )
          .where((PrintImageSource src) => src.hasSource)
          .toList();
    }
    if (raw is Map) {
      final Object? bytes = raw['bytes'];
      if (bytes is Uint8List && bytes.isNotEmpty) {
        final String? name =
            (raw['name'] ?? raw['fileName'] ?? raw['originalName'])?.toString();
        return <PrintImageSource>[
          PrintImageSource.bytes(bytes, name: name, altText: name),
        ];
      }
      final Object? unwrapped = _unwrapAttachmentContainerMap(raw, columnCode);
      if (!identical(unwrapped, raw)) {
        return _extractImageSourcesFromRaw(
          unwrapped,
          columnCode: columnCode,
          resolver: resolver,
        );
      }
      if (!_hasAttachmentMapKeys(raw)) {
        return const <PrintImageSource>[];
      }
      final List<Map<String, dynamic>> normalized =
          JunnyAttachmentCodec.normalize(raw, columnCode: columnCode);
      return normalized
          .map(
            (Map<String, dynamic> m) => _toImageSource(
              JunnyFormAttachmentItemSnapshot.fromMap(m, forceImage: true),
              resolver,
            ),
          )
          .where((PrintImageSource src) => src.hasSource)
          .toList();
    }
    if (raw is Iterable) {
      final List<PrintImageSource> out = <PrintImageSource>[];
      for (final Object? element in raw) {
        out.addAll(
          _extractImageSourcesFromRaw(
            element,
            columnCode: columnCode,
            resolver: resolver,
          ),
        );
      }
      return out;
    }
    return const <PrintImageSource>[];
  }

  static List<PrintAttachmentItem> _extractAttachmentItemsFromRaw(
    Object? raw, {
    required String columnCode,
    JunnyPrintAttachmentUrlResolver? resolver,
  }) {
    if (raw == null) {
      return const <PrintAttachmentItem>[];
    }
    if (raw is PrintAttachmentItem) {
      return <PrintAttachmentItem>[raw];
    }
    if (raw is JunnyFormAttachmentItemSnapshot) {
      return <PrintAttachmentItem>[_toAttachmentItem(raw, resolver)];
    }
    if (raw is String) {
      final String trimmed = raw.trim();
      if (trimmed.isEmpty) {
        return const <PrintAttachmentItem>[];
      }
      if (trimmed.toLowerCase().startsWith('data:')) {
        final JunnyFormAttachmentItemSnapshot item =
            JunnyFormAttachmentItemSnapshot(
          name: '未命名附件',
          url: trimmed,
          isImage: trimmed.toLowerCase().startsWith('data:image/'),
        );
        return <PrintAttachmentItem>[_toAttachmentItem(item, resolver)];
      }
      final List<Map<String, dynamic>> normalized =
          JunnyAttachmentCodec.normalize(trimmed, columnCode: columnCode);
      return normalized
          .map(
            (Map<String, dynamic> m) => _toAttachmentItem(
              JunnyFormAttachmentItemSnapshot.fromMap(m),
              resolver,
            ),
          )
          .toList();
    }
    if (raw is Map) {
      final Object? unwrapped = _unwrapAttachmentContainerMap(raw, columnCode);
      if (!identical(unwrapped, raw)) {
        return _extractAttachmentItemsFromRaw(
          unwrapped,
          columnCode: columnCode,
          resolver: resolver,
        );
      }
      if (!_hasAttachmentMapKeys(raw)) {
        return const <PrintAttachmentItem>[];
      }
      final List<Map<String, dynamic>> normalized =
          JunnyAttachmentCodec.normalize(raw, columnCode: columnCode);
      return normalized
          .map(
            (Map<String, dynamic> m) => _toAttachmentItem(
              JunnyFormAttachmentItemSnapshot.fromMap(m),
              resolver,
            ),
          )
          .toList();
    }
    if (raw is Iterable) {
      final List<PrintAttachmentItem> out = <PrintAttachmentItem>[];
      for (final Object? element in raw) {
        out.addAll(
          _extractAttachmentItemsFromRaw(
            element,
            columnCode: columnCode,
            resolver: resolver,
          ),
        );
      }
      return out;
    }
    return const <PrintAttachmentItem>[];
  }

  static PrintFormSubtable _mapSubtable(
    JunnyFormSubtableSnapshot subtable, {
    Map<String, bool>? visibilityOverrides,
    JunnyPrintAttachmentUrlResolver? attachmentUrlResolver,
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
        final Object? rawCellValue =
            cell != null ? cell.rawValue : row.rawRow[col.key];

        if (rawCellValue is PrintCellValue) {
          mapped[col.key] = rawCellValue;
          continue;
        }

        if (col.valueType == JunnySubtableColumnValueType.image) {
          mapped[col.key] = _extractImageSourcesFromRaw(
            rawCellValue,
            columnCode: col.key,
            resolver: attachmentUrlResolver,
          );
          continue;
        }

        if (col.valueType == JunnySubtableColumnValueType.attachment) {
          final List<PrintAttachmentItem> items = _extractAttachmentItemsFromRaw(
            rawCellValue,
            columnCode: col.key,
            resolver: attachmentUrlResolver,
          );
          if (items.isNotEmpty) {
            mapped[col.key] = items;
          } else if (cell != null &&
              cell.displayText.isNotEmpty &&
              !_looksLikeRawObjectDump(cell.displayText, rawCellValue)) {
            mapped[col.key] = cell.displayText;
          } else {
            mapped[col.key] = const <PrintAttachmentItem>[];
          }
          continue;
        }

        if (cell == null) {
          mapped[col.key] = rawCellValue;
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

    final Map<String, num> summaries = <String, num>{
      for (final JunnyFormSubtableColumnSnapshot c in subtable.columns)
        if (c.summaryValue != null) c.key: c.summaryValue!,
      ...subtable.summaries,
    };
    final Map<String, String> summaryTexts = <String, String>{
      for (final JunnyFormSubtableColumnSnapshot c in subtable.columns)
        if (c.summaryText != null && c.summaryText!.trim().isNotEmpty)
          c.key: c.summaryText!,
      ...subtable.summaryTexts,
    };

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
      summaries: summaries,
      summaryTexts: summaryTexts,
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
    final String? hint = printMeta?.formatHint?.trim().toLowerCase();
    if (hint == 'currency' || hint == 'money' || hint == 'amount') {
      return PrintFieldType.currency;
    }
    if (hint == 'barcode' || hint == 'qrcode' || hint == 'qr') {
      return PrintFieldType.barcode;
    }
    if (hint == 'signature') {
      return PrintFieldType.signature;
    }
    if (hint == 'richtext' ||
        hint == 'rich_text' ||
        hint == 'rich-text' ||
        hint == 'html') {
      return PrintFieldType.richText;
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
