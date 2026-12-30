import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:junny_form/junny_form.dart';
import 'package:pdf_export_print/pdf_export_print.dart';
import 'package:pdf_export_print/ui.dart';

import 'junny_form_snapshot_mapper.dart';

/// 为 [JunnyFormController] 提供 1 行自动感知打印扩展（编辑页/详情页零字段重配）。
extension JunnyFormControllerPrintX on JunnyFormController {
  /// 从当前表单控制器自动导出 [PrintFormSnapshot]（含已挂载与 Headless 未挂载字段）。
  PrintFormSnapshot toPrintSnapshot({
    BuildContext? context,
    String? id,
    String? title,
    String? subtitle,
    String? companyName,
    PrintImageSource? logo,
    PrintBarcodeSpec? barcode,
    bool includeHidden = false,
    Map<String, bool>? authorizedVisibilityOverrides,
    Map<String, bool>? subtableVisibilityOverrides,
    String? attachmentUrlPrefix,
    JunnyPrintAttachmentUrlResolver? attachmentUrlResolver,
    JunnyPrintCustomFieldValueMapper? customFieldValueMapper,
    bool includeAttachmentsGallery = true,
    List<PrintApprovalRecord> approvals = const <PrintApprovalRecord>[],
    List<PrintFooterItem> footerItems = const <PrintFooterItem>[],
    Map<String, Object?> metadata = const <String, Object?>{},
  }) {
    final JunnyFormSnapshot formSnapshot = exportSnapshot(
      context: context,
      title: title,
      includeHidden: includeHidden,
      authorizedVisibilityOverrides: authorizedVisibilityOverrides,
      attachmentUrlPrefix: attachmentUrlPrefix,
    );
    final Set<String> unauthorizedKeys =
        JunnyFormPrintMapper.collectUnauthorizedKeys(
          schema: schema,
          formData: formSnapshot.rawFormData,
          authorizedVisibilityOverrides: authorizedVisibilityOverrides,
        );
    return JunnyFormPrintMapper.toPrintSnapshot(
      formSnapshot,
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
      excludedMetadataKeys: unauthorizedKeys,
    );
  }

  /// 从当前表单控制器自动构建完整 [PrintDocument]。
  PrintDocument toPrintDocument({
    BuildContext? context,
    String? id,
    String? title,
    String? subtitle,
    String? companyName,
    PrintImageSource? logo,
    PrintBarcodeSpec? barcode,
    bool includeHidden = false,
    Map<String, bool>? authorizedVisibilityOverrides,
    Map<String, bool>? subtableVisibilityOverrides,
    String? attachmentUrlPrefix,
    JunnyPrintAttachmentUrlResolver? attachmentUrlResolver,
    JunnyPrintCustomFieldValueMapper? customFieldValueMapper,
    bool includeAttachmentsGallery = true,
    List<PrintApprovalRecord> approvals = const <PrintApprovalRecord>[],
    List<PrintFooterItem> footerItems = const <PrintFooterItem>[],
    PrintThemeData? theme,
    PrintPageSetup? pageSetup,
    PrintPageChrome? chrome,
    PrintLayoutPreset? preset,
    DefaultLayoutBuilder layoutBuilder = const DefaultLayoutBuilder(),
    Map<String, Object?> metadata = const <String, Object?>{},
  }) {
    final PrintFormSnapshot snapshot = toPrintSnapshot(
      context: context,
      id: id,
      title: title,
      subtitle: subtitle,
      companyName: companyName,
      logo: logo,
      barcode: barcode,
      includeHidden: includeHidden,
      authorizedVisibilityOverrides: authorizedVisibilityOverrides,
      subtableVisibilityOverrides: subtableVisibilityOverrides,
      attachmentUrlPrefix: attachmentUrlPrefix,
      attachmentUrlResolver: attachmentUrlResolver,
      customFieldValueMapper: customFieldValueMapper,
      includeAttachmentsGallery: includeAttachmentsGallery,
      approvals: approvals,
      footerItems: footerItems,
      metadata: metadata,
    );
    return layoutBuilder.build(
      snapshot,
      theme: theme,
      pageSetup: pageSetup,
      chrome: chrome,
      preset: preset,
    );
  }

  /// 直接生成当前表单的矢量 PDF 字节。
  Future<Uint8List> buildPdfBytes({
    BuildContext? context,
    String? id,
    String? title,
    String? subtitle,
    String? companyName,
    PrintImageSource? logo,
    PrintBarcodeSpec? barcode,
    bool includeHidden = false,
    Map<String, bool>? authorizedVisibilityOverrides,
    Map<String, bool>? subtableVisibilityOverrides,
    String? attachmentUrlPrefix,
    JunnyPrintAttachmentUrlResolver? attachmentUrlResolver,
    JunnyPrintCustomFieldValueMapper? customFieldValueMapper,
    bool includeAttachmentsGallery = true,
    List<PrintApprovalRecord> approvals = const <PrintApprovalRecord>[],
    List<PrintFooterItem> footerItems = const <PrintFooterItem>[],
    PrintThemeData? theme,
    PrintPageSetup? pageSetup,
    PrintPageChrome? chrome,
    PrintLayoutPreset? preset,
    DefaultLayoutBuilder layoutBuilder = const DefaultLayoutBuilder(),
    PdfDocumentEngine engine = const PdfDocumentEngine(),
    PdfImageLoader? imageLoader,
  }) {
    final PrintDocument doc = toPrintDocument(
      context: context,
      id: id,
      title: title,
      subtitle: subtitle,
      companyName: companyName,
      logo: logo,
      barcode: barcode,
      includeHidden: includeHidden,
      authorizedVisibilityOverrides: authorizedVisibilityOverrides,
      subtableVisibilityOverrides: subtableVisibilityOverrides,
      attachmentUrlPrefix: attachmentUrlPrefix,
      attachmentUrlResolver: attachmentUrlResolver,
      customFieldValueMapper: customFieldValueMapper,
      includeAttachmentsGallery: includeAttachmentsGallery,
      approvals: approvals,
      footerItems: footerItems,
      theme: theme,
      pageSetup: pageSetup,
      chrome: chrome,
      preset: preset,
      layoutBuilder: layoutBuilder,
    );
    return engine.build(doc, imageLoader: imageLoader);
  }

  /// 一行打开跨端实时打印配置与预览工作台（自动感知当前表单全部字段与子表）。
  Future<void> openPrintPreview(
    BuildContext context, {
    String? id,
    String? title,
    String? subtitle,
    String? companyName,
    PrintImageSource? logo,
    PrintBarcodeSpec? barcode,
    bool includeHidden = false,
    Map<String, bool>? authorizedVisibilityOverrides,
    Map<String, bool>? subtableVisibilityOverrides,
    String? attachmentUrlPrefix,
    JunnyPrintAttachmentUrlResolver? attachmentUrlResolver,
    JunnyPrintCustomFieldValueMapper? customFieldValueMapper,
    bool includeAttachmentsGallery = true,
    List<PrintApprovalRecord> approvals = const <PrintApprovalRecord>[],
    List<PrintFooterItem> footerItems = const <PrintFooterItem>[],
    PrintThemeData? theme,
    PrintPageSetup? pageSetup,
    PrintPageChrome? chrome,
    PrintLayoutPreset? initialPreset,
    List<PrintLayoutPreset> availablePresets = const <PrintLayoutPreset>[],
    FutureOr<PrintLayoutPreset?> Function(PrintLayoutPreset selected)?
    onPresetSelected,
    FutureOr<void> Function(PrintLayoutPreset preset)? onSavePreset,
    PrintPresetStore? presetStore,
    String? persistenceKey,
    ValueChanged<PrintLayoutPreset>? onPresetChanged,
    FutureOr<void> Function(Uint8List pdfBytes, PrintDocument document)?
    onPrint,
    FutureOr<void> Function(Uint8List pdfBytes, PrintDocument document)?
    onShare,
    DefaultLayoutBuilder layoutBuilder = const DefaultLayoutBuilder(),
    PdfDocumentEngine engine = const PdfDocumentEngine(),
    PdfImageLoader? imageLoader,
    PrintStudioLocalizations? localizations,
    PrintPdfPreviewBuilder? previewBuilder,
    bool rebuildPreviewOnChange = true,
    bool showConfigPanel = true,
  }) {
    final PrintDocument doc = toPrintDocument(
      context: context,
      id: id,
      title: title,
      subtitle: subtitle,
      companyName: companyName,
      logo: logo,
      barcode: barcode,
      includeHidden: includeHidden,
      authorizedVisibilityOverrides: authorizedVisibilityOverrides,
      subtableVisibilityOverrides: subtableVisibilityOverrides,
      attachmentUrlPrefix: attachmentUrlPrefix,
      attachmentUrlResolver: attachmentUrlResolver,
      customFieldValueMapper: customFieldValueMapper,
      includeAttachmentsGallery: includeAttachmentsGallery,
      approvals: approvals,
      footerItems: footerItems,
      theme: theme,
      pageSetup: pageSetup,
      chrome: chrome,
      layoutBuilder: layoutBuilder,
    );
    return showPrintPreviewStudio(
      context,
      document: doc,
      initialPreset: initialPreset,
      availablePresets: availablePresets,
      onPresetSelected: onPresetSelected,
      onSavePreset: onSavePreset,
      presetStore: presetStore,
      persistenceKey: persistenceKey,
      onPresetChanged: onPresetChanged,
      onPrint: onPrint,
      onShare: onShare,
      engine: engine,
      imageLoader: imageLoader,
      localizations: localizations,
      previewBuilder: previewBuilder,
      rebuildPreviewOnChange: rebuildPreviewOnChange,
      title: title,
      showConfigPanel: showConfigPanel,
    );
  }
}

/// 为 Headless [JunnyFormSchema] 提供列表页零挂载单条/批量打印扩展。
extension JunnyFormSchemaPrintX on JunnyFormSchema {
  /// 基于业务数据 JSON 绑定表单 Schema 并导出 [PrintFormSnapshot]（无需挂载编辑页）。
  PrintFormSnapshot toPrintSnapshot(
    Map<String, dynamic> data, {
    BuildContext? context,
    String? id,
    String? title,
    String? subtitle,
    String? companyName,
    PrintImageSource? logo,
    PrintBarcodeSpec? barcode,
    bool includeHidden = false,
    Map<String, String>? displayTextOverrides,
    Map<String, bool>? authorizedVisibilityOverrides,
    Map<String, bool>? subtableVisibilityOverrides,
    String? attachmentUrlPrefix,
    JunnyPrintAttachmentUrlResolver? attachmentUrlResolver,
    JunnyPrintCustomFieldValueMapper? customFieldValueMapper,
    bool includeAttachmentsGallery = true,
    List<PrintApprovalRecord> approvals = const <PrintApprovalRecord>[],
    List<PrintFooterItem> footerItems = const <PrintFooterItem>[],
    Map<String, Object?> metadata = const <String, Object?>{},
  }) {
    final JunnyFormSnapshot formSnapshot = bindData(
      data,
      context: context,
      title: title,
      includeHidden: includeHidden,
      displayTextOverrides: displayTextOverrides,
      authorizedVisibilityOverrides: authorizedVisibilityOverrides,
      attachmentUrlPrefix: attachmentUrlPrefix,
    );
    final Set<String> unauthorizedKeys =
        JunnyFormPrintMapper.collectUnauthorizedKeys(
          schema: this,
          formData: data,
          authorizedVisibilityOverrides: authorizedVisibilityOverrides,
        );
    return JunnyFormPrintMapper.toPrintSnapshot(
      formSnapshot,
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
      excludedMetadataKeys: unauthorizedKeys,
    );
  }

  /// 基于业务数据 JSON 直接生成 [PrintDocument]。
  PrintDocument toPrintDocument(
    Map<String, dynamic> data, {
    BuildContext? context,
    String? id,
    String? title,
    String? subtitle,
    String? companyName,
    PrintImageSource? logo,
    PrintBarcodeSpec? barcode,
    bool includeHidden = false,
    Map<String, String>? displayTextOverrides,
    Map<String, bool>? authorizedVisibilityOverrides,
    Map<String, bool>? subtableVisibilityOverrides,
    String? attachmentUrlPrefix,
    JunnyPrintAttachmentUrlResolver? attachmentUrlResolver,
    JunnyPrintCustomFieldValueMapper? customFieldValueMapper,
    bool includeAttachmentsGallery = true,
    List<PrintApprovalRecord> approvals = const <PrintApprovalRecord>[],
    List<PrintFooterItem> footerItems = const <PrintFooterItem>[],
    PrintThemeData? theme,
    PrintPageSetup? pageSetup,
    PrintPageChrome? chrome,
    PrintLayoutPreset? preset,
    DefaultLayoutBuilder layoutBuilder = const DefaultLayoutBuilder(),
    Map<String, Object?> metadata = const <String, Object?>{},
  }) {
    final PrintFormSnapshot snapshot = toPrintSnapshot(
      data,
      context: context,
      id: id,
      title: title,
      subtitle: subtitle,
      companyName: companyName,
      logo: logo,
      barcode: barcode,
      includeHidden: includeHidden,
      displayTextOverrides: displayTextOverrides,
      authorizedVisibilityOverrides: authorizedVisibilityOverrides,
      subtableVisibilityOverrides: subtableVisibilityOverrides,
      attachmentUrlPrefix: attachmentUrlPrefix,
      attachmentUrlResolver: attachmentUrlResolver,
      customFieldValueMapper: customFieldValueMapper,
      includeAttachmentsGallery: includeAttachmentsGallery,
      approvals: approvals,
      footerItems: footerItems,
      metadata: metadata,
    );
    return layoutBuilder.build(
      snapshot,
      theme: theme,
      pageSetup: pageSetup,
      chrome: chrome,
      preset: preset,
    );
  }

  /// 为列表批量打印一次性构建多份 [PrintDocument]。
  List<PrintDocument> buildBatchDocuments(
    List<Map<String, dynamic>> records, {
    BuildContext? context,
    String? title,
    String? companyName,
    PrintImageSource? logo,
    String Function(Map<String, dynamic> record, int index)? idBuilder,
    String Function(Map<String, dynamic> record, int index)? titleBuilder,
    List<PrintApprovalRecord> Function(Map<String, dynamic> record, int index)?
    approvalsBuilder,
    bool includeHidden = false,
    Map<String, bool>? subtableVisibilityOverrides,
    String? attachmentUrlPrefix,
    JunnyPrintAttachmentUrlResolver? attachmentUrlResolver,
    JunnyPrintCustomFieldValueMapper? customFieldValueMapper,
    bool includeAttachmentsGallery = true,
    PrintThemeData? theme,
    PrintPageSetup? pageSetup,
    PrintPageChrome? chrome,
    PrintLayoutPreset? preset,
    DefaultLayoutBuilder layoutBuilder = const DefaultLayoutBuilder(),
  }) {
    final List<PrintDocument> docs = <PrintDocument>[];
    for (int i = 0; i < records.length; i++) {
      final Map<String, dynamic> record = records[i];
      docs.add(
        toPrintDocument(
          record,
          context: context,
          id: idBuilder?.call(record, i) ??
              record['id']?.toString() ??
              'record_$i',
          title: titleBuilder?.call(record, i) ?? title,
          companyName: companyName,
          logo: logo,
          approvals:
              approvalsBuilder?.call(record, i) ??
              const <PrintApprovalRecord>[],
          includeHidden: includeHidden,
          subtableVisibilityOverrides: subtableVisibilityOverrides,
          attachmentUrlPrefix: attachmentUrlPrefix,
          attachmentUrlResolver: attachmentUrlResolver,
          customFieldValueMapper: customFieldValueMapper,
          includeAttachmentsGallery: includeAttachmentsGallery,
          theme: theme,
          pageSetup: pageSetup,
          chrome: chrome,
          preset: preset,
          layoutBuilder: layoutBuilder,
        ),
      );
    }
    return docs;
  }

  /// 列表页单条直接打开打印工作台（无需挂载表单页）。
  Future<void> openPrintPreview(
    BuildContext context, {
    required Map<String, dynamic> data,
    String? id,
    String? title,
    String? subtitle,
    String? companyName,
    PrintImageSource? logo,
    PrintBarcodeSpec? barcode,
    bool includeHidden = false,
    Map<String, String>? displayTextOverrides,
    Map<String, bool>? authorizedVisibilityOverrides,
    Map<String, bool>? subtableVisibilityOverrides,
    String? attachmentUrlPrefix,
    JunnyPrintAttachmentUrlResolver? attachmentUrlResolver,
    JunnyPrintCustomFieldValueMapper? customFieldValueMapper,
    bool includeAttachmentsGallery = true,
    List<PrintApprovalRecord> approvals = const <PrintApprovalRecord>[],
    List<PrintFooterItem> footerItems = const <PrintFooterItem>[],
    PrintThemeData? theme,
    PrintPageSetup? pageSetup,
    PrintPageChrome? chrome,
    PrintLayoutPreset? initialPreset,
    List<PrintLayoutPreset> availablePresets = const <PrintLayoutPreset>[],
    FutureOr<PrintLayoutPreset?> Function(PrintLayoutPreset selected)?
    onPresetSelected,
    FutureOr<void> Function(PrintLayoutPreset preset)? onSavePreset,
    PrintPresetStore? presetStore,
    String? persistenceKey,
    ValueChanged<PrintLayoutPreset>? onPresetChanged,
    FutureOr<void> Function(Uint8List pdfBytes, PrintDocument document)?
    onPrint,
    FutureOr<void> Function(Uint8List pdfBytes, PrintDocument document)?
    onShare,
    DefaultLayoutBuilder layoutBuilder = const DefaultLayoutBuilder(),
    PdfDocumentEngine engine = const PdfDocumentEngine(),
    PdfImageLoader? imageLoader,
    PrintStudioLocalizations? localizations,
    PrintPdfPreviewBuilder? previewBuilder,
    bool rebuildPreviewOnChange = true,
    bool showConfigPanel = true,
  }) {
    final PrintDocument doc = toPrintDocument(
      data,
      context: context,
      id: id,
      title: title,
      subtitle: subtitle,
      companyName: companyName,
      logo: logo,
      barcode: barcode,
      includeHidden: includeHidden,
      displayTextOverrides: displayTextOverrides,
      authorizedVisibilityOverrides: authorizedVisibilityOverrides,
      subtableVisibilityOverrides: subtableVisibilityOverrides,
      attachmentUrlPrefix: attachmentUrlPrefix,
      attachmentUrlResolver: attachmentUrlResolver,
      customFieldValueMapper: customFieldValueMapper,
      includeAttachmentsGallery: includeAttachmentsGallery,
      approvals: approvals,
      footerItems: footerItems,
      theme: theme,
      pageSetup: pageSetup,
      chrome: chrome,
      layoutBuilder: layoutBuilder,
    );
    return showPrintPreviewStudio(
      context,
      document: doc,
      initialPreset: initialPreset,
      availablePresets: availablePresets,
      onPresetSelected: onPresetSelected,
      onSavePreset: onSavePreset,
      presetStore: presetStore,
      persistenceKey: persistenceKey,
      onPresetChanged: onPresetChanged,
      onPrint: onPrint,
      onShare: onShare,
      engine: engine,
      imageLoader: imageLoader,
      localizations: localizations,
      previewBuilder: previewBuilder,
      rebuildPreviewOnChange: rebuildPreviewOnChange,
      title: title,
      showConfigPanel: showConfigPanel,
    );
  }

  /// 列表页批量直接打开多单据打印工作台。
  Future<void> openBatchPrintPreview(
    BuildContext context, {
    required List<Map<String, dynamic>> records,
    BatchPrintResult? batchResult,
    String? title,
    String? companyName,
    PrintImageSource? logo,
    String Function(Map<String, dynamic> record, int index)? idBuilder,
    String Function(Map<String, dynamic> record, int index)? titleBuilder,
    List<PrintApprovalRecord> Function(Map<String, dynamic> record, int index)?
    approvalsBuilder,
    bool includeHidden = false,
    Map<String, bool>? subtableVisibilityOverrides,
    String? attachmentUrlPrefix,
    JunnyPrintAttachmentUrlResolver? attachmentUrlResolver,
    JunnyPrintCustomFieldValueMapper? customFieldValueMapper,
    bool includeAttachmentsGallery = true,
    PrintThemeData? theme,
    PrintPageSetup? pageSetup,
    PrintPageChrome? chrome,
    PrintLayoutPreset? initialPreset,
    List<PrintLayoutPreset> availablePresets = const <PrintLayoutPreset>[],
    FutureOr<PrintLayoutPreset?> Function(PrintLayoutPreset selected)?
    onPresetSelected,
    FutureOr<void> Function(PrintLayoutPreset preset)? onSavePreset,
    PrintPresetStore? presetStore,
    String? persistenceKey,
    ValueChanged<PrintLayoutPreset>? onPresetChanged,
    FutureOr<void> Function(Uint8List pdfBytes, PrintDocument document)?
    onPrint,
    FutureOr<void> Function(Uint8List pdfBytes, PrintDocument document)?
    onShare,
    FutureOr<void> Function(
      BatchPrintResult result,
      List<PrintDocument> documents,
    )?
    onPrintBatch,
    FutureOr<void> Function(
      BatchPrintResult result,
      List<PrintDocument> documents,
    )?
    onShareBatch,
    DefaultLayoutBuilder layoutBuilder = const DefaultLayoutBuilder(),
    PdfDocumentEngine engine = const PdfDocumentEngine(),
    PdfImageLoader? imageLoader,
    PrintStudioLocalizations? localizations,
    PrintPdfPreviewBuilder? previewBuilder,
    bool rebuildPreviewOnChange = true,
    bool showConfigPanel = true,
  }) {
    final List<PrintDocument> docs = buildBatchDocuments(
      records,
      context: context,
      title: title,
      companyName: companyName,
      logo: logo,
      idBuilder: idBuilder,
      titleBuilder: titleBuilder,
      approvalsBuilder: approvalsBuilder,
      includeHidden: includeHidden,
      subtableVisibilityOverrides: subtableVisibilityOverrides,
      attachmentUrlPrefix: attachmentUrlPrefix,
      attachmentUrlResolver: attachmentUrlResolver,
      customFieldValueMapper: customFieldValueMapper,
      includeAttachmentsGallery: includeAttachmentsGallery,
      theme: theme,
      pageSetup: pageSetup,
      chrome: chrome,
      layoutBuilder: layoutBuilder,
    );
    return showBatchPrintPreviewStudio(
      context,
      documents: docs,
      batchResult: batchResult,
      initialPreset: initialPreset,
      availablePresets: availablePresets,
      onPresetSelected: onPresetSelected,
      onSavePreset: onSavePreset,
      presetStore: presetStore,
      persistenceKey: persistenceKey,
      onPresetChanged: onPresetChanged,
      onPrint: onPrint,
      onShare: onShare,
      onPrintBatch: onPrintBatch,
      onShareBatch: onShareBatch,
      engine: engine,
      imageLoader: imageLoader,
      localizations: localizations,
      previewBuilder: previewBuilder,
      rebuildPreviewOnChange: rebuildPreviewOnChange,
      title: title,
      showConfigPanel: showConfigPanel,
    );
  }
}
