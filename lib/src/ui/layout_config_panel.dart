import 'package:flutter/material.dart';

import '../ir/print_block.dart';
import '../ir/print_cell.dart';
import '../ir/print_document.dart';
import '../ir/print_page_chrome.dart';
import '../ir/print_page_setup.dart';
import '../templates/print_layout_preset.dart';
import '../theme/print_theme.dart';
import 'print_studio_localizations.dart';

/// 实时打印布局配置面板（遵循联小君视觉规范、纯矢量图标、Light/Dark 自适应、窄屏 2.0x 零溢出）。
class LayoutConfigPanel extends StatefulWidget {
  const LayoutConfigPanel({
    super.key,
    required this.document,
    required this.preset,
    required this.onPresetChanged,
    required this.onReset,
    this.availablePresets = const <PrintLayoutPreset>[],
    this.selectedPresetId,
    this.isTemplateLoading = false,
    this.onTemplateSelected,
    this.onSave,
    this.isSaving = false,
    this.localizations,
  });

  final PrintDocument document;
  final PrintLayoutPreset preset;
  final ValueChanged<PrintLayoutPreset> onPresetChanged;
  final VoidCallback onReset;

  /// 可选命名打印模板列表（非空时在「排版设置」顶部展示紧凑模板选择条）。
  final List<PrintLayoutPreset> availablePresets;

  /// 当前选中的模板 ID（`null` 表示「智能默认」）。
  final String? selectedPresetId;

  /// 模板异步加载中状态指示。
  final bool isTemplateLoading;

  /// 切换模板回调（传入 `null` 表示切回「智能默认」）。
  final ValueChanged<PrintLayoutPreset?>? onTemplateSelected;

  /// 可选显式「保存配置」回调（非空时在底部与「恢复默认」并排展示主色保存按钮）。
  final VoidCallback? onSave;

  /// 保存配置执行中状态。
  final bool isSaving;

  final PrintStudioLocalizations? localizations;

  @override
  State<LayoutConfigPanel> createState() => _LayoutConfigPanelState();
}

class _LayoutConfigPanelState extends State<LayoutConfigPanel> {
  late final TextEditingController _watermarkController;
  late final TextEditingController _titleController;
  late final TextEditingController _companyController;
  late final TextEditingController _newSignOffController;
  final Set<String> _expandedBlockIds = <String>{};
  int _activeTab = 0; // 0 = 排版设置, 1 = 区块与字段
  bool _addingSignOff = false;

  String? _lastDispatchedTitle;
  String? _lastDispatchedCompany;
  String? _lastDispatchedWatermark;

  PrintHeaderBlock? get _headerBlock {
    for (final PrintBlock b in widget.document.blocks) {
      if (b is PrintHeaderBlock) return b;
    }
    return null;
  }

  PrintFooterBlock? get _footerBlock {
    for (final PrintBlock b in widget.document.blocks) {
      if (b is PrintFooterBlock) return b;
    }
    return null;
  }

  bool get _hasDocumentBarcode {
    final PrintHeaderBlock? h = _headerBlock;
    return h != null && h.barcode != null && h.barcode!.data.trim().isNotEmpty;
  }

  bool get _hasDocumentLogo {
    final PrintHeaderBlock? h = _headerBlock;
    return h != null && h.logo != null && h.logo!.hasSource;
  }

  String _resolvedTitleText(PrintLayoutPreset preset) {
    return preset.titleOverride ?? _headerBlock?.title ?? widget.document.title;
  }

  String _resolvedCompanyText(PrintLayoutPreset preset) {
    return preset.companyNameOverride ?? _headerBlock?.companyName ?? '';
  }

  String _resolvedWatermarkText(PrintLayoutPreset preset) {
    return preset.watermark?.text ??
        widget.document.chrome.watermark?.text ??
        '';
  }

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(
      text: _resolvedTitleText(widget.preset),
    );
    _companyController = TextEditingController(
      text: _resolvedCompanyText(widget.preset),
    );
    _watermarkController = TextEditingController(
      text: _resolvedWatermarkText(widget.preset),
    );
    _newSignOffController = TextEditingController();
  }

  @override
  void didUpdateWidget(covariant LayoutConfigPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    final bool presetIdentityChanged =
        oldWidget.preset.id != widget.preset.id ||
        oldWidget.document.id != widget.document.id;
    if (presetIdentityChanged) {
      _lastDispatchedTitle = null;
      _lastDispatchedCompany = null;
      _lastDispatchedWatermark = null;
    }

    final String nextTitle = _resolvedTitleText(widget.preset);
    if (nextTitle != _titleController.text &&
        (presetIdentityChanged || nextTitle != _lastDispatchedTitle)) {
      _titleController.text = nextTitle;
      _lastDispatchedTitle = nextTitle;
    }

    final String nextCompany = _resolvedCompanyText(widget.preset);
    if (nextCompany != _companyController.text &&
        (presetIdentityChanged || nextCompany != _lastDispatchedCompany)) {
      _companyController.text = nextCompany;
      _lastDispatchedCompany = nextCompany;
    }

    final String nextWatermark = _resolvedWatermarkText(widget.preset);
    if (nextWatermark != _watermarkController.text &&
        (presetIdentityChanged || nextWatermark != _lastDispatchedWatermark)) {
      _watermarkController.text = nextWatermark;
      _lastDispatchedWatermark = nextWatermark;
    }
  }

  @override
  void dispose() {
    _watermarkController.dispose();
    _titleController.dispose();
    _companyController.dispose();
    _newSignOffController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final PrintStudioLocalizations l10n =
        widget.localizations ?? PrintStudioLocalizations.of(context);
    final ThemeData theme = Theme.of(context);
    final bool isDark = theme.brightness == Brightness.dark;
    final Color brandBlue = isDark
        ? const Color(0xFF60A5FA)
        : const Color(0xFF2F6BFF);
    final Color cardBg = isDark
        ? theme.colorScheme.surfaceContainerLow
        : Colors.white;
    final Color borderColor = isDark
        ? theme.colorScheme.outlineVariant
        : const Color(0xFFE9EEF7);

    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: _buildSegmentedTabBar(
            l10n: l10n,
            brandBlue: brandBlue,
            isDark: isDark,
            borderColor: borderColor,
            theme: theme,
          ),
        ),
        Expanded(
          child: _activeTab == 0
              ? _buildLayoutTab(
                  l10n: l10n,
                  theme: theme,
                  isDark: isDark,
                  brandBlue: brandBlue,
                  cardBg: cardBg,
                  borderColor: borderColor,
                )
              : _buildBlocksTab(
                  l10n: l10n,
                  theme: theme,
                  isDark: isDark,
                  brandBlue: brandBlue,
                  cardBg: cardBg,
                  borderColor: borderColor,
                ),
        ),
        _buildBottomActionBar(
          l10n: l10n,
          brandBlue: brandBlue,
          cardBg: cardBg,
          borderColor: borderColor,
        ),
      ],
    );
  }

  Widget _buildBottomActionBar({
    required PrintStudioLocalizations l10n,
    required Color brandBlue,
    required Color cardBg,
    required Color borderColor,
  }) {
    final Widget resetButton = OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
        ),
      ),
      onPressed: widget.isSaving ? null : widget.onReset,
      icon: const Icon(Icons.restart_alt, size: 16),
      label: Text(
        l10n.actionReset,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      decoration: BoxDecoration(
        color: cardBg,
        border: Border(top: BorderSide(color: borderColor, width: 1)),
      ),
      child: widget.onSave == null
          ? SizedBox(width: double.infinity, child: resetButton)
          : Row(
              children: <Widget>[
                Expanded(child: resetButton),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: brandBlue,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 9,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: widget.isSaving ? null : widget.onSave,
                    icon: widget.isSaving
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.save_outlined, size: 16),
                    label: Text(
                      l10n.actionSave,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildSegmentedTabBar({
    required PrintStudioLocalizations l10n,
    required Color brandBlue,
    required bool isDark,
    required Color borderColor,
    required ThemeData theme,
  }) {
    final Color trackBg = isDark
        ? theme.colorScheme.surfaceContainerHighest
        : const Color(0xFFEEF3FB);
    final Color activeBg = isDark
        ? theme.colorScheme.surfaceContainerLow
        : Colors.white;

    Widget tabButton(int idx, IconData icon, String label) {
      final bool selected = _activeTab == idx;
      return Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(9),
          onTap: () => setState(() => _activeTab = idx),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
            decoration: BoxDecoration(
              color: selected ? activeBg : Colors.transparent,
              borderRadius: BorderRadius.circular(9),
              border: selected
                  ? Border.all(
                      color: brandBlue.withValues(alpha: isDark ? 0.5 : 0.25),
                    )
                  : null,
              boxShadow: selected && !isDark
                  ? <BoxShadow>[
                      BoxShadow(
                        color: const Color(0xFF1E3A8A).withValues(alpha: 0.06),
                        blurRadius: 4,
                        offset: const Offset(0, 1),
                      ),
                    ]
                  : null,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Icon(
                  icon,
                  size: 15,
                  color: selected
                      ? brandBlue
                      : theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      color: selected
                          ? brandBlue
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: trackBg,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: borderColor, width: 1),
      ),
      child: Row(
        children: <Widget>[
          tabButton(0, Icons.tune, l10n.tabLayout),
          const SizedBox(width: 3),
          tabButton(1, Icons.view_list_outlined, l10n.tabBlocks),
        ],
      ),
    );
  }

  Widget _buildLayoutTab({
    required PrintStudioLocalizations l10n,
    required ThemeData theme,
    required bool isDark,
    required Color brandBlue,
    required Color cardBg,
    required Color borderColor,
  }) {
    final PrintThemePreset currentTheme =
        widget.preset.themePreset ?? widget.document.theme.preset;
    final PrintPageSetup currentSetup =
        widget.preset.pageSetup ?? widget.document.pageSetup;
    final PrintBorderRegions currentBorders =
        widget.preset.borderRegions ?? const PrintBorderRegions();
    final bool showPageNumbers =
        widget.preset.showPageNumbers ?? widget.document.chrome.showPageNumbers;
    final PrintWatermarkConfig currentWatermark =
        widget.preset.watermark ??
        widget.document.chrome.watermark ??
        const PrintWatermarkConfig();
    final int currentMainCols = (widget.preset.mainGridColumns ?? 2).clamp(1, 3);

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
      children: <Widget>[
        // 0. 打印模板选择条（仅在提供 availablePresets 时显示）
        if (widget.availablePresets.isNotEmpty) ...<Widget>[
          _buildTemplateSelectorCard(
            l10n: l10n,
            theme: theme,
            isDark: isDark,
            brandBlue: brandBlue,
            cardBg: cardBg,
            borderColor: borderColor,
          ),
          const SizedBox(height: 8),
        ],

        // 1. 单据主题（等宽 2×2 卡片网格）
        _buildCard(
          cardBg: cardBg,
          borderColor: borderColor,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              _buildSectionHeader(l10n.themeSection, brandBlue, theme),
              const SizedBox(height: 8),
              _buildEqualRow(
                children: <Widget>[
                  _buildSegmentButton(
                    label: l10n.themeErpGrid,
                    selected: currentTheme == PrintThemePreset.erpGrid,
                    brandBlue: brandBlue,
                    isDark: isDark,
                    theme: theme,
                    onTap: () => widget.onPresetChanged(
                      widget.preset.copyWith(
                        themePreset: PrintThemePreset.erpGrid,
                      ),
                    ),
                  ),
                  _buildSegmentButton(
                    label: l10n.themeCleanDetail,
                    selected: currentTheme == PrintThemePreset.cleanDetail,
                    brandBlue: brandBlue,
                    isDark: isDark,
                    theme: theme,
                    onTap: () => widget.onPresetChanged(
                      widget.preset.copyWith(
                        themePreset: PrintThemePreset.cleanDetail,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              _buildEqualRow(
                children: <Widget>[
                  _buildSegmentButton(
                    label: l10n.themeOfficialDoc,
                    selected: currentTheme == PrintThemePreset.officialDoc,
                    brandBlue: brandBlue,
                    isDark: isDark,
                    theme: theme,
                    onTap: () => widget.onPresetChanged(
                      widget.preset.copyWith(
                        themePreset: PrintThemePreset.officialDoc,
                      ),
                    ),
                  ),
                  _buildSegmentButton(
                    label: l10n.themeMinimal,
                    selected: currentTheme == PrintThemePreset.minimal,
                    brandBlue: brandBlue,
                    isDark: isDark,
                    theme: theme,
                    onTap: () => widget.onPresetChanged(
                      widget.preset.copyWith(
                        themePreset: PrintThemePreset.minimal,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),

        // 2. 纸张与版式（等宽分组控件）
        _buildCard(
          cardBg: cardBg,
          borderColor: borderColor,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              _buildSectionHeader(l10n.pageSection, brandBlue, theme),
              const SizedBox(height: 8),
              _buildFieldLabel(l10n.paperLabel, theme),
              const SizedBox(height: 5),
              _buildEqualRow(
                children: <PrintPaperPreset>[
                  PrintPaperPreset.a4,
                  PrintPaperPreset.a5,
                  PrintPaperPreset.a3,
                  PrintPaperPreset.b5,
                ].map((PrintPaperPreset paper) {
                  return _buildSegmentButton(
                    label: paper.name.toUpperCase(),
                    selected: currentSetup.preset == paper,
                    brandBlue: brandBlue,
                    isDark: isDark,
                    theme: theme,
                    onTap: () => widget.onPresetChanged(
                      widget.preset.copyWith(
                        pageSetup: currentSetup.copyWith(preset: paper),
                      ),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 8),
              _buildFieldLabel(l10n.orientationLabel, theme),
              const SizedBox(height: 5),
              _buildEqualRow(
                children: <Widget>[
                  _buildSegmentButton(
                    label: l10n.portrait,
                    icon: Icons.stay_current_portrait,
                    selected:
                        currentSetup.orientation == PrintOrientation.portrait,
                    brandBlue: brandBlue,
                    isDark: isDark,
                    theme: theme,
                    onTap: () => widget.onPresetChanged(
                      widget.preset.copyWith(
                        pageSetup: currentSetup.copyWith(
                          orientation: PrintOrientation.portrait,
                        ),
                      ),
                    ),
                  ),
                  _buildSegmentButton(
                    label: l10n.landscape,
                    icon: Icons.stay_current_landscape,
                    selected:
                        currentSetup.orientation == PrintOrientation.landscape,
                    brandBlue: brandBlue,
                    isDark: isDark,
                    theme: theme,
                    onTap: () => widget.onPresetChanged(
                      widget.preset.copyWith(
                        pageSetup: currentSetup.copyWith(
                          orientation: PrintOrientation.landscape,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              _buildFieldLabel(l10n.fontScaleLabel, theme),
              const SizedBox(height: 5),
              _buildEqualRow(
                children: <Widget>[
                  _buildSegmentButton(
                    label: l10n.fontCompact,
                    selected: currentSetup.fontScale == PrintFontScale.compact,
                    brandBlue: brandBlue,
                    isDark: isDark,
                    theme: theme,
                    onTap: () => widget.onPresetChanged(
                      widget.preset.copyWith(
                        pageSetup: currentSetup.copyWith(
                          fontScale: PrintFontScale.compact,
                        ),
                      ),
                    ),
                  ),
                  _buildSegmentButton(
                    label: l10n.fontStandard,
                    selected: currentSetup.fontScale == PrintFontScale.standard,
                    brandBlue: brandBlue,
                    isDark: isDark,
                    theme: theme,
                    onTap: () => widget.onPresetChanged(
                      widget.preset.copyWith(
                        pageSetup: currentSetup.copyWith(
                          fontScale: PrintFontScale.standard,
                        ),
                      ),
                    ),
                  ),
                  _buildSegmentButton(
                    label: l10n.fontComfortable,
                    selected:
                        currentSetup.fontScale == PrintFontScale.comfortable,
                    brandBlue: brandBlue,
                    isDark: isDark,
                    theme: theme,
                    onTap: () => widget.onPresetChanged(
                      widget.preset.copyWith(
                        pageSetup: currentSetup.copyWith(
                          fontScale: PrintFontScale.comfortable,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              _buildFieldLabel(l10n.mainColumnsLabel, theme),
              const SizedBox(height: 5),
              _buildEqualRow(
                children: <(int, String)>[
                  (1, l10n.oneColumn),
                  (2, l10n.twoColumns),
                  (3, l10n.threeColumns),
                ].map(((int, String) opt) {
                  return _buildSegmentButton(
                    label: opt.$2,
                    selected: currentMainCols == opt.$1,
                    brandBlue: brandBlue,
                    isDark: isDark,
                    theme: theme,
                    onTap: () => _updateMainGridColumns(opt.$1),
                  );
                }).toList(),
              ),
              const SizedBox(height: 8),
              _buildFieldLabel(l10n.wideTableModeLabel, theme),
              const SizedBox(height: 5),
              _buildEqualRow(
                children: <Widget>[
                  _buildSegmentButton(
                    label: l10n.tableModeAutoFit,
                    selected: widget.preset.tableOverflowMode ==
                        PrintTableOverflowMode.autoFit,
                    brandBlue: brandBlue,
                    isDark: isDark,
                    theme: theme,
                    onTap: () => widget.onPresetChanged(
                      widget.preset.copyWith(
                        tableOverflowMode: PrintTableOverflowMode.autoFit,
                      ),
                    ),
                  ),
                  _buildSegmentButton(
                    label: l10n.tableModeSplitBands,
                    selected: widget.preset.tableOverflowMode ==
                        PrintTableOverflowMode.splitBands,
                    brandBlue: brandBlue,
                    isDark: isDark,
                    theme: theme,
                    onTap: () => widget.onPresetChanged(
                      widget.preset.copyWith(
                        tableOverflowMode: PrintTableOverflowMode.splitBands,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),

        // 3. 抬头与签字栏卡片
        _buildHeaderAndSignOffCard(
          l10n: l10n,
          theme: theme,
          isDark: isDark,
          brandBlue: brandBlue,
          cardBg: cardBg,
          borderColor: borderColor,
        ),
        const SizedBox(height: 8),

        // 4. 分区域边框（单行等宽 4 列）
        _buildCard(
          cardBg: cardBg,
          borderColor: borderColor,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              _buildSectionHeader(l10n.borderSection, brandBlue, theme),
              const SizedBox(height: 8),
              _buildEqualRow(
                children: <Widget>[
                  _buildTogglePill(
                    label: l10n.borderMain,
                    selected: currentBorders.main,
                    brandBlue: brandBlue,
                    isDark: isDark,
                    theme: theme,
                    onTap: () => _updateBorders(
                      currentBorders.copyWith(main: !currentBorders.main),
                    ),
                  ),
                  _buildTogglePill(
                    label: l10n.borderTable,
                    selected: currentBorders.table,
                    brandBlue: brandBlue,
                    isDark: isDark,
                    theme: theme,
                    onTap: () => _updateBorders(
                      currentBorders.copyWith(table: !currentBorders.table),
                    ),
                  ),
                  _buildTogglePill(
                    label: l10n.borderApproval,
                    selected: currentBorders.approval,
                    brandBlue: brandBlue,
                    isDark: isDark,
                    theme: theme,
                    onTap: () => _updateBorders(
                      currentBorders.copyWith(
                        approval: !currentBorders.approval,
                      ),
                    ),
                  ),
                  _buildTogglePill(
                    label: l10n.borderFooter,
                    selected: currentBorders.footer,
                    brandBlue: brandBlue,
                    isDark: isDark,
                    theme: theme,
                    onTap: () => _updateBorders(
                      currentBorders.copyWith(footer: !currentBorders.footer),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),

        // 5. 智能显示与水印
        _buildCard(
          cardBg: cardBg,
          borderColor: borderColor,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              _buildSectionHeader(l10n.chromeSection, brandBlue, theme),
              const SizedBox(height: 4),
              _buildCompactSwitch(
                title: l10n.showPageNumbers,
                value: showPageNumbers,
                brandBlue: brandBlue,
                onChanged: (bool v) => widget.onPresetChanged(
                  widget.preset.copyWith(showPageNumbers: v),
                ),
              ),
              _buildCompactSwitch(
                title: l10n.hideEmptyFields,
                value: widget.preset.hideEmptyFields,
                brandBlue: brandBlue,
                onChanged: (bool v) => widget.onPresetChanged(
                  widget.preset.copyWith(hideEmptyFields: v),
                ),
              ),
              _buildCompactSwitch(
                title: l10n.hideEmptyColumns,
                value: widget.preset.hideEmptyColumns,
                brandBlue: brandBlue,
                onChanged: (bool v) => widget.onPresetChanged(
                  widget.preset.copyWith(hideEmptyColumns: v),
                ),
              ),
              _buildCompactSwitch(
                title: l10n.autoTableSummary,
                value: widget.preset.autoTableSummary,
                brandBlue: brandBlue,
                onChanged: (bool v) => widget.onPresetChanged(
                  widget.preset.copyWith(autoTableSummary: v),
                ),
              ),
              if (_hasDocumentBarcode)
                _buildCompactSwitch(
                  title: l10n.showHeaderBarcode,
                  value: widget.preset.showHeaderBarcode ?? true,
                  brandBlue: brandBlue,
                  onChanged: (bool v) => widget.onPresetChanged(
                    widget.preset.copyWith(showHeaderBarcode: v),
                  ),
                ),
              _buildCompactSwitch(
                title: l10n.showWatermark,
                value: currentWatermark.enabled,
                brandBlue: brandBlue,
                onChanged: (bool v) {
                  final String text = _watermarkController.text.trim().isEmpty
                      ? l10n.defaultWatermarkText
                      : _watermarkController.text.trim();
                  if (_watermarkController.text.trim().isEmpty && v) {
                    _watermarkController.text = text;
                  }
                  _lastDispatchedWatermark = text;
                  widget.onPresetChanged(
                    widget.preset.copyWith(
                      watermark: currentWatermark.copyWith(
                        enabled: v,
                        text: text,
                      ),
                    ),
                  );
                },
              ),
              if (currentWatermark.enabled) ...<Widget>[
                const SizedBox(height: 6),
                TextField(
                  controller: _watermarkController,
                  decoration: _softBlueInputDecoration(
                    hintText: l10n.watermarkHint,
                    theme: theme,
                    isDark: isDark,
                  ),
                  onChanged: (String text) {
                    _lastDispatchedWatermark = text;
                    widget.onPresetChanged(
                      widget.preset.copyWith(
                        watermark: currentWatermark.copyWith(
                          enabled: true,
                          text: text,
                        ),
                      ),
                    );
                  },
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTemplateSelectorCard({
    required PrintStudioLocalizations l10n,
    required ThemeData theme,
    required bool isDark,
    required Color brandBlue,
    required Color cardBg,
    required Color borderColor,
  }) {
    return _buildCard(
      cardBg: cardBg,
      borderColor: borderColor,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: _buildSectionHeader(
                  l10n.templateSection,
                  brandBlue,
                  theme,
                ),
              ),
              if (widget.isTemplateLoading)
                SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: brandBlue,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: <Widget>[
              _buildChoiceChip(
                label: l10n.templateSmartDefault,
                selected: widget.selectedPresetId == null,
                brandBlue: brandBlue,
                isDark: isDark,
                compact: true,
                onSelected: () {
                  if (!widget.isTemplateLoading) {
                    widget.onTemplateSelected?.call(null);
                  }
                },
              ),
              for (final PrintLayoutPreset tpl in widget.availablePresets)
                _buildChoiceChip(
                  label: tpl.name,
                  selected: widget.selectedPresetId == tpl.id,
                  brandBlue: brandBlue,
                  isDark: isDark,
                  compact: true,
                  onSelected: () {
                    if (!widget.isTemplateLoading) {
                      widget.onTemplateSelected?.call(tpl);
                    }
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildHeaderAndSignOffCard({
    required PrintStudioLocalizations l10n,
    required ThemeData theme,
    required bool isDark,
    required Color brandBlue,
    required Color cardBg,
    required Color borderColor,
  }) {
    final bool showCompany = widget.preset.showCompanyName ?? true;
    final bool showLogo = widget.preset.showHeaderLogo ?? true;
    final bool showSignOff =
        widget.preset.showSignOffFooter ?? (_footerBlock?.visible ?? false);
    final List<PrintFooterItem> signOffItems =
        widget.preset.customFooterItems ??
        _footerBlock?.items ??
        PrintFooterPresets.standard3;

    return _buildCard(
      cardBg: cardBg,
      borderColor: borderColor,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          _buildSectionHeader(l10n.headerAndSignOffSection, brandBlue, theme),
          const SizedBox(height: 8),
          _buildFieldLabel(l10n.documentTitleLabel, theme),
          const SizedBox(height: 4),
          TextField(
            key: const ValueKey<String>('studio_title_input'),
            controller: _titleController,
            decoration: _softBlueInputDecoration(
              hintText: l10n.documentTitleHint,
              theme: theme,
              isDark: isDark,
            ),
            onChanged: (String text) {
              _lastDispatchedTitle = text;
              final bool empty = text.trim().isEmpty;
              widget.onPresetChanged(
                widget.preset.copyWith(
                  titleOverride: empty ? null : text,
                  clearTitleOverride: empty,
                ),
              );
            },
          ),
          const SizedBox(height: 8),
          _buildFieldLabel(l10n.companyNameLabel, theme),
          const SizedBox(height: 4),
          TextField(
            key: const ValueKey<String>('studio_company_input'),
            controller: _companyController,
            decoration: _softBlueInputDecoration(
              hintText: l10n.companyNameHint,
              theme: theme,
              isDark: isDark,
            ),
            onChanged: (String text) {
              _lastDispatchedCompany = text;
              final bool empty = text.trim().isEmpty;
              widget.onPresetChanged(
                widget.preset.copyWith(
                  companyNameOverride: empty ? null : text,
                  clearCompanyNameOverride: empty,
                ),
              );
            },
          ),
          const SizedBox(height: 4),
          _buildCompactSwitch(
            title: l10n.showCompanyName,
            value: showCompany,
            brandBlue: brandBlue,
            onChanged: (bool v) => widget.onPresetChanged(
              widget.preset.copyWith(showCompanyName: v),
            ),
          ),
          if (_hasDocumentLogo)
            _buildCompactSwitch(
              title: l10n.showHeaderLogo,
              value: showLogo,
              brandBlue: brandBlue,
              onChanged: (bool v) => widget.onPresetChanged(
                widget.preset.copyWith(showHeaderLogo: v),
              ),
            ),
          _buildCompactSwitch(
            title: l10n.showSignOffFooter,
            value: showSignOff,
            brandBlue: brandBlue,
            onChanged: (bool v) {
              if (v) {
                widget.onPresetChanged(
                  widget.preset.copyWith(
                    showSignOffFooter: true,
                    customFooterItems:
                        widget.preset.customFooterItems ??
                        _footerBlock?.items ??
                        PrintFooterPresets.standard3,
                  ),
                );
              } else {
                setState(() => _addingSignOff = false);
                widget.onPresetChanged(
                  widget.preset.copyWith(showSignOffFooter: false),
                );
              }
            },
          ),
          if (showSignOff) ...<Widget>[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: <Widget>[
                _buildChoiceChip(
                  label: l10n.signOffPreset3,
                  selected: _matchesFooterPreset(
                    signOffItems,
                    PrintFooterPresets.standard3,
                  ),
                  brandBlue: brandBlue,
                  isDark: isDark,
                  compact: true,
                  onSelected: () => widget.onPresetChanged(
                    widget.preset.copyWith(
                      showSignOffFooter: true,
                      customFooterItems: PrintFooterPresets.standard3,
                    ),
                  ),
                ),
                _buildChoiceChip(
                  label: l10n.signOffPreset4,
                  selected: _matchesFooterPreset(
                    signOffItems,
                    PrintFooterPresets.finance4,
                  ),
                  brandBlue: brandBlue,
                  isDark: isDark,
                  compact: true,
                  onSelected: () => widget.onPresetChanged(
                    widget.preset.copyWith(
                      showSignOffFooter: true,
                      customFooterItems: PrintFooterPresets.finance4,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: <Widget>[
                for (int i = 0; i < signOffItems.length; i++)
                  InputChip(
                    key: ValueKey<String>(
                      'sign_off_chip_${signOffItems[i].key}_$i',
                    ),
                    label: Text(
                      signOffItems[i].label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    visualDensity: VisualDensity.compact,
                    deleteIcon: const Icon(Icons.close, size: 14),
                    onDeleted: () {
                      final List<PrintFooterItem> next =
                          List<PrintFooterItem>.of(signOffItems)..removeAt(i);
                      if (next.isEmpty) {
                        widget.onPresetChanged(
                          widget.preset.copyWith(
                            showSignOffFooter: false,
                            clearCustomFooterItems: true,
                          ),
                        );
                      } else {
                        widget.onPresetChanged(
                          widget.preset.copyWith(
                            showSignOffFooter: true,
                            customFooterItems: _rebalanceFooterSpans(next),
                          ),
                        );
                      }
                    },
                  ),
              ],
            ),
            const SizedBox(height: 6),
            if (!_addingSignOff)
              OutlinedButton.icon(
                key: const ValueKey<String>('sign_off_add_btn'),
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                onPressed: () {
                  _newSignOffController.clear();
                  setState(() => _addingSignOff = true);
                },
                icon: const Icon(Icons.add, size: 15),
                label: Text(
                  l10n.addSignOffItem,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              )
            else
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  TextField(
                    key: const ValueKey<String>('sign_off_add_input'),
                    controller: _newSignOffController,
                    decoration: _softBlueInputDecoration(
                      hintText: l10n.signOffLabelHint,
                      theme: theme,
                      isDark: isDark,
                    ),
                    onSubmitted: (_) => _commitNewSignOffItem(signOffItems),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    alignment: WrapAlignment.end,
                    children: <Widget>[
                      TextButton(
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                        ),
                        onPressed: () => setState(() => _addingSignOff = false),
                        child: Text(l10n.actionCancel),
                      ),
                      FilledButton(
                        key: const ValueKey<String>('sign_off_confirm_btn'),
                        style: FilledButton.styleFrom(
                          backgroundColor: brandBlue,
                          visualDensity: VisualDensity.compact,
                        ),
                        onPressed: () => _commitNewSignOffItem(signOffItems),
                        child: Text(l10n.actionConfirm),
                      ),
                    ],
                  ),
                ],
              ),
          ],
        ],
      ),
    );
  }

  void _commitNewSignOffItem(List<PrintFooterItem> current) {
    final String label = _newSignOffController.text.trim();
    if (label.isEmpty) {
      setState(() => _addingSignOff = false);
      return;
    }
    final List<PrintFooterItem> next = <PrintFooterItem>[
      ...current,
      PrintFooterItem(
        key: 'sign_${current.length + 1}_${label.hashCode.abs()}',
        label: label,
        value: const PrintTextCell(''),
      ),
    ];
    setState(() {
      _addingSignOff = false;
      _newSignOffController.clear();
    });
    widget.onPresetChanged(
      widget.preset.copyWith(
        showSignOffFooter: true,
        customFooterItems: _rebalanceFooterSpans(next),
      ),
    );
  }

  List<PrintFooterItem> _rebalanceFooterSpans(List<PrintFooterItem> items) {
    if (items.isEmpty) return items;
    final int perSpan = (24 ~/ items.length).clamp(4, 24);
    return items
        .map((PrintFooterItem e) => e.copyWith(span: perSpan))
        .toList();
  }

  bool _matchesFooterPreset(
    List<PrintFooterItem> current,
    List<PrintFooterItem> target,
  ) {
    if (current.length != target.length) return false;
    for (int i = 0; i < current.length; i++) {
      if (current[i].label != target[i].label) return false;
    }
    return true;
  }

  InputDecoration _softBlueInputDecoration({
    required String hintText,
    required ThemeData theme,
    required bool isDark,
  }) {
    final Color borderCol = isDark
        ? theme.colorScheme.outlineVariant
        : const Color(0xFFDFE7F9);
    return InputDecoration(
      hintText: hintText,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      filled: true,
      fillColor: isDark
          ? theme.colorScheme.surfaceContainerHighest
          : const Color(0xFFF5F8FF),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: borderCol),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: borderCol),
      ),
    );
  }

  Widget _buildBlocksTab({
    required PrintStudioLocalizations l10n,
    required ThemeData theme,
    required bool isDark,
    required Color brandBlue,
    required Color cardBg,
    required Color borderColor,
  }) {
    final List<PrintBlockPreset> orderedBlocks = _resolvedBlockPresets();
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
      children: <Widget>[
        _buildCard(
          cardBg: cardBg,
          borderColor: borderColor,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              _buildSectionHeader(l10n.blocksSection, brandBlue, theme),
              const SizedBox(height: 8),
              ReorderableListView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                buildDefaultDragHandles: false,
                itemCount: orderedBlocks.length,
                onReorderItem: (int oldIndex, int newIndex) {
                  _reorderBlocks(orderedBlocks, oldIndex, newIndex);
                },
                itemBuilder: (BuildContext context, int index) {
                  final PrintBlockPreset bp = orderedBlocks[index];
                  final PrintBlock? docBlock = _findDocumentBlock(bp.id);
                  if (docBlock == null) {
                    return SizedBox.shrink(key: ValueKey<String>(bp.id));
                  }
                  return _buildBlockTile(
                    key: ValueKey<String>(bp.id),
                    index: index,
                    block: docBlock,
                    blockPreset: bp,
                    allPresets: orderedBlocks,
                    l10n: l10n,
                    brandBlue: brandBlue,
                    isDark: isDark,
                    theme: theme,
                  );
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCompactSwitch({
    required String title,
    required bool value,
    required Color brandBlue,
    required ValueChanged<bool> onChanged,
  }) {
    return SwitchListTile.adaptive(
      contentPadding: EdgeInsets.zero,
      dense: true,
      visualDensity: const VisualDensity(horizontal: 0, vertical: -2),
      title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      value: value,
      activeThumbColor: brandBlue,
      onChanged: onChanged,
    );
  }

  Widget _buildFieldLabel(String text, ThemeData theme) {
    return Text(
      text,
      style: theme.textTheme.labelMedium?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }

  Widget _buildEqualRow({required List<Widget> children}) {
    return Row(
      children: <Widget>[
        for (int i = 0; i < children.length; i++) ...<Widget>[
          if (i > 0) const SizedBox(width: 6),
          Expanded(child: children[i]),
        ],
      ],
    );
  }

  Widget _buildSegmentButton({
    required String label,
    required bool selected,
    required Color brandBlue,
    required bool isDark,
    required ThemeData theme,
    required VoidCallback onTap,
    IconData? icon,
  }) {
    final Color bg = selected
        ? brandBlue.withValues(alpha: isDark ? 0.24 : 0.12)
        : (isDark
            ? theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.4)
            : const Color(0xFFF7F9FE));
    final Color fg = selected
        ? (isDark ? const Color(0xFF93C5FD) : const Color(0xFF2468D8))
        : theme.colorScheme.onSurface;
    final Color border = selected
        ? brandBlue
        : (isDark ? Colors.white24 : const Color(0xFFDFE7F9));

    return Material(
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: border, width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              if (icon != null) ...<Widget>[
                Icon(icon, size: 14, color: fg),
                const SizedBox(width: 4),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: fg,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTogglePill({
    required String label,
    required bool selected,
    required Color brandBlue,
    required bool isDark,
    required ThemeData theme,
    required VoidCallback onTap,
  }) {
    final Color bg = selected
        ? brandBlue.withValues(alpha: isDark ? 0.24 : 0.12)
        : (isDark
            ? theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.4)
            : const Color(0xFFF7F9FE));
    final Color fg = selected
        ? (isDark ? const Color(0xFF93C5FD) : const Color(0xFF2468D8))
        : theme.colorScheme.onSurfaceVariant;
    final Color border = selected
        ? brandBlue
        : (isDark ? Colors.white24 : const Color(0xFFDFE7F9));

    return Material(
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: border, width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              if (selected) ...<Widget>[
                Icon(Icons.check, size: 13, color: fg),
                const SizedBox(width: 2),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: fg,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBlockTile({
    required Key key,
    required int index,
    required PrintBlock block,
    required PrintBlockPreset blockPreset,
    required List<PrintBlockPreset> allPresets,
    required PrintStudioLocalizations l10n,
    required Color brandBlue,
    required bool isDark,
    required ThemeData theme,
  }) {
    final bool expandable =
        block is PrintGridBlock ||
        block is PrintTableBlock ||
        block is PrintApprovalBlock;
    final bool isExpanded = _expandedBlockIds.contains(block.id);

    return Padding(
      key: key,
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: isDark
            ? theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.45)
            : const Color(0xFFF7F9FE),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(
            color: isDark
                ? theme.colorScheme.outlineVariant
                : const Color(0xFFEDF2FD),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                ReorderableDragStartListener(
                  index: index,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 8,
                    ),
                    child: Icon(
                      Icons.drag_indicator,
                      size: 18,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                Checkbox(
                  value: blockPreset.visible,
                  activeColor: brandBlue,
                  visualDensity: VisualDensity.compact,
                  onChanged: (bool? v) {
                    _replaceBlockPreset(
                      allPresets,
                      blockPreset.copyWith(visible: v ?? true),
                    );
                  },
                ),
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(6),
                    onTap: expandable
                        ? () {
                            setState(() {
                              if (isExpanded) {
                                _expandedBlockIds.remove(block.id);
                              } else {
                                _expandedBlockIds.add(block.id);
                              }
                            });
                          }
                        : null,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        block.displayName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                ),
                if (expandable)
                  IconButton(
                    key: ValueKey<String>('expand_block_${block.id}'),
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                      isExpanded ? Icons.expand_less : Icons.expand_more,
                      size: 20,
                    ),
                    onPressed: () {
                      setState(() {
                        if (isExpanded) {
                          _expandedBlockIds.remove(block.id);
                        } else {
                          _expandedBlockIds.add(block.id);
                        }
                      });
                    },
                  ),
              ],
            ),
            if (expandable && isExpanded)
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
                child: _buildBlockDetailEditor(
                  block: block,
                  blockPreset: blockPreset,
                  allPresets: allPresets,
                  l10n: l10n,
                  brandBlue: brandBlue,
                  isDark: isDark,
                  theme: theme,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildBlockDetailEditor({
    required PrintBlock block,
    required PrintBlockPreset blockPreset,
    required List<PrintBlockPreset> allPresets,
    required PrintStudioLocalizations l10n,
    required Color brandBlue,
    required bool isDark,
    required ThemeData theme,
  }) {
    if (block is PrintGridBlock) {
      // 严守 IO-02：仅列出 authorizedVisible 字段，并按 fieldOrder 稳定排序
      final List<PrintGridItem> authItems = _orderItemsByKeys(
        block.items.where((PrintGridItem item) => item.authorizedVisible).toList(),
        (PrintGridItem e) => e.key,
        blockPreset.fieldOrder,
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (authItems.isNotEmpty)
            Wrap(
              spacing: 4,
              runSpacing: 2,
              children: <Widget>[
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  onPressed: () {
                    _replaceBlockPreset(
                      allPresets,
                      blockPreset.copyWith(hiddenFields: const <String>{}),
                    );
                  },
                  child: Text(l10n.selectAllCols),
                ),
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  onPressed: () {
                    final Set<String> emptyFields = <String>{};
                    for (final PrintGridItem item in authItems) {
                      if (_isGridCellEmpty(item.value)) {
                        emptyFields.add(item.key);
                      }
                    }
                    _replaceBlockPreset(
                      allPresets,
                      blockPreset.copyWith(hiddenFields: emptyFields),
                    );
                  },
                  child: Text(l10n.selectNonEmptyCols),
                ),
              ],
            ),
          for (int i = 0; i < authItems.length; i++)
            _buildGridFieldEditorRow(
              block: block,
              item: authItems[i],
              index: i,
              orderedItems: authItems,
              blockPreset: blockPreset,
              allPresets: allPresets,
              l10n: l10n,
              brandBlue: brandBlue,
              isDark: isDark,
              theme: theme,
            ),
        ],
      );
    }

    if (block is PrintTableBlock) {
      final List<PrintTableColumn> authCols = _orderItemsByKeys(
        block.columns.where((PrintTableColumn c) => c.authorizedVisible).toList(),
        (PrintTableColumn c) => c.key,
        blockPreset.columnOrder,
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Wrap(
            spacing: 4,
            runSpacing: 2,
            children: <Widget>[
              TextButton(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                onPressed: () {
                  _replaceBlockPreset(
                    allPresets,
                    blockPreset.copyWith(hiddenColumns: const <String>{}),
                  );
                },
                child: Text(l10n.selectAllCols),
              ),
              if (block.rows.isNotEmpty)
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  onPressed: () {
                    final Set<String> emptyCols = <String>{};
                    for (final PrintTableColumn col in authCols) {
                      final bool hasData = block.rows.any((PrintTableRow r) {
                        final PrintCellValue? cell = r.cells[col.key];
                        return cell != null && !_isGridCellEmpty(cell);
                      });
                      if (!hasData) emptyCols.add(col.key);
                    }
                    _replaceBlockPreset(
                      allPresets,
                      blockPreset.copyWith(hiddenColumns: emptyCols),
                    );
                  },
                  child: Text(l10n.selectNonEmptyCols),
                ),
            ],
          ),
          for (int i = 0; i < authCols.length; i++)
            _buildTableColumnEditorRow(
              block: block,
              col: authCols[i],
              index: i,
              orderedCols: authCols,
              blockPreset: blockPreset,
              allPresets: allPresets,
              l10n: l10n,
              brandBlue: brandBlue,
              isDark: isDark,
              theme: theme,
            ),
        ],
      );
    }

    if (block is PrintApprovalBlock) {
      final List<String>? normOrder = blockPreset.columnOrder
          ?.map(PrintLayoutPreset.normalizeApprovalColumnKey)
          .toList();
      final Set<String> normHidden = blockPreset.hiddenColumns
          .map(PrintLayoutPreset.normalizeApprovalColumnKey)
          .toSet();
      final List<PrintApprovalColumn> orderedCols = _orderItemsByKeys(
        block.columns,
        (PrintApprovalColumn c) =>
            PrintLayoutPreset.normalizeApprovalColumnKey(c.key),
        normOrder,
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          for (int i = 0; i < orderedCols.length; i++)
            _buildApprovalColumnEditorRow(
              block: block,
              col: orderedCols[i],
              index: i,
              orderedCols: orderedCols,
              normHidden: normHidden,
              blockPreset: blockPreset,
              allPresets: allPresets,
              l10n: l10n,
              brandBlue: brandBlue,
              theme: theme,
            ),
        ],
      );
    }

    return const SizedBox.shrink();
  }

  Widget _buildGridFieldEditorRow({
    required PrintGridBlock block,
    required PrintGridItem item,
    required int index,
    required List<PrintGridItem> orderedItems,
    required PrintBlockPreset blockPreset,
    required List<PrintBlockPreset> allPresets,
    required PrintStudioLocalizations l10n,
    required Color brandBlue,
    required bool isDark,
    required ThemeData theme,
  }) {
    final bool visible = !blockPreset.hiddenFields.contains(item.key);
    final int? explicitSpan = blockPreset.fieldSpans[item.key];
    final String spanLabel = switch (explicitSpan) {
      null => l10n.spanAuto,
      <= 8 => l10n.spanOneThird,
      <= 12 => l10n.spanHalf,
      <= 16 => l10n.spanTwoThirds,
      _ => l10n.spanFull,
    };

    void moveField(int delta) {
      final int target = index + delta;
      if (target < 0 || target >= orderedItems.length) return;
      final List<String> keys =
          orderedItems.map((PrintGridItem e) => e.key).toList();
      final String moved = keys.removeAt(index);
      keys.insert(target, moved);
      _replaceBlockPreset(allPresets, blockPreset.copyWith(fieldOrder: keys));
    }

    void cycleSpan() {
      final int? nextSpan = switch (explicitSpan) {
        null => 8,
        <= 8 => 12,
        <= 12 => 16,
        <= 16 => 24,
        _ => null,
      };
      final Map<String, int> nextSpans = Map<String, int>.of(
        blockPreset.fieldSpans,
      );
      if (nextSpan == null) {
        nextSpans.remove(item.key);
      } else {
        nextSpans[item.key] = nextSpan;
      }
      _replaceBlockPreset(
        allPresets,
        blockPreset.copyWith(fieldSpans: nextSpans),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Checkbox(
                value: visible,
                activeColor: brandBlue,
                visualDensity: VisualDensity.compact,
                onChanged: (bool? checked) {
                  final Set<String> nextHidden = Set<String>.of(
                    blockPreset.hiddenFields,
                  );
                  if (checked == false) {
                    nextHidden.add(item.key);
                  } else {
                    nextHidden.remove(item.key);
                  }
                  _replaceBlockPreset(
                    allPresets,
                    blockPreset.copyWith(hiddenFields: nextHidden),
                  );
                },
              ),
              Expanded(
                child: Text(
                  item.label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall,
                ),
              ),
              _buildMoveIconButton(
                key: ValueKey<String>('field_up_${block.id}_${item.key}'),
                icon: Icons.arrow_upward,
                tooltip: l10n.moveUp,
                enabled: index > 0,
                theme: theme,
                onTap: () => moveField(-1),
              ),
              _buildMoveIconButton(
                key: ValueKey<String>('field_down_${block.id}_${item.key}'),
                icon: Icons.arrow_downward,
                tooltip: l10n.moveDown,
                enabled: index < orderedItems.length - 1,
                theme: theme,
                onTap: () => moveField(1),
              ),
            ],
          ),
          if (visible)
            Padding(
              padding: const EdgeInsets.only(left: 36, bottom: 2),
              child: _buildCyclePill(
                key: ValueKey<String>('field_span_${block.id}_${item.key}'),
                label: spanLabel,
                highlighted: explicitSpan != null,
                brandBlue: brandBlue,
                isDark: isDark,
                theme: theme,
                onTap: cycleSpan,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildTableColumnEditorRow({
    required PrintTableBlock block,
    required PrintTableColumn col,
    required int index,
    required List<PrintTableColumn> orderedCols,
    required PrintBlockPreset blockPreset,
    required List<PrintBlockPreset> allPresets,
    required PrintStudioLocalizations l10n,
    required Color brandBlue,
    required bool isDark,
    required ThemeData theme,
  }) {
    final bool visible = !blockPreset.hiddenColumns.contains(col.key);
    final double currentFlex =
        blockPreset.columnWidthFlex[col.key] ?? col.widthFlex;
    final String widthLabel = _formatWidthWeightLabel(currentFlex, l10n);

    void moveColumn(int delta) {
      final int target = index + delta;
      if (target < 0 || target >= orderedCols.length) return;
      final List<String> keys =
          orderedCols.map((PrintTableColumn c) => c.key).toList();
      final String moved = keys.removeAt(index);
      keys.insert(target, moved);
      _replaceBlockPreset(allPresets, blockPreset.copyWith(columnOrder: keys));
    }

    void cycleWidth() {
      final double nextFlex = _nextWidthWeight(currentFlex);
      final Map<String, double> nextWidths = Map<String, double>.of(
        blockPreset.columnWidthFlex,
      )..[col.key] = nextFlex;
      _replaceBlockPreset(
        allPresets,
        blockPreset.copyWith(columnWidthFlex: nextWidths),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Checkbox(
                value: visible,
                activeColor: brandBlue,
                visualDensity: VisualDensity.compact,
                onChanged: (bool? checked) {
                  final Set<String> nextHidden = Set<String>.of(
                    blockPreset.hiddenColumns,
                  );
                  if (checked == false) {
                    nextHidden.add(col.key);
                  } else {
                    nextHidden.remove(col.key);
                  }
                  _replaceBlockPreset(
                    allPresets,
                    blockPreset.copyWith(hiddenColumns: nextHidden),
                  );
                },
              ),
              Expanded(
                child: Text(
                  col.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall,
                ),
              ),
              _buildMoveIconButton(
                key: ValueKey<String>('col_up_${block.id}_${col.key}'),
                icon: Icons.arrow_upward,
                tooltip: l10n.moveUp,
                enabled: index > 0,
                theme: theme,
                onTap: () => moveColumn(-1),
              ),
              _buildMoveIconButton(
                key: ValueKey<String>('col_down_${block.id}_${col.key}'),
                icon: Icons.arrow_downward,
                tooltip: l10n.moveDown,
                enabled: index < orderedCols.length - 1,
                theme: theme,
                onTap: () => moveColumn(1),
              ),
            ],
          ),
          if (visible)
            Padding(
              padding: const EdgeInsets.only(left: 36, bottom: 2),
              child: _buildCyclePill(
                key: ValueKey<String>('col_width_${block.id}_${col.key}'),
                label: widthLabel,
                highlighted: (currentFlex - 1.0).abs() > 0.05,
                brandBlue: brandBlue,
                isDark: isDark,
                theme: theme,
                onTap: cycleWidth,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildApprovalColumnEditorRow({
    required PrintApprovalBlock block,
    required PrintApprovalColumn col,
    required int index,
    required List<PrintApprovalColumn> orderedCols,
    required Set<String> normHidden,
    required PrintBlockPreset blockPreset,
    required List<PrintBlockPreset> allPresets,
    required PrintStudioLocalizations l10n,
    required Color brandBlue,
    required ThemeData theme,
  }) {
    final String normKey = PrintLayoutPreset.normalizeApprovalColumnKey(col.key);
    final bool visible = !normHidden.contains(normKey);

    void moveColumn(int delta) {
      final int target = index + delta;
      if (target < 0 || target >= orderedCols.length) return;
      final List<String> keys = orderedCols
          .map(
            (PrintApprovalColumn c) =>
                PrintLayoutPreset.normalizeApprovalColumnKey(c.key),
          )
          .toList();
      final String moved = keys.removeAt(index);
      keys.insert(target, moved);
      _replaceBlockPreset(allPresets, blockPreset.copyWith(columnOrder: keys));
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Row(
        children: <Widget>[
          Checkbox(
            value: visible,
            activeColor: brandBlue,
            visualDensity: VisualDensity.compact,
            onChanged: (bool? checked) {
              final Set<String> nextHidden = Set<String>.of(normHidden);
              if (checked == false) {
                nextHidden.add(normKey);
              } else {
                nextHidden.remove(normKey);
              }
              _replaceBlockPreset(
                allPresets,
                blockPreset.copyWith(hiddenColumns: nextHidden),
              );
            },
          ),
          Expanded(
            child: Text(
              col.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall,
            ),
          ),
          _buildMoveIconButton(
            key: ValueKey<String>('approval_up_${block.id}_$normKey'),
            icon: Icons.arrow_upward,
            tooltip: l10n.moveUp,
            enabled: index > 0,
            theme: theme,
            onTap: () => moveColumn(-1),
          ),
          _buildMoveIconButton(
            key: ValueKey<String>('approval_down_${block.id}_$normKey'),
            icon: Icons.arrow_downward,
            tooltip: l10n.moveDown,
            enabled: index < orderedCols.length - 1,
            theme: theme,
            onTap: () => moveColumn(1),
          ),
        ],
      ),
    );
  }

  Widget _buildMoveIconButton({
    required Key key,
    required IconData icon,
    required String tooltip,
    required bool enabled,
    required ThemeData theme,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        key: key,
        borderRadius: BorderRadius.circular(6),
        onTap: enabled ? onTap : null,
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Icon(
            icon,
            size: 16,
            color: enabled
                ? theme.colorScheme.onSurfaceVariant
                : theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.28),
          ),
        ),
      ),
    );
  }

  Widget _buildCyclePill({
    required Key key,
    required String label,
    required bool highlighted,
    required Color brandBlue,
    required bool isDark,
    required ThemeData theme,
    required VoidCallback onTap,
  }) {
    final Color bg = highlighted
        ? brandBlue.withValues(alpha: isDark ? 0.24 : 0.12)
        : (isDark
            ? theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5)
            : Colors.white);
    final Color fg = highlighted
        ? (isDark ? const Color(0xFF93C5FD) : const Color(0xFF2468D8))
        : theme.colorScheme.onSurfaceVariant;
    final Color border = highlighted
        ? brandBlue
        : (isDark ? Colors.white24 : const Color(0xFFDFE7F9));

    return Material(
      key: key,
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(6),
        side: BorderSide(color: border, width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: fg,
                    fontWeight: highlighted ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ),
              const SizedBox(width: 3),
              Icon(Icons.unfold_more, size: 12, color: fg),
            ],
          ),
        ),
      ),
    );
  }

  String _formatWidthWeightLabel(double flex, PrintStudioLocalizations l10n) {
    if (flex <= 0.85) return l10n.widthNarrow;
    if (flex <= 1.2) return l10n.widthNormal;
    if (flex <= 1.7) return l10n.widthWide;
    return l10n.widthExtraWide;
  }

  double _nextWidthWeight(double current) {
    if (current <= 0.85) return 1.0;
    if (current <= 1.2) return 1.4;
    if (current <= 1.7) return 2.0;
    return 0.7;
  }

  bool _isGridCellEmpty(PrintCellValue cell) {
    switch (cell) {
      case PrintImageCell():
        return cell.images.isEmpty;
      case PrintSignatureCell():
        return (cell.image == null || !cell.image!.hasSource) &&
            (cell.signerName == null || cell.signerName!.trim().isEmpty);
      case PrintBarcodeCell():
        return cell.spec.data.trim().isEmpty;
      case PrintAttachmentListCell():
        return cell.items.isEmpty;
      case PrintTextCell():
      case PrintNumberCell():
      case PrintRichSpanCell():
        return cell.plainText.trim().isEmpty;
    }
  }

  List<T> _orderItemsByKeys<T>(
    List<T> items,
    String Function(T item) keyOf,
    List<String>? desiredOrder,
  ) {
    if (desiredOrder == null || desiredOrder.isEmpty) {
      return List<T>.of(items);
    }
    final Map<String, int> rank = <String, int>{
      for (int i = 0; i < desiredOrder.length; i++) desiredOrder[i]: i,
    };
    final List<({T item, int order, int idx})> indexed =
        <({T item, int order, int idx})>[
          for (int i = 0; i < items.length; i++)
            (item: items[i], order: rank[keyOf(items[i])] ?? (10000 + i), idx: i),
        ];
    indexed.sort((a, b) {
      final int cmp = a.order.compareTo(b.order);
      return cmp != 0 ? cmp : a.idx.compareTo(b.idx);
    });
    return indexed.map((e) => e.item).toList();
  }

  List<PrintBlockPreset> _resolvedBlockPresets() {
    final Map<String, PrintBlockPreset> existing = <String, PrintBlockPreset>{
      for (final PrintBlockPreset bp in widget.preset.blocks) bp.id: bp,
    };
    final List<PrintBlockPreset> list = <PrintBlockPreset>[];
    for (int i = 0; i < widget.document.blocks.length; i++) {
      final PrintBlock b = widget.document.blocks[i];
      PrintBlockPreset? matched = existing[b.id];
      if (matched == null && b is PrintGridBlock) {
        final PrintBlockPreset? mainFallback = existing['main_grid'];
        if (mainFallback != null) {
          matched = mainFallback.copyWith(id: b.id, order: i);
        }
      } else if (matched == null && b is PrintTableBlock) {
        final String stripped =
            b.id.startsWith('table_') ? b.id.substring(6) : 'table_${b.id}';
        final PrintBlockPreset? alt = existing[stripped];
        if (alt != null) {
          matched = alt.copyWith(id: b.id);
        }
      }
      list.add(
        matched ?? PrintBlockPreset(id: b.id, visible: b.visible, order: i),
      );
    }
    list.sort((a, b) => (a.order ?? 999).compareTo(b.order ?? 999));
    return list;
  }

  PrintBlock? _findDocumentBlock(String id) {
    for (final PrintBlock b in widget.document.blocks) {
      if (b.id == id) return b;
    }
    return null;
  }

  void _reorderBlocks(
    List<PrintBlockPreset> current,
    int oldIndex,
    int newIndex,
  ) {
    final List<PrintBlockPreset> mutable = List<PrintBlockPreset>.of(current);
    final PrintBlockPreset moved = mutable.removeAt(oldIndex);
    mutable.insert(newIndex.clamp(0, mutable.length), moved);

    final List<PrintBlockPreset> updated = <PrintBlockPreset>[
      for (int i = 0; i < mutable.length; i++) mutable[i].copyWith(order: i),
    ];
    widget.onPresetChanged(widget.preset.copyWith(blocks: updated));
  }

  void _replaceBlockPreset(
    List<PrintBlockPreset> current,
    PrintBlockPreset updatedItem,
  ) {
    final List<PrintBlockPreset> updated = current
        .map(
          (PrintBlockPreset item) =>
              item.id == updatedItem.id ? updatedItem : item,
        )
        .toList();
    widget.onPresetChanged(widget.preset.copyWith(blocks: updated));
  }

  void _updateMainGridColumns(int cols) {
    final List<PrintBlockPreset> nextBlocks = widget.preset.blocks.map((
      PrintBlockPreset bp,
    ) {
      if (bp.fieldSpans.isEmpty) return bp;
      if (cols == 1) {
        return bp.copyWith(fieldSpans: const <String, int>{});
      }
      final Map<String, int> keptFull = <String, int>{
        for (final MapEntry<String, int> e in bp.fieldSpans.entries)
          if (e.value >= 24) e.key: 24,
      };
      return bp.copyWith(fieldSpans: keptFull);
    }).toList();
    widget.onPresetChanged(
      widget.preset.copyWith(mainGridColumns: cols, blocks: nextBlocks),
    );
  }

  void _updateBorders(PrintBorderRegions nextBorders) {
    final List<PrintBlockPreset> nextBlocks = widget.preset.blocks.map((
      PrintBlockPreset bp,
    ) {
      final PrintBlock? src = _findDocumentBlock(bp.id);
      bool? regionBorder;
      if (src is PrintGridBlock) regionBorder = nextBorders.main;
      if (src is PrintTableBlock) regionBorder = nextBorders.table;
      if (src is PrintApprovalBlock) regionBorder = nextBorders.approval;
      if (src is PrintFooterBlock) regionBorder = nextBorders.footer;
      return bp.copyWith(showBorder: regionBorder);
    }).toList();
    widget.onPresetChanged(
      widget.preset.copyWith(borderRegions: nextBorders, blocks: nextBlocks),
    );
  }

  Widget _buildCard({
    required Color cardBg,
    required Color borderColor,
    required Widget child,
  }) {
    return Material(
      color: cardBg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: borderColor, width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(11),
        child: child,
      ),
    );
  }

  Widget _buildSectionHeader(String title, Color brandBlue, ThemeData theme) {
    return Row(
      children: <Widget>[
        Container(
          width: 3,
          height: 14,
          decoration: BoxDecoration(
            color: brandBlue,
            borderRadius: BorderRadius.circular(1.5),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            title,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildChoiceChip({
    required String label,
    required bool selected,
    required Color brandBlue,
    required bool isDark,
    required VoidCallback onSelected,
    bool compact = false,
  }) {
    return ChoiceChip(
      label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      selected: selected,
      visualDensity: compact ? VisualDensity.compact : VisualDensity.standard,
      selectedColor: brandBlue.withValues(alpha: isDark ? 0.28 : 0.14),
      side: BorderSide(
        color: selected
            ? brandBlue
            : (isDark ? Colors.white24 : const Color(0xFFDFE7F9)),
      ),
      onSelected: (_) => onSelected(),
    );
  }
}
