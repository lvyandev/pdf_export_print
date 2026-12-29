import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';

import '../engine/pdf_document_engine.dart';
import '../engine/pdf_image_loader.dart';
import '../ir/print_document.dart';
import '../ir/print_page_setup.dart';
import '../templates/print_layout_preset.dart';
import 'batch_document_pager.dart';
import 'layout_config_panel.dart';
import 'print_studio_localizations.dart';

/// 可插拔的 PDF 预览视图构建器签名（默认使用 `printing` 的 [PdfPreview]，测试中可注入轻量视图）。
typedef PrintPdfPreviewBuilder =
    Widget Function(
      BuildContext context,
      Future<Uint8List> Function() buildPdf,
      PrintDocument document,
      PrintPageSetup pageSetup,
    );

/// 跨端自适应实时打印配置与预览工作台。
///
/// - **宽屏（`>= 600px`）**：左侧可折叠 [LayoutConfigPanel] + 右侧真矢量 PDF 实时预览；
/// - **窄屏（`< 600px`）**：全屏真矢量 PDF 预览 + 底部操作栏（配置抽屉、打印、导出）；
/// - 遵循联小君设计规范（纯矢量图标零 Emoji、Light/Dark 完整适配、`320×640 @ 2.0x` 零溢出）；
/// - 支持单单据与批量多单据模式（含 [BatchDocumentPager] 部分失败提示横幅，免疫 IO-05）。
class PrintPreviewStudio extends StatefulWidget {
  const PrintPreviewStudio({
    super.key,
    required this.document,
    this.batchDocuments,
    this.batchResult,
    this.initialPreset,
    this.onPresetChanged,
    this.onPrint,
    this.onShare,
    this.engine = const PdfDocumentEngine(),
    this.imageLoader,
    this.localizations,
    this.previewBuilder,
    this.debounceDuration = const Duration(milliseconds: 220),
    this.title,
    this.showConfigPanel = true,
  });

  /// 主预览单据（在批量模式下作为默认展示单据）。
  final PrintDocument document;

  /// 可选批量多单据列表（非空且多于 1 份时显示翻页条）。
  final List<PrintDocument>? batchDocuments;

  /// 可选批量构建结果（用于展示部分失败提示横幅，免疫 IO-05）。
  final BatchPrintResult? batchResult;

  final PrintLayoutPreset? initialPreset;
  final ValueChanged<PrintLayoutPreset>? onPresetChanged;
  final FutureOr<void> Function(Uint8List pdfBytes, PrintDocument document)?
  onPrint;
  final FutureOr<void> Function(Uint8List pdfBytes, PrintDocument document)?
  onShare;
  final PdfDocumentEngine engine;
  final PdfImageLoader? imageLoader;
  final PrintStudioLocalizations? localizations;
  final PrintPdfPreviewBuilder? previewBuilder;
  final Duration debounceDuration;
  final String? title;
  final bool showConfigPanel;

  @override
  State<PrintPreviewStudio> createState() => _PrintPreviewStudioState();
}

class _PrintPreviewStudioState extends State<PrintPreviewStudio> {
  late PrintLayoutPreset _preset;
  late PrintLayoutPreset _defaultPreset;
  int _currentDocIndex = 0;
  bool _configDrawerOpenWide = true;
  int _previewRevision = 0;
  Timer? _debounceTimer;
  bool _actionBusy = false;

  List<PrintDocument> get _allDocuments {
    final List<PrintDocument>? batch = widget.batchDocuments;
    if (batch != null && batch.isNotEmpty) return batch;
    return <PrintDocument>[widget.document];
  }

  PrintDocument get _baseDocument {
    final List<PrintDocument> docs = _allDocuments;
    final int safeIdx = _currentDocIndex.clamp(0, docs.length - 1);
    return docs[safeIdx];
  }

  PrintDocument get _effectiveDocument => _preset.applyTo(_baseDocument);

  @override
  void initState() {
    super.initState();
    _configDrawerOpenWide = widget.showConfigPanel;
    _defaultPreset = PrintLayoutPreset.fromDocument(_baseDocument);
    _preset = widget.initialPreset ?? _defaultPreset;
  }

  @override
  void didUpdateWidget(covariant PrintPreviewStudio oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.document.id != widget.document.id) {
      _currentDocIndex = 0;
      _defaultPreset = PrintLayoutPreset.fromDocument(_baseDocument);
      _preset = widget.initialPreset ?? _defaultPreset;
      _previewRevision++;
    }
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    super.dispose();
  }

  void _handlePresetChanged(PrintLayoutPreset next) {
    setState(() {
      _preset = next;
    });
    widget.onPresetChanged?.call(next);
    _schedulePreviewRefresh();
  }

  void _handleReset() {
    _handlePresetChanged(_defaultPreset);
  }

  void _schedulePreviewRefresh() {
    _debounceTimer?.cancel();
    if (widget.debounceDuration <= Duration.zero) {
      setState(() => _previewRevision++);
      return;
    }
    _debounceTimer = Timer(widget.debounceDuration, () {
      if (!mounted) return;
      setState(() => _previewRevision++);
    });
  }

  Future<Uint8List> _buildCurrentPdf() {
    return widget.engine.build(
      _effectiveDocument,
      imageLoader: widget.imageLoader,
    );
  }

  Future<void> _handlePrint() async {
    if (_actionBusy) return;
    setState(() => _actionBusy = true);
    try {
      final PrintDocument doc = _effectiveDocument;
      final Uint8List bytes = await _buildCurrentPdf();
      if (widget.onPrint != null) {
        await widget.onPrint!(bytes, doc);
      } else {
        await Printing.layoutPdf(
          name: '${doc.title}.pdf',
          onLayout: (PdfPageFormat _) async => bytes,
        );
      }
    } finally {
      if (mounted) {
        setState(() => _actionBusy = false);
      }
    }
  }

  Future<void> _handleShare() async {
    if (_actionBusy) return;
    setState(() => _actionBusy = true);
    try {
      final PrintDocument doc = _effectiveDocument;
      final Uint8List bytes = await _buildCurrentPdf();
      if (widget.onShare != null) {
        await widget.onShare!(bytes, doc);
      } else {
        await Printing.sharePdf(
          bytes: bytes,
          filename: '${doc.title}.pdf',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _actionBusy = false);
      }
    }
  }

  void _openMobileConfigSheet(PrintStudioLocalizations l10n) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (BuildContext sheetContext) {
        return StatefulBuilder(
          builder: (BuildContext ctx, StateSetter sheetSetState) {
            final ThemeData theme = Theme.of(ctx);
            return FractionallySizedBox(
              heightFactor: 0.85,
              child: Column(
                children: <Widget>[
                  const SizedBox(height: 8),
                  Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.outlineVariant,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    child: Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            l10n.configTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () => Navigator.of(sheetContext).pop(),
                          child: Text(l10n.actionClose),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: LayoutConfigPanel(
                      document: _baseDocument,
                      preset: _preset,
                      localizations: l10n,
                      onPresetChanged: (PrintLayoutPreset next) {
                        _handlePresetChanged(next);
                        sheetSetState(() {});
                      },
                      onReset: () {
                        _handleReset();
                        sheetSetState(() {});
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final PrintStudioLocalizations l10n =
        widget.localizations ?? PrintStudioLocalizations.of(context);
    final ThemeData theme = Theme.of(context);
    final bool isDark = theme.brightness == Brightness.dark;
    final Color canvasBg = isDark
        ? theme.colorScheme.surface
        : const Color(0xFFF5F7FB);
    final PrintDocument effectiveDoc = _effectiveDocument;

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final bool isWide = constraints.maxWidth >= 600;
        final double configWidth = constraints.maxWidth >= 900 ? 330 : 280;

        return Scaffold(
          backgroundColor: canvasBg,
          appBar: AppBar(
            title: Text(
              widget.title ??
                  (effectiveDoc.title.isNotEmpty
                      ? effectiveDoc.title
                      : l10n.studioTitle),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            actions: <Widget>[
              if (isWide && widget.showConfigPanel)
                IconButton(
                  tooltip: l10n.configTitle,
                  icon: Icon(
                    _configDrawerOpenWide
                        ? Icons.view_sidebar
                        : Icons.tune,
                  ),
                  onPressed: () => setState(
                    () => _configDrawerOpenWide = !_configDrawerOpenWide,
                  ),
                ),
              if (isWide) ...<Widget>[
                IconButton(
                  tooltip: l10n.actionShare,
                  icon: const Icon(Icons.ios_share),
                  onPressed: _actionBusy ? null : _handleShare,
                ),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilledButton.icon(
                    onPressed: _actionBusy ? null : _handlePrint,
                    icon: const Icon(Icons.print, size: 18),
                    label: Text(l10n.actionPrint),
                  ),
                ),
              ],
            ],
          ),
          body: Column(
            children: <Widget>[
              if (_allDocuments.length > 1 ||
                  (widget.batchResult != null &&
                      (widget.batchResult!.isPartial ||
                          widget.batchResult!.isFailed)))
                BatchDocumentPager(
                  currentIndex: _currentDocIndex,
                  totalCount: _allDocuments.length,
                  currentTitle: effectiveDoc.title,
                  batchResult: widget.batchResult,
                  localizations: l10n,
                  onIndexChanged: (int nextIndex) {
                    setState(() {
                      _currentDocIndex = nextIndex;
                      _previewRevision++;
                    });
                  },
                ),
              Expanded(
                child: isWide
                    ? Row(
                        children: <Widget>[
                          if (widget.showConfigPanel && _configDrawerOpenWide)
                            SizedBox(
                              width: configWidth,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  border: Border(
                                    right: BorderSide(
                                      color: theme.colorScheme.outlineVariant,
                                      width: 1,
                                    ),
                                  ),
                                ),
                                child: LayoutConfigPanel(
                                  document: _baseDocument,
                                  preset: _preset,
                                  localizations: l10n,
                                  onPresetChanged: _handlePresetChanged,
                                  onReset: _handleReset,
                                ),
                              ),
                            ),
                          Expanded(
                            child: _buildPreviewPane(effectiveDoc, l10n),
                          ),
                        ],
                      )
                    : _buildPreviewPane(effectiveDoc, l10n),
              ),
            ],
          ),
          bottomNavigationBar: isWide
              ? null
              : _buildNarrowBottomBar(l10n, theme, isDark),
        );
      },
    );
  }

  Widget _buildPreviewPane(
    PrintDocument effectiveDoc,
    PrintStudioLocalizations l10n,
  ) {
    final PrintPdfPreviewBuilder? custom = widget.previewBuilder;
    if (custom != null) {
      return KeyedSubtree(
        key: ValueKey<String>(
          'preview_${effectiveDoc.id}_$_previewRevision',
        ),
        child: custom(
          context,
          _buildCurrentPdf,
          effectiveDoc,
          effectiveDoc.pageSetup,
        ),
      );
    }

    return PdfPreview(
      key: ValueKey<String>('pdf_preview_${effectiveDoc.id}_$_previewRevision'),
      build: (PdfPageFormat _) => _buildCurrentPdf(),
      initialPageFormat: effectiveDoc.pageSetup.toPdfPageFormat(),
      allowPrinting: true,
      allowSharing: true,
      canChangeOrientation: false,
      canChangePageFormat: false,
      canDebug: false,
      pdfFileName: '${effectiveDoc.title}.pdf',
      loadingWidget: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const CircularProgressIndicator(),
            const SizedBox(height: 12),
            Text(l10n.buildingPreview),
          ],
        ),
      ),
    );
  }

  Widget _buildNarrowBottomBar(
    PrintStudioLocalizations l10n,
    ThemeData theme,
    bool isDark,
  ) {
    final Color brandBlue = isDark
        ? const Color(0xFF60A5FA)
        : const Color(0xFF2F6BFF);
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: isDark ? theme.colorScheme.surfaceContainerLow : Colors.white,
          border: Border(
            top: BorderSide(color: theme.colorScheme.outlineVariant, width: 1),
          ),
        ),
        child: Row(
          children: <Widget>[
            if (widget.showConfigPanel) ...<Widget>[
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
                  ),
                  onPressed: () => _openMobileConfigSheet(l10n),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      const Icon(Icons.tune, size: 16),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          l10n.actionConfig,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 6),
            ],
            Expanded(
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
                ),
                onPressed: _actionBusy ? null : _handleShare,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    const Icon(Icons.ios_share, size: 16),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        l10n.actionShare,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: brandBlue,
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
                ),
                onPressed: _actionBusy ? null : _handlePrint,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    const Icon(Icons.print, size: 16),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        l10n.actionPrint,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 快捷路由打开单单据打印预览工作台。
Future<void> showPrintPreviewStudio(
  BuildContext context, {
  required PrintDocument document,
  PrintLayoutPreset? initialPreset,
  ValueChanged<PrintLayoutPreset>? onPresetChanged,
  FutureOr<void> Function(Uint8List pdfBytes, PrintDocument document)? onPrint,
  FutureOr<void> Function(Uint8List pdfBytes, PrintDocument document)? onShare,
  PdfDocumentEngine engine = const PdfDocumentEngine(),
  PdfImageLoader? imageLoader,
  PrintStudioLocalizations? localizations,
  PrintPdfPreviewBuilder? previewBuilder,
  String? title,
  bool showConfigPanel = true,
}) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => PrintPreviewStudio(
        document: document,
        initialPreset: initialPreset,
        onPresetChanged: onPresetChanged,
        onPrint: onPrint,
        onShare: onShare,
        engine: engine,
        imageLoader: imageLoader,
        localizations: localizations,
        previewBuilder: previewBuilder,
        title: title,
        showConfigPanel: showConfigPanel,
      ),
    ),
  );
}

/// 快捷路由打开批量多单据打印预览工作台。
Future<void> showBatchPrintPreviewStudio(
  BuildContext context, {
  required List<PrintDocument> documents,
  BatchPrintResult? batchResult,
  PrintLayoutPreset? initialPreset,
  ValueChanged<PrintLayoutPreset>? onPresetChanged,
  FutureOr<void> Function(Uint8List pdfBytes, PrintDocument document)? onPrint,
  FutureOr<void> Function(Uint8List pdfBytes, PrintDocument document)? onShare,
  PdfDocumentEngine engine = const PdfDocumentEngine(),
  PdfImageLoader? imageLoader,
  PrintStudioLocalizations? localizations,
  PrintPdfPreviewBuilder? previewBuilder,
  String? title,
  bool showConfigPanel = true,
}) {
  assert(documents.isNotEmpty, 'documents 不能为空');
  return Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => PrintPreviewStudio(
        document: documents.first,
        batchDocuments: documents,
        batchResult: batchResult,
        initialPreset: initialPreset,
        onPresetChanged: onPresetChanged,
        onPrint: onPrint,
        onShare: onShare,
        engine: engine,
        imageLoader: imageLoader,
        localizations: localizations,
        previewBuilder: previewBuilder,
        title: title,
        showConfigPanel: showConfigPanel,
      ),
    ),
  );
}
