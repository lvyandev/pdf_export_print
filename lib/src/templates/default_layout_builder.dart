import '../formatters/print_formatters.dart';
import '../ir/print_block.dart';
import '../ir/print_cell.dart';
import '../ir/print_document.dart';
import '../ir/print_form_snapshot.dart';
import '../ir/print_page_chrome.dart';
import '../ir/print_page_setup.dart';
import '../theme/print_theme.dart';
import 'print_layout_preset.dart';

/// 无模板零配置默认布局生成器。
///
/// 根据 [PrintFormSnapshot] 自动推导分组、24 栅格主表（长文本/多行自动占整行）、
/// 多子表明细（序号+双层表头+定点合计）、图片画廊、审批记录与页脚，并可选叠加 [PrintLayoutPreset]。
class DefaultLayoutBuilder {
  const DefaultLayoutBuilder({
    this.longTextThreshold = 40,
    this.emptyText = '',
  });

  /// 单行文本长度超过该阈值时自动扩展为 24 栅格整行。
  final int longTextThreshold;

  /// 空字段默认展示占位文本。
  final String emptyText;

  /// 将通用 [PrintFormSnapshot] 构建为完整可渲染的 [PrintDocument]。
  PrintDocument build(
    PrintFormSnapshot snapshot, {
    PrintThemeData? theme,
    PrintPageSetup? pageSetup,
    PrintPageChrome? chrome,
    PrintLayoutPreset? preset,
  }) {
    final PrintThemeData resolvedTheme = theme ?? PrintThemeData.cleanDetail();
    final List<PrintBlock> blocks = <PrintBlock>[];

    // 1. 抬头区块
    if (snapshot.title.trim().isNotEmpty ||
        snapshot.companyName != null ||
        snapshot.logo != null ||
        snapshot.barcode != null) {
      blocks.add(
        PrintHeaderBlock(
          id: 'header',
          logo: snapshot.logo,
          companyName: snapshot.companyName,
          title: snapshot.title,
          subtitle: snapshot.subtitle,
          barcode: snapshot.barcode,
        ),
      );
    }

    // 2. 按分组构建主表字段与归属分组的子表
    final List<PrintFormSection> sortedSections =
        List<PrintFormSection>.of(snapshot.sections)
          ..sort((a, b) => a.order.compareTo(b.order));
    final Set<String> knownSectionIds =
        sortedSections.map((PrintFormSection s) => s.id).toSet();

    final List<PrintFormField> sortedFields =
        List<PrintFormField>.of(snapshot.fields)
          ..sort((a, b) => a.order.compareTo(b.order));
    final List<PrintFormSubtable> sortedSubtables =
        List<PrintFormSubtable>.of(snapshot.subtables)
          ..sort((a, b) => a.order.compareTo(b.order));

    // 未归属任何显式分组的顶层主表字段优先输出
    final List<PrintFormField> ungroupedFields = sortedFields
        .where(
          (PrintFormField f) =>
              f.sectionId == null || !knownSectionIds.contains(f.sectionId),
        )
        .toList();
    if (ungroupedFields.isNotEmpty) {
      final List<PrintGridItem> gridItems =
          ungroupedFields.map(_toGridItem).toList();
      if (gridItems.any((PrintGridItem i) => i.effectiveVisible)) {
        blocks.add(
          PrintGridBlock(
            id: 'main_grid',
            title: '基本信息',
            showTitle: false,
            items: gridItems,
          ),
        );
      }
    }

    // 逐分组输出（严格遵循 section.effectiveVisible，免疫 IO-02）
    for (final PrintFormSection section in sortedSections) {
      if (!section.effectiveVisible) {
        continue;
      }
      final List<PrintFormField> secFields = sortedFields
          .where((PrintFormField f) => f.sectionId == section.id)
          .toList();
      final List<PrintFormSubtable> secSubtables = sortedSubtables
          .where(
            (PrintFormSubtable t) =>
                t.sectionId == section.id && t.effectiveVisible,
          )
          .toList();

      final List<PrintGridItem> gridItems =
          secFields.map(_toGridItem).toList();
      final bool hasVisibleFields =
          gridItems.any((PrintGridItem i) => i.effectiveVisible);
      if (!hasVisibleFields && secSubtables.isEmpty) {
        continue;
      }

      if (hasVisibleFields) {
        blocks.add(
          PrintGridBlock(
            id: 'grid_${section.id}',
            title: section.title,
            showTitle: true,
            items: gridItems,
          ),
        );
      } else if (secSubtables.isNotEmpty) {
        final bool sameAsFirstSubtable =
            secSubtables.first.title.trim() == section.title.trim();
        if (!sameAsFirstSubtable && section.title.trim().isNotEmpty) {
          blocks.add(
            PrintSectionBlock(
              id: 'section_${section.id}',
              title: section.title,
            ),
          );
        }
      }

      for (final PrintFormSubtable sub in secSubtables) {
        blocks.add(_toTableBlock(sub));
      }
    }

    // 未归属任何分组的子表
    final List<PrintFormSubtable> ungroupedSubtables = sortedSubtables
        .where(
          (PrintFormSubtable t) =>
              t.effectiveVisible &&
              (t.sectionId == null || !knownSectionIds.contains(t.sectionId)),
        )
        .toList();
    for (final PrintFormSubtable sub in ungroupedSubtables) {
      blocks.add(_toTableBlock(sub));
    }

    // 3. 图片与附件画廊
    if (snapshot.attachments.isNotEmpty) {
      blocks.add(
        PrintGalleryBlock(
          id: 'gallery',
          attachments: snapshot.attachments,
        ),
      );
    }

    // 4. 审批记录
    if (snapshot.approvals.isNotEmpty) {
      blocks.add(
        PrintApprovalBlock(
          id: 'approval',
          records: snapshot.approvals,
        ),
      );
    }

    // 5. 单据末尾签字/制单栏
    if (snapshot.footerItems.isNotEmpty) {
      blocks.add(
        PrintFooterBlock(
          id: 'footer',
          items: snapshot.footerItems,
        ),
      );
    }

    PrintDocument doc = PrintDocument(
      id: snapshot.id,
      title: snapshot.title,
      subtitle: snapshot.subtitle,
      blocks: blocks,
      pageSetup: pageSetup ?? const PrintPageSetup.a4(),
      chrome: chrome ?? const PrintPageChrome(),
      theme: resolvedTheme,
      metadata: snapshot.metadata,
    );

    if (preset != null) {
      doc = preset.applyTo(doc);
    }
    return doc;
  }

  PrintGridItem _toGridItem(PrintFormField field) {
    final PrintCellValue cell = _buildCellForField(field);
    int resolvedSpan = field.span.clamp(1, 24);
    final String text = cell.plainText;
    if (field.fieldType == PrintFieldType.multiline ||
        field.fieldType == PrintFieldType.richText ||
        field.fieldType == PrintFieldType.image ||
        field.fieldType == PrintFieldType.attachment ||
        text.contains('\n') ||
        text.length > longTextThreshold) {
      resolvedSpan = 24;
    }

    return PrintGridItem(
      key: field.key,
      label: field.label,
      value: cell,
      span: resolvedSpan,
      visible: field.visible,
      authorizedVisible: field.authorizedVisible,
      alignment: field.alignment,
    );
  }

  PrintCellValue _buildCellForField(PrintFormField field) {
    switch (field.fieldType) {
      case PrintFieldType.image:
        final List<PrintImageSource> images = _extractImages(field.value);
        if (images.isNotEmpty) {
          return PrintImageCell(images);
        }
        return PrintTextCell(field.displayText ?? emptyText);

      case PrintFieldType.signature:
        final List<PrintImageSource> images = _extractImages(field.value);
        return PrintSignatureCell(
          images.isNotEmpty ? images.first : null,
          signerName: field.displayText,
        );

      case PrintFieldType.attachment:
        final List<PrintAttachmentItem> items = _extractAttachments(field.value);
        if (items.isNotEmpty) {
          return PrintAttachmentListCell(items);
        }
        return PrintTextCell(field.displayText ?? emptyText);

      case PrintFieldType.barcode:
        final String code =
            (field.displayText ?? field.value?.toString() ?? '').trim();
        if (code.isNotEmpty) {
          return PrintBarcodeCell(PrintBarcodeSpec.qr(code));
        }
        return PrintTextCell(emptyText);

      case PrintFieldType.number:
      case PrintFieldType.currency:
        final num? parsed = PrintFormatters.tryParseNum(field.value);
        if (field.displayText != null) {
          return PrintNumberCell(
            parsed,
            formattedText: field.displayText,
            alignment: field.alignment ?? PrintTextAlignment.right,
          );
        }
        return PrintNumberCell(
          parsed,
          decimals: field.decimals ??
              (field.fieldType == PrintFieldType.currency ? 2 : null),
          useThousandsSeparator:
              field.useThousands || field.fieldType == PrintFieldType.currency,
          prefix: field.prefix,
          suffix: field.suffix,
          emptyText: emptyText,
          alignment: field.alignment ?? PrintTextAlignment.right,
        );

      case PrintFieldType.date:
        if (field.displayText != null) {
          return PrintTextCell(field.displayText!, alignment: field.alignment);
        }
        return PrintTextCell(
          PrintFormatters.formatDate(field.value),
          alignment: field.alignment,
        );

      case PrintFieldType.boolean:
        if (field.displayText != null) {
          return PrintTextCell(field.displayText!, alignment: field.alignment);
        }
        return PrintTextCell.fromDynamic(
          field.value,
          trueText: field.trueText,
          falseText: field.falseText,
          emptyText: emptyText,
          alignment: field.alignment,
        );

      case PrintFieldType.text:
      case PrintFieldType.multiline:
      case PrintFieldType.richText:
        // IO-04: 普通文本字段绝不作为 HTML 解析，统一严格纯文本绘制；
        // IO-03: 严格保全 0 与 false。
        if (field.displayText != null) {
          return PrintTextCell(
            field.displayText!,
            alignment: field.alignment,
          );
        }
        return PrintTextCell.fromDynamic(
          field.value,
          trueText: field.trueText,
          falseText: field.falseText,
          emptyText: emptyText,
          alignment: field.alignment,
        );
    }
  }

  PrintTableBlock _toTableBlock(PrintFormSubtable sub) {
    final List<PrintTableColumn> columns = sub.columns.map((
      PrintFormSubtableColumn c,
    ) {
      final String? precomputedSummary = _resolvePrecomputedSummaryText(
        c,
        summaryTexts: sub.summaryTexts,
        summaries: sub.summaries,
      );
      if (precomputedSummary != null) {
        return PrintTableColumn(
          key: c.key,
          title: c.title,
          widthFlex: c.widthFlex,
          alignment: c.alignment,
          visible: c.visible,
          authorizedVisible: c.authorizedVisible,
          enableSummary: true,
          summaryMode: PrintSummaryMode.custom,
          summaryPrecision: c.summaryPrecision,
          customSummaryText: precomputedSummary,
        );
      }
      return PrintTableColumn(
        key: c.key,
        title: c.title,
        widthFlex: c.widthFlex,
        alignment: c.alignment,
        visible: c.visible,
        authorizedVisible: c.authorizedVisible,
        enableSummary: c.enableSummary,
        summaryMode: c.summaryMode,
        summaryPrecision: c.summaryPrecision,
      );
    }).toList();

    final Map<String, PrintFormSubtableColumn> colMap =
        <String, PrintFormSubtableColumn>{
          for (final PrintFormSubtableColumn c in sub.columns) c.key: c,
        };

    final List<PrintTableRow> rows = sub.rows.map((Map<String, Object?> row) {
      final Map<String, PrintCellValue> cells = <String, PrintCellValue>{};
      for (final PrintFormSubtableColumn col in sub.columns) {
        final Object? raw = row[col.key];
        final PrintFormSubtableColumn meta = colMap[col.key]!;
        if (raw is PrintCellValue) {
          cells[col.key] = raw;
        } else if (meta.fieldType == PrintFieldType.image) {
          final List<PrintImageSource> imgs = _extractImages(raw);
          cells[col.key] = imgs.isNotEmpty
              ? PrintImageCell(imgs, maxHeight: 44)
              : PrintTextCell(emptyText);
        } else if (meta.fieldType == PrintFieldType.signature) {
          final List<PrintImageSource> imgs = _extractImages(raw);
          cells[col.key] = PrintSignatureCell(
            imgs.isNotEmpty ? imgs.first : null,
            signerName: imgs.isEmpty && raw is String ? raw.trim() : null,
          );
        } else if (meta.fieldType == PrintFieldType.attachment) {
          final List<PrintAttachmentItem> items = _extractAttachments(raw);
          if (items.isNotEmpty) {
            cells[col.key] = PrintAttachmentListCell(items);
          } else if (raw is String && raw.trim().isNotEmpty) {
            cells[col.key] = PrintTextCell(
              raw.trim(),
              alignment: meta.alignment,
            );
          } else {
            cells[col.key] = PrintTextCell(
              emptyText,
              alignment: meta.alignment,
            );
          }
        } else if (meta.fieldType == PrintFieldType.number ||
            meta.fieldType == PrintFieldType.currency) {
          final num? parsed = PrintFormatters.tryParseNum(raw);
          cells[col.key] = PrintNumberCell(
            parsed,
            decimals: meta.decimals ??
                (meta.fieldType == PrintFieldType.currency ? 2 : null),
            useThousandsSeparator:
                meta.useThousands || meta.fieldType == PrintFieldType.currency,
            emptyText: emptyText,
            alignment: meta.alignment,
          );
        } else {
          cells[col.key] = PrintTextCell.fromDynamic(
            raw,
            emptyText: emptyText,
            alignment: meta.alignment,
          );
        }
      }
      return PrintTableRow(cells: cells, rawValues: row);
    }).toList();

    final bool shouldShowSummary =
        sub.showSummaryRow ?? columns.any((PrintTableColumn c) => c.enableSummary);

    return PrintTableBlock(
      id: sub.id,
      title: sub.title,
      showTitle: sub.title.trim().isNotEmpty,
      showIndexColumn: sub.showIndexColumn,
      headerGroups: sub.headerGroups,
      columns: columns,
      rows: rows,
      showSummaryRow: shouldShowSummary,
    );
  }

  String? _resolvePrecomputedSummaryText(
    PrintFormSubtableColumn col, {
    required Map<String, String> summaryTexts,
    required Map<String, num> summaries,
  }) {
    final String? explicitText = summaryTexts[col.key];
    if (explicitText != null && explicitText.trim().isNotEmpty) {
      return explicitText.trim();
    }
    final num? value = summaries[col.key];
    if (value == null || !value.isFinite) {
      return null;
    }
    final bool isWholeInt = value is int || value % 1 == 0;
    if (col.fieldType == PrintFieldType.currency) {
      return PrintFormatters.thousands(
        value,
        decimals: col.decimals ?? 2,
      );
    }
    if (col.useThousands) {
      return PrintFormatters.thousands(
        value,
        decimals: col.decimals ?? (isWholeInt ? 0 : col.summaryPrecision),
      );
    }
    if (col.decimals != null) {
      return value.toStringAsFixed(col.decimals!);
    }
    if (isWholeInt) {
      return value.toInt().toString();
    }
    return value.toStringAsFixed(col.summaryPrecision);
  }

  List<PrintImageSource> _extractImages(Object? value) {
    if (value == null) return const <PrintImageSource>[];
    if (value is PrintImageSource) {
      return value.hasSource ? <PrintImageSource>[value] : const <PrintImageSource>[];
    }
    if (value is String && value.trim().isNotEmpty) {
      return <PrintImageSource>[PrintImageSource.url(value.trim())];
    }
    if (value is Map) {
      final PrintImageSource? single = _imageFromMap(value);
      return single != null
          ? <PrintImageSource>[single]
          : const <PrintImageSource>[];
    }
    if (value is Iterable) {
      final List<PrintImageSource> out = <PrintImageSource>[];
      for (final Object? item in value) {
        if (item is PrintImageSource) {
          if (item.hasSource) out.add(item);
        } else if (item is String && item.trim().isNotEmpty) {
          out.add(PrintImageSource.url(item.trim()));
        } else if (item is Map) {
          final PrintImageSource? parsed = _imageFromMap(item);
          if (parsed != null) out.add(parsed);
        }
      }
      return out;
    }
    return const <PrintImageSource>[];
  }

  PrintImageSource? _imageFromMap(Map<dynamic, dynamic> item) {
    final String? url = (item['url'] ??
            item['fileUrl'] ??
            item['src'] ??
            item['downloadUrl'] ??
            item['previewUrl'])
        ?.toString()
        .trim();
    if (url == null || url.isEmpty) return null;
    final String? name =
        (item['name'] ?? item['fileName'] ?? item['originalName'])
            ?.toString()
            .trim();
    return PrintImageSource.url(
      url,
      name: (name != null && name.isNotEmpty) ? name : null,
      altText: (name != null && name.isNotEmpty) ? name : null,
    );
  }

  List<PrintAttachmentItem> _extractAttachments(Object? value) {
    if (value == null) return const <PrintAttachmentItem>[];
    if (value is PrintAttachmentItem) return <PrintAttachmentItem>[value];
    if (value is Map) {
      final Object? nested = value['attachments'];
      if (nested is Iterable && !_hasAttachmentMetadata(value)) {
        return _extractAttachments(nested);
      }
      if (!_hasAttachmentMetadata(value)) {
        return const <PrintAttachmentItem>[];
      }
      return <PrintAttachmentItem>[
        PrintAttachmentItem.fromJson(Map<String, dynamic>.from(value)),
      ];
    }
    if (value is Iterable) {
      final List<PrintAttachmentItem> out = <PrintAttachmentItem>[];
      for (final Object? item in value) {
        if (item is PrintAttachmentItem) {
          out.add(item);
        } else if (item is Map) {
          if (_hasAttachmentMetadata(item)) {
            out.add(
              PrintAttachmentItem.fromJson(Map<String, dynamic>.from(item)),
            );
          }
        } else if (item is String && item.trim().isNotEmpty) {
          final String trimmed = item.trim();
          final bool looksLikeUrl = _looksLikeAttachmentUrl(trimmed);
          out.add(
            PrintAttachmentItem(
              name: trimmed,
              url: looksLikeUrl ? trimmed : null,
            ),
          );
        }
      }
      return out;
    }
    return const <PrintAttachmentItem>[];
  }

  bool _hasAttachmentMetadata(Map<dynamic, dynamic> map) {
    const List<String> keys = <String>[
      'name',
      'fileName',
      'originalName',
      'fileKey',
      'url',
      'fileUrl',
      'downloadUrl',
      'previewUrl',
    ];
    for (final String key in keys) {
      final Object? raw = map[key];
      if (raw != null && raw.toString().trim().isNotEmpty) {
        return true;
      }
    }
    return false;
  }

  bool _looksLikeAttachmentUrl(String value) {
    final String lower = value.toLowerCase();
    return lower.startsWith('http://') ||
        lower.startsWith('https://') ||
        lower.startsWith('data:') ||
        lower.startsWith('/');
  }
}
