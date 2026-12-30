import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';

import '../engine/pdf_document_engine.dart';
import '../engine/pdf_image_loader.dart';
import '../ir/print_block.dart';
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

/// 批量多单模式下的打印/导出范围。
enum _BatchActionScope { all, current }

/// 跨端自适应实时打印配置与预览工作台。
///
/// - **宽屏（`>= 600px`）**：左侧可折叠 [LayoutConfigPanel] + 右侧真矢量 PDF 实时预览；
/// - **窄屏（`< 600px`）**：全屏真矢量 PDF 预览 + 底部操作栏（配置抽屉、打印、导出）；
/// - 遵循联小君设计规范（纯矢量图标零 Emoji、Light/Dark 完整适配、`320×640 @ 2.0x` 零溢出）；
/// - 支持多打印模板切换（[availablePresets] + [onPresetSelected]）、本地偏好持久化记忆（[presetStore] + [persistenceKey]）与显式保存（[onSavePreset]）；
/// - 支持单单据与批量多单据模式（含 [BatchDocumentPager] 部分失败提示横幅，免疫 IO-05）。
class PrintPreviewStudio extends StatefulWidget {
  const PrintPreviewStudio({
    super.key,
    required this.document,
    this.batchDocuments,
    this.batchResult,
    this.initialPreset,
    this.availablePresets = const <PrintLayoutPreset>[],
    this.onPresetSelected,
    this.onSavePreset,
    this.presetStore,
    this.persistenceKey,
    this.onPresetChanged,
    this.onPrint,
    this.onShare,
    this.onPrintBatch,
    this.onShareBatch,
    this.engine = const PdfDocumentEngine(),
    this.imageLoader,
    this.localizations,
    this.previewBuilder,
    this.debounceDuration = const Duration(milliseconds: 220),
    this.previewMaxTableRows = 50,
    this.previewSampleThreshold = 80,
    this.rebuildPreviewOnChange = true,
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

  /// 可选多模板列表（如后端多套打印模板），非空时在配置面板展示「打印模板」选择条。
  final List<PrintLayoutPreset> availablePresets;

  /// 切换模板时的可选异步拉取/解析钩子（返回更新后的完整预设，返回 `null` 则直接应用 `selected`）。
  final FutureOr<PrintLayoutPreset?> Function(PrintLayoutPreset selected)?
  onPresetSelected;

  /// 可选显式「保存配置」回调（如写回后端模板或本地收藏）。
  final FutureOr<void> Function(PrintLayoutPreset preset)? onSavePreset;

  /// 可选本地偏好存储实现（搭配 [persistenceKey] 实现打开自动恢复、变更防抖落盘、重置自动清理）。
  final PrintPresetStore? presetStore;

  /// 持久化偏好键名（如 `'print_pref_purchase_order'`）。
  final String? persistenceKey;

  final ValueChanged<PrintLayoutPreset>? onPresetChanged;
  final FutureOr<void> Function(Uint8List pdfBytes, PrintDocument document)?
  onPrint;
  final FutureOr<void> Function(Uint8List pdfBytes, PrintDocument document)?
  onShare;

  /// 批量多单模式下选择「打印全部 N 份（合并 PDF）」时的可选回调。
  /// 若未提供而宿主提供了 [onPrint]，会自动将合并 PDF 字节与汇总文档透传至 [onPrint]。
  final FutureOr<void> Function(
    BatchPrintResult result,
    List<PrintDocument> documents,
  )?
  onPrintBatch;

  /// 批量多单模式下选择「导出全部 N 份（合并 PDF）」时的可选回调。
  /// 若未提供而宿主提供了 [onShare]，会自动将合并 PDF 字节与汇总文档透传至 [onShare]。
  final FutureOr<void> Function(
    BatchPrintResult result,
    List<PrintDocument> documents,
  )?
  onShareBatch;
  final PdfDocumentEngine engine;
  final PdfImageLoader? imageLoader;
  final PrintStudioLocalizations? localizations;
  final PrintPdfPreviewBuilder? previewBuilder;
  final Duration debounceDuration;

  /// 几百行大数据单据的实时排版抽样预览上限（默认 50 行；打印/导出始终输出全量，传 `null` 禁用抽样）。
  final int? previewMaxTableRows;

  /// 触发抽样预览保护的明细总行数阈值（默认 80 行）。
  final int previewSampleThreshold;

  /// 配置变更时是否通过变更子树 Key 强制重建自定义 [previewBuilder]。
  /// 默认 `true` 保持向后兼容；若宿主预览器支持热更新字节（如 `JunnyFileViewer`），设为 `false` 可复用同一 iframe 零闪烁刷新。
  final bool rebuildPreviewOnChange;

  final String? title;
  final bool showConfigPanel;

  @override
  State<PrintPreviewStudio> createState() => _PrintPreviewStudioState();
}

class _PrintPreviewStudioState extends State<PrintPreviewStudio> {
  late PrintLayoutPreset _preset;
  late PrintLayoutPreset _defaultPreset;
  String? _selectedPresetId;
  int _currentDocIndex = 0;
  bool _configDrawerOpenWide = true;
  int _previewRevision = 0;
  Timer? _debounceTimer;
  Timer? _persistTimer;
  PrintLayoutPreset? _pendingPersistPreset;
  bool _actionBusy = false;
  bool _previewAllRows = false;
  bool _userEdited = false;
  bool _loadingTemplate = false;
  bool _savingPreset = false;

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

  bool get _hasPersistence =>
      widget.presetStore != null &&
      widget.persistenceKey != null &&
      widget.persistenceKey!.isNotEmpty;

  int _countTableRows(PrintDocument doc) {
    int total = 0;
    for (final PrintBlock b in doc.visibleBlocks) {
      if (b is PrintTableBlock) {
        total += b.rows.length;
      }
    }
    return total;
  }

  int _maxVisibleTableCols(PrintDocument doc) {
    int maxCols = 0;
    for (final PrintBlock b in doc.visibleBlocks) {
      if (b is PrintTableBlock) {
        final int count =
            b.columns.where((PrintTableColumn c) => c.effectiveVisible).length;
        if (count > maxCols) maxCols = count;
      }
    }
    return maxCols;
  }

  bool _isPreviewSampled(PrintDocument effectiveDoc) {
    final int? cap = widget.previewMaxTableRows;
    if (_previewAllRows || cap == null || cap <= 0) return false;
    return _countTableRows(effectiveDoc) > widget.previewSampleThreshold;
  }

  PrintDocument _resolvePreviewDocument(PrintDocument effectiveDoc) {
    if (!_isPreviewSampled(effectiveDoc)) return effectiveDoc;
    final int cap = widget.previewMaxTableRows!;
    final List<PrintBlock> sampledBlocks = effectiveDoc.blocks.map((PrintBlock b) {
      if (b is PrintTableBlock && b.rows.length > cap) {
        return b.copyWith(
          rows: b.rows.take(cap).toList(),
          summarySourceRows: b.rows,
        );
      }
      return b;
    }).toList();
    return effectiveDoc.copyWith(blocks: sampledBlocks);
  }

  @override
  void initState() {
    super.initState();
    _configDrawerOpenWide = widget.showConfigPanel;
    _defaultPreset = PrintLayoutPreset.fromDocument(_baseDocument);
    _preset = widget.initialPreset ?? _defaultPreset;
    _selectedPresetId = _inferSelectedPresetId(_preset);
    _initLoadPersistedPreset();
  }

  String? _inferSelectedPresetId(PrintLayoutPreset preset) {
    for (final PrintLayoutPreset tpl in widget.availablePresets) {
      if (tpl.id == preset.id) return tpl.id;
    }
    return null;
  }

  void _initLoadPersistedPreset() {
    if (!_hasPersistence) return;
    final FutureOr<PrintLayoutPreset?> result = widget.presetStore!.load(
      widget.persistenceKey!,
    );
    if (result is Future<PrintLayoutPreset?>) {
      unawaited(
        result.then((PrintLayoutPreset? saved) {
          if (!mounted || _userEdited || saved == null) return;
          setState(() {
            _preset = saved;
            _selectedPresetId = _inferSelectedPresetId(saved);
            _previewRevision++;
          });
          widget.onPresetChanged?.call(saved);
        }).catchError((Object _) {}),
      );
    } else if (result != null) {
      _preset = result;
      _selectedPresetId = _inferSelectedPresetId(result);
    }
  }

  @override
  void didUpdateWidget(covariant PrintPreviewStudio oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.document.id != widget.document.id) {
      _currentDocIndex = 0;
      _userEdited = false;
      _defaultPreset = PrintLayoutPreset.fromDocument(_baseDocument);
      _preset = widget.initialPreset ?? _defaultPreset;
      _selectedPresetId = _inferSelectedPresetId(_preset);
      _previewRevision++;
      _initLoadPersistedPreset();
    } else {
      final int maxIdx = _allDocuments.length - 1;
      if (_currentDocIndex > maxIdx) {
        _currentDocIndex = maxIdx < 0 ? 0 : maxIdx;
        _previewRevision++;
      }
    }
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    final Timer? persistTimer = _persistTimer;
    _persistTimer = null;
    if (persistTimer?.isActive == true) {
      persistTimer!.cancel();
      if (_hasPersistence) {
        final PrintLayoutPreset toSave = _pendingPersistPreset ?? _preset;
        final FutureOr<void> res = widget.presetStore!.save(
          widget.persistenceKey!,
          toSave,
        );
        if (res is Future<void>) {
          unawaited(res.catchError((Object _) {}));
        }
      }
    } else {
      persistTimer?.cancel();
    }
    _pendingPersistPreset = null;
    super.dispose();
  }

  void _handlePresetChanged(PrintLayoutPreset next, {bool persist = true}) {
    _userEdited = true;
    setState(() {
      _preset = next;
    });
    widget.onPresetChanged?.call(next);
    _schedulePreviewRefresh();
    if (persist) {
      _schedulePersist(next);
    }
  }

  Future<void> _handleTemplateSelected(
    PrintLayoutPreset? selected, {
    StateSetter? sheetSetState,
  }) async {
    _userEdited = true;
    if (selected == null) {
      setState(() {
        _selectedPresetId = null;
        _preset = _defaultPreset;
      });
      sheetSetState?.call(() {});
      widget.onPresetChanged?.call(_defaultPreset);
      _schedulePreviewRefresh();
      _schedulePersist(_defaultPreset);
      return;
    }

    PrintLayoutPreset resolved = selected;
    if (widget.onPresetSelected != null) {
      setState(() => _loadingTemplate = true);
      sheetSetState?.call(() {});
      try {
        final PrintLayoutPreset? fetched = await widget.onPresetSelected!(
          selected,
        );
        if (!mounted) return;
        if (fetched != null) {
          resolved = fetched;
        }
      } finally {
        if (mounted) {
          setState(() => _loadingTemplate = false);
          sheetSetState?.call(() {});
        }
      }
    }
    if (!mounted) return;
    setState(() {
      _selectedPresetId = resolved.id;
      _preset = resolved;
    });
    sheetSetState?.call(() {});
    widget.onPresetChanged?.call(resolved);
    _schedulePreviewRefresh();
    _schedulePersist(resolved);
  }

  void _handleReset() {
    _userEdited = true;
    _persistTimer?.cancel();
    _pendingPersistPreset = null;
    if (_hasPersistence) {
      final FutureOr<void> rm = widget.presetStore!.remove(
        widget.persistenceKey!,
      );
      if (rm is Future<void>) {
        unawaited(rm.catchError((Object _) {}));
      }
    }
    setState(() {
      _selectedPresetId = null;
      _preset = _defaultPreset;
    });
    widget.onPresetChanged?.call(_defaultPreset);
    _schedulePreviewRefresh();
  }

  Future<void> _handleSavePreset(
    PrintStudioLocalizations l10n, {
    StateSetter? sheetSetState,
  }) async {
    if (_savingPreset || widget.onSavePreset == null) return;
    setState(() => _savingPreset = true);
    sheetSetState?.call(() {});
    try {
      await widget.onSavePreset!(_preset);
      if (_hasPersistence) {
        await widget.presetStore!.save(widget.persistenceKey!, _preset);
      }
      if (!mounted) return;
      final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(
        context,
      );
      messenger?.showSnackBar(
        SnackBar(
          content: Text(l10n.savedSuccessTip),
          duration: const Duration(seconds: 2),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _savingPreset = false);
        sheetSetState?.call(() {});
      }
    }
  }

  void _schedulePersist(PrintLayoutPreset preset) {
    if (!_hasPersistence) return;
    _persistTimer?.cancel();
    _pendingPersistPreset = preset;
    void doSave() {
      _pendingPersistPreset = null;
      if (!mounted || !_hasPersistence) return;
      final FutureOr<void> res = widget.presetStore!.save(
        widget.persistenceKey!,
        preset,
      );
      if (res is Future<void>) {
        unawaited(res.catchError((Object _) {}));
      }
    }

    if (widget.debounceDuration <= Duration.zero) {
      doSave();
      return;
    }
    _persistTimer = Timer(widget.debounceDuration, doSave);
  }

  void _schedulePreviewRefresh() {
    _debounceTimer?.cancel();
    if (widget.debounceDuration <= Duration.zero) {
      setState(() => _previewRevision++);
      return;
    }
    final Duration delay = (_previewAllRows &&
            _countTableRows(_effectiveDocument) > widget.previewSampleThreshold)
        ? const Duration(milliseconds: 450)
        : widget.debounceDuration;
    _debounceTimer = Timer(delay, () {
      if (!mounted) return;
      setState(() => _previewRevision++);
    });
  }

  /// 构建预览用 PDF（大数据单据在实时调排版期间抽样前 N 行以保丝滑）。
  Future<Uint8List> _buildPreviewPdf() {
    final PrintDocument previewDoc = _resolvePreviewDocument(_effectiveDocument);
    return widget.engine.build(
      previewDoc,
      imageLoader: widget.imageLoader,
    );
  }

  /// 构建完整全量 PDF（打印 / 导出始终输出全部明细行）。
  Future<Uint8List> _buildFullPdf() {
    return widget.engine.build(
      _effectiveDocument,
      imageLoader: widget.imageLoader,
    );
  }

  void _showSnackBarMessage(String message, {bool isError = false}) {
    if (!mounted) return;
    final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(
      context,
    );
    if (messenger == null) return;
    final ColorScheme colors = Theme.of(context).colorScheme;
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: isError ? TextStyle(color: colors.onErrorContainer) : null,
        ),
        backgroundColor: isError ? colors.errorContainer : null,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  PrintDocument _buildBatchSummaryDocument(
    List<PrintDocument> docs,
    BatchPrintResult result,
    String batchTitle,
  ) {
    return docs.first.copyWith(
      id: 'batch_${docs.length}_${docs.first.id}',
      title: batchTitle,
      metadata: <String, Object?>{
        ...docs.first.metadata,
        'batchTotalCount': result.totalCount,
        'batchSucceededIds': result.succeededIds,
        'batchFailureCount': result.failures.length,
        'batchStatus': result.status.name,
      },
    );
  }

  Future<void> _handlePrint(PrintStudioLocalizations l10n) async {
    if (_actionBusy) return;
    setState(() => _actionBusy = true);
    try {
      final PrintDocument doc = _effectiveDocument;
      final Uint8List bytes = await _buildFullPdf();
      if (widget.onPrint != null) {
        await widget.onPrint!(bytes, doc);
      } else {
        await Printing.layoutPdf(
          name: '${doc.title}.pdf',
          onLayout: (PdfPageFormat _) async => bytes,
        );
      }
    } catch (error) {
      _showSnackBarMessage(l10n.actionErrorTip(error), isError: true);
    } finally {
      if (mounted) {
        setState(() => _actionBusy = false);
      }
    }
  }

  Future<void> _handleShare(PrintStudioLocalizations l10n) async {
    if (_actionBusy) return;
    setState(() => _actionBusy = true);
    try {
      final PrintDocument doc = _effectiveDocument;
      final Uint8List bytes = await _buildFullPdf();
      if (widget.onShare != null) {
        await widget.onShare!(bytes, doc);
      } else {
        await Printing.sharePdf(
          bytes: bytes,
          filename: '${doc.title}.pdf',
        );
      }
    } catch (error) {
      _showSnackBarMessage(l10n.actionErrorTip(error), isError: true);
    } finally {
      if (mounted) {
        setState(() => _actionBusy = false);
      }
    }
  }

  Future<void> _handlePrintBatch(PrintStudioLocalizations l10n) async {
    if (_actionBusy) return;
    setState(() => _actionBusy = true);
    try {
      final List<PrintDocument> docs = _allDocuments
          .map(_preset.applyTo)
          .toList(growable: false);
      final String batchTitle =
          (widget.title != null && widget.title!.trim().isNotEmpty)
          ? widget.title!.trim()
          : l10n.batchDocumentTitle(docs.first.title, docs.length);
      final BatchPrintResult result = await widget.engine.buildBatch(
        docs,
        imageLoader: widget.imageLoader,
        batchTitle: batchTitle,
      );

      if (result.status == BatchPrintStatus.failed || !result.hasPdf) {
        _showSnackBarMessage(
          l10n.batchFailedTip(
            result.succeededIds.length,
            result.failures.length,
          ),
          isError: true,
        );
        return;
      }

      if (result.isPartial) {
        _showSnackBarMessage(
          l10n.batchPartialTip(
            result.succeededIds.length,
            result.failures.length,
          ),
        );
      }

      if (widget.onPrintBatch != null) {
        await widget.onPrintBatch!(result, docs);
      } else if (widget.onPrint != null) {
        final PrintDocument summaryDoc = _buildBatchSummaryDocument(
          docs,
          result,
          batchTitle,
        );
        await widget.onPrint!(result.pdfBytes!, summaryDoc);
      } else {
        await Printing.layoutPdf(
          name: '$batchTitle.pdf',
          onLayout: (PdfPageFormat _) async => result.pdfBytes!,
        );
      }
    } catch (error) {
      _showSnackBarMessage(l10n.actionErrorTip(error), isError: true);
    } finally {
      if (mounted) {
        setState(() => _actionBusy = false);
      }
    }
  }

  Future<void> _handleShareBatch(PrintStudioLocalizations l10n) async {
    if (_actionBusy) return;
    setState(() => _actionBusy = true);
    try {
      final List<PrintDocument> docs = _allDocuments
          .map(_preset.applyTo)
          .toList(growable: false);
      final String batchTitle =
          (widget.title != null && widget.title!.trim().isNotEmpty)
          ? widget.title!.trim()
          : l10n.batchDocumentTitle(docs.first.title, docs.length);
      final BatchPrintResult result = await widget.engine.buildBatch(
        docs,
        imageLoader: widget.imageLoader,
        batchTitle: batchTitle,
      );

      if (result.status == BatchPrintStatus.failed || !result.hasPdf) {
        _showSnackBarMessage(
          l10n.batchFailedTip(
            result.succeededIds.length,
            result.failures.length,
          ),
          isError: true,
        );
        return;
      }

      if (result.isPartial) {
        _showSnackBarMessage(
          l10n.batchPartialTip(
            result.succeededIds.length,
            result.failures.length,
          ),
        );
      }

      if (widget.onShareBatch != null) {
        await widget.onShareBatch!(result, docs);
      } else if (widget.onShare != null) {
        final PrintDocument summaryDoc = _buildBatchSummaryDocument(
          docs,
          result,
          batchTitle,
        );
        await widget.onShare!(result.pdfBytes!, summaryDoc);
      } else {
        await Printing.sharePdf(
          bytes: result.pdfBytes!,
          filename: '$batchTitle.pdf',
        );
      }
    } catch (error) {
      _showSnackBarMessage(l10n.actionErrorTip(error), isError: true);
    } finally {
      if (mounted) {
        setState(() => _actionBusy = false);
      }
    }
  }

  List<PopupMenuEntry<_BatchActionScope>> _buildBatchMenuItems({
    required bool isPrint,
    required PrintStudioLocalizations l10n,
    required Color brandBlue,
  }) {
    final int count = _allDocuments.length;
    return <PopupMenuEntry<_BatchActionScope>>[
      PopupMenuItem<_BatchActionScope>(
        value: _BatchActionScope.all,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              isPrint ? Icons.print_outlined : Icons.library_books_outlined,
              size: 18,
              color: brandBlue,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                isPrint
                    ? l10n.printAllMerged(count)
                    : l10n.exportAllMerged(count),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
      PopupMenuItem<_BatchActionScope>(
        value: _BatchActionScope.current,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(Icons.description_outlined, size: 18),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                isPrint ? l10n.printCurrentOnly : l10n.exportCurrentOnly,
              ),
            ),
          ],
        ),
      ),
    ];
  }

  void _onBatchScopeSelected(
    _BatchActionScope scope, {
    required bool isPrint,
    required PrintStudioLocalizations l10n,
  }) {
    if (isPrint) {
      unawaited(
        scope == _BatchActionScope.all
            ? _handlePrintBatch(l10n)
            : _handlePrint(l10n),
      );
    } else {
      unawaited(
        scope == _BatchActionScope.all
            ? _handleShareBatch(l10n)
            : _handleShare(l10n),
      );
    }
  }

  void _openMobileConfigSheet(PrintStudioLocalizations l10n) {
    bool sheetClosed = false;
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
            void safeSheetSetState(VoidCallback fn) {
              if (!sheetClosed && sheetContext.mounted && ctx.mounted) {
                sheetSetState(fn);
              }
            }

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
                      availablePresets: widget.availablePresets,
                      selectedPresetId: _selectedPresetId,
                      isTemplateLoading: _loadingTemplate,
                      onTemplateSelected: (PrintLayoutPreset? selected) {
                        unawaited(
                          _handleTemplateSelected(
                            selected,
                            sheetSetState: safeSheetSetState,
                          ),
                        );
                      },
                      onSave: widget.onSavePreset == null
                          ? null
                          : () => unawaited(
                              _handleSavePreset(
                                l10n,
                                sheetSetState: safeSheetSetState,
                              ),
                            ),
                      isSaving: _savingPreset,
                      localizations: l10n,
                      onPresetChanged: (PrintLayoutPreset next) {
                        _handlePresetChanged(next);
                        safeSheetSetState(() {});
                      },
                      onReset: () {
                        _handleReset();
                        safeSheetSetState(() {});
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    ).whenComplete(() {
      sheetClosed = true;
    });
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
        final bool showActionLabels = constraints.maxWidth >= 760;
        final double configWidth = constraints.maxWidth >= 900 ? 336 : 292;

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
                showActionLabels
                    ? TextButton.icon(
                        icon: Icon(
                          _configDrawerOpenWide
                              ? Icons.view_sidebar_outlined
                              : Icons.tune,
                          size: 18,
                        ),
                        label: Text(
                          _configDrawerOpenWide
                              ? l10n.collapseConfig
                              : l10n.expandConfig,
                        ),
                        onPressed: () => setState(
                          () => _configDrawerOpenWide = !_configDrawerOpenWide,
                        ),
                      )
                    : IconButton(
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
                if (_allDocuments.length > 1) ...<Widget>[
                  if (showActionLabels)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: PopupMenuButton<_BatchActionScope>(
                        enabled: !_actionBusy,
                        tooltip: l10n.actionShare,
                        onSelected: (_BatchActionScope scope) =>
                            _onBatchScopeSelected(
                              scope,
                              isPrint: false,
                              l10n: l10n,
                            ),
                        itemBuilder: (BuildContext _) => _buildBatchMenuItems(
                          isPrint: false,
                          l10n: l10n,
                          brandBlue: isDark
                              ? const Color(0xFF60A5FA)
                              : const Color(0xFF2F6BFF),
                        ),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: theme.colorScheme.outline,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Icon(
                                Icons.download_outlined,
                                size: 17,
                                color: _actionBusy
                                    ? theme.disabledColor
                                    : theme.colorScheme.primary,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                l10n.actionExportPdf,
                                style: theme.textTheme.labelLarge?.copyWith(
                                  color: _actionBusy
                                      ? theme.disabledColor
                                      : theme.colorScheme.primary,
                                ),
                              ),
                              const SizedBox(width: 2),
                              Icon(
                                Icons.arrow_drop_down,
                                size: 18,
                                color: _actionBusy
                                    ? theme.disabledColor
                                    : theme.colorScheme.primary,
                              ),
                            ],
                          ),
                        ),
                      ),
                    )
                  else
                    PopupMenuButton<_BatchActionScope>(
                      enabled: !_actionBusy,
                      tooltip: l10n.actionShare,
                      icon: const Icon(Icons.ios_share),
                      onSelected: (_BatchActionScope scope) =>
                          _onBatchScopeSelected(
                            scope,
                            isPrint: false,
                            l10n: l10n,
                          ),
                      itemBuilder: (BuildContext _) => _buildBatchMenuItems(
                        isPrint: false,
                        l10n: l10n,
                        brandBlue: isDark
                            ? const Color(0xFF60A5FA)
                            : const Color(0xFF2F6BFF),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: PopupMenuButton<_BatchActionScope>(
                      enabled: !_actionBusy,
                      tooltip: l10n.actionPrint,
                      onSelected: (_BatchActionScope scope) =>
                          _onBatchScopeSelected(
                            scope,
                            isPrint: true,
                            l10n: l10n,
                          ),
                      itemBuilder: (BuildContext _) => _buildBatchMenuItems(
                        isPrint: true,
                        l10n: l10n,
                        brandBlue: isDark
                            ? const Color(0xFF60A5FA)
                            : const Color(0xFF2F6BFF),
                      ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: _actionBusy
                              ? theme.disabledColor
                              : theme.colorScheme.primary,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Icon(
                              Icons.print,
                              size: 18,
                              color: theme.colorScheme.onPrimary,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              l10n.actionPrint,
                              style: theme.textTheme.labelLarge?.copyWith(
                                color: theme.colorScheme.onPrimary,
                              ),
                            ),
                            const SizedBox(width: 2),
                            Icon(
                              Icons.arrow_drop_down,
                              size: 18,
                              color: theme.colorScheme.onPrimary,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ] else ...<Widget>[
                  if (showActionLabels)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Tooltip(
                        message: l10n.actionShare,
                        child: OutlinedButton.icon(
                          onPressed: _actionBusy
                              ? null
                              : () => _handleShare(l10n),
                          icon: const Icon(Icons.download_outlined, size: 17),
                          label: Text(l10n.actionExportPdf),
                        ),
                      ),
                    )
                  else
                    IconButton(
                      tooltip: l10n.actionShare,
                      icon: const Icon(Icons.ios_share),
                      onPressed: _actionBusy ? null : () => _handleShare(l10n),
                    ),
                  Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: FilledButton.icon(
                      onPressed: _actionBusy ? null : () => _handlePrint(l10n),
                      icon: const Icon(Icons.print, size: 18),
                      label: Text(l10n.actionPrint),
                    ),
                  ),
                ],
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
                                  availablePresets: widget.availablePresets,
                                  selectedPresetId: _selectedPresetId,
                                  isTemplateLoading: _loadingTemplate,
                                  onTemplateSelected: (
                                    PrintLayoutPreset? selected,
                                  ) => unawaited(
                                    _handleTemplateSelected(selected),
                                  ),
                                  onSave: widget.onSavePreset == null
                                      ? null
                                      : () => unawaited(
                                          _handleSavePreset(l10n),
                                        ),
                                  isSaving: _savingPreset,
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
    final int totalRows = _countTableRows(effectiveDoc);
    final bool isSampled = _isPreviewSampled(effectiveDoc);
    final bool isLargeTable =
        widget.previewMaxTableRows != null &&
        totalRows > widget.previewSampleThreshold;
    final int maxCols = _maxVisibleTableCols(effectiveDoc);
    final PrintPageSetup currentSetup =
        _preset.pageSetup ?? effectiveDoc.pageSetup;
    final bool showWideHint =
        maxCols > 12 &&
        currentSetup.orientation == PrintOrientation.portrait &&
        !_preset.hideEmptyColumns &&
        _preset.tableOverflowMode == PrintTableOverflowMode.autoFit;

    final PrintDocument previewDoc = _resolvePreviewDocument(effectiveDoc);
    final PrintPdfPreviewBuilder? custom = widget.previewBuilder;
    final Widget corePreview;
    if (custom != null) {
      final Key previewKey = widget.rebuildPreviewOnChange
          ? ValueKey<String>(
              'preview_${previewDoc.id}_${_previewRevision}_$_previewAllRows',
            )
          : ValueKey<String>('preview_host_${previewDoc.id}');
      corePreview = KeyedSubtree(
        key: previewKey,
        child: custom(
          context,
          _buildPreviewPdf,
          previewDoc,
          previewDoc.pageSetup,
        ),
      );
    } else {
      corePreview = PdfPreview(
        key: ValueKey<String>(
          'pdf_preview_${previewDoc.id}_${_previewRevision}_$_previewAllRows',
        ),
        build: (PdfPageFormat _) => _buildPreviewPdf(),
        initialPageFormat: previewDoc.pageSetup.toPdfPageFormat(),
        allowPrinting: true,
        allowSharing: true,
        canChangeOrientation: false,
        canChangePageFormat: false,
        canDebug: false,
        pdfFileName: '${previewDoc.title}.pdf',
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

    if (!isLargeTable && !showWideHint) {
      return corePreview;
    }

    final ThemeData theme = Theme.of(context);
    final bool isDark = theme.brightness == Brightness.dark;
    final Color bannerBg = isDark
        ? const Color(0xFF1A2538)
        : const Color(0xFFF0F5FF);
    final Color bannerBorder = isDark
        ? const Color(0xFF2B3E5E)
        : const Color(0xFFD6E4FF);
    final Color brandBlue = isDark
        ? const Color(0xFF60A5FA)
        : const Color(0xFF2468D8);

    return Column(
      children: <Widget>[
        if (isLargeTable)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: bannerBg,
              border: Border(bottom: BorderSide(color: bannerBorder)),
            ),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: <Widget>[
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(Icons.speed_outlined, size: 16, color: brandBlue),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        isSampled
                            ? l10n.largeTableSampledBanner(
                                widget.previewMaxTableRows!,
                                totalRows,
                              )
                            : l10n.largeTableAllRowsBanner(totalRows),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: brandBlue,
                        ),
                      ),
                    ),
                  ],
                ),
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  onPressed: () {
                    setState(() {
                      _previewAllRows = !_previewAllRows;
                      _previewRevision++;
                    });
                  },
                  child: Text(
                    isSampled ? l10n.previewAllRows : l10n.previewSampledRows,
                  ),
                ),
              ],
            ),
          ),
        if (showWideHint)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            decoration: BoxDecoration(
              color: bannerBg,
              border: Border(bottom: BorderSide(color: bannerBorder)),
            ),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: <Widget>[
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(Icons.table_chart_outlined, size: 15, color: brandBlue),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        l10n.wideTableHintBanner(maxCols),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: brandBlue,
                        ),
                      ),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 4,
                  children: <Widget>[
                    TextButton(
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      onPressed: () => _handlePresetChanged(
                        _preset.copyWith(hideEmptyColumns: true),
                      ),
                      child: Text(l10n.quickHideEmpty),
                    ),
                    TextButton(
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      onPressed: () => _handlePresetChanged(
                        _preset.copyWith(
                          pageSetup: currentSetup.copyWith(
                            orientation: PrintOrientation.landscape,
                          ),
                        ),
                      ),
                      child: Text(l10n.quickLandscape),
                    ),
                  ],
                ),
              ],
            ),
          ),
        Expanded(child: corePreview),
      ],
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
              child: _allDocuments.length > 1
                  ? PopupMenuButton<_BatchActionScope>(
                      enabled: !_actionBusy,
                      tooltip: l10n.actionShare,
                      onSelected: (_BatchActionScope scope) =>
                          _onBatchScopeSelected(
                            scope,
                            isPrint: false,
                            l10n: l10n,
                          ),
                      itemBuilder: (BuildContext _) => _buildBatchMenuItems(
                        isPrint: false,
                        l10n: l10n,
                        brandBlue: brandBlue,
                      ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: theme.colorScheme.outline,
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: <Widget>[
                            Icon(
                              Icons.ios_share,
                              size: 16,
                              color: _actionBusy
                                  ? theme.disabledColor
                                  : theme.colorScheme.primary,
                            ),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                l10n.actionShare,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelLarge?.copyWith(
                                  color: _actionBusy
                                      ? theme.disabledColor
                                      : theme.colorScheme.primary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  : OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 10,
                        ),
                      ),
                      onPressed: _actionBusy ? null : () => _handleShare(l10n),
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
              child: _allDocuments.length > 1
                  ? PopupMenuButton<_BatchActionScope>(
                      enabled: !_actionBusy,
                      tooltip: l10n.actionPrint,
                      onSelected: (_BatchActionScope scope) =>
                          _onBatchScopeSelected(
                            scope,
                            isPrint: true,
                            l10n: l10n,
                          ),
                      itemBuilder: (BuildContext _) => _buildBatchMenuItems(
                        isPrint: true,
                        l10n: l10n,
                        brandBlue: brandBlue,
                      ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: _actionBusy ? theme.disabledColor : brandBlue,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: <Widget>[
                            const Icon(
                              Icons.print,
                              size: 16,
                              color: Colors.white,
                            ),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                l10n.actionPrint,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelLarge?.copyWith(
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  : FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: brandBlue,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 10,
                        ),
                      ),
                      onPressed: _actionBusy ? null : () => _handlePrint(l10n),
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
  List<PrintLayoutPreset> availablePresets = const <PrintLayoutPreset>[],
  FutureOr<PrintLayoutPreset?> Function(PrintLayoutPreset selected)?
  onPresetSelected,
  FutureOr<void> Function(PrintLayoutPreset preset)? onSavePreset,
  PrintPresetStore? presetStore,
  String? persistenceKey,
  ValueChanged<PrintLayoutPreset>? onPresetChanged,
  FutureOr<void> Function(Uint8List pdfBytes, PrintDocument document)? onPrint,
  FutureOr<void> Function(Uint8List pdfBytes, PrintDocument document)? onShare,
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
  PdfDocumentEngine engine = const PdfDocumentEngine(),
  PdfImageLoader? imageLoader,
  PrintStudioLocalizations? localizations,
  PrintPdfPreviewBuilder? previewBuilder,
  bool rebuildPreviewOnChange = true,
  String? title,
  bool showConfigPanel = true,
}) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => PrintPreviewStudio(
        document: document,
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
  List<PrintLayoutPreset> availablePresets = const <PrintLayoutPreset>[],
  FutureOr<PrintLayoutPreset?> Function(PrintLayoutPreset selected)?
  onPresetSelected,
  FutureOr<void> Function(PrintLayoutPreset preset)? onSavePreset,
  PrintPresetStore? presetStore,
  String? persistenceKey,
  ValueChanged<PrintLayoutPreset>? onPresetChanged,
  FutureOr<void> Function(Uint8List pdfBytes, PrintDocument document)? onPrint,
  FutureOr<void> Function(Uint8List pdfBytes, PrintDocument document)? onShare,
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
  PdfDocumentEngine engine = const PdfDocumentEngine(),
  PdfImageLoader? imageLoader,
  PrintStudioLocalizations? localizations,
  PrintPdfPreviewBuilder? previewBuilder,
  bool rebuildPreviewOnChange = true,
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
      ),
    ),
  );
}
