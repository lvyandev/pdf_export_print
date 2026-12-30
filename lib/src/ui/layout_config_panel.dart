import 'package:flutter/material.dart';

import '../ir/print_block.dart';
import '../ir/print_cell.dart';
import '../ir/print_document.dart';
import '../ir/print_page_chrome.dart';
import '../ir/print_page_setup.dart';
import '../templates/print_layout_preset.dart';
import '../theme/print_theme.dart';
import 'print_studio_localizations.dart';

part 'layout_config_panel_blocks_tab.dart';
part 'layout_config_panel_layout_tab.dart';
part 'layout_config_panel_widgets.dart';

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
  late final FocusNode _titleFocusNode;
  late final FocusNode _companyFocusNode;
  late final FocusNode _watermarkFocusNode;
  final Set<String> _expandedBlockIds = <String>{};
  int _activeTab = 0; // 0 = 排版设置, 1 = 区块与字段
  bool _addingSignOff = false;

  String? _lastDispatchedTitle;
  String? _lastDispatchedCompany;
  String? _lastDispatchedWatermark;
  bool _titleExplicitlyCleared = false;
  bool _companyExplicitlyCleared = false;

  void _mutate(VoidCallback fn) {
    setState(fn);
  }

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
    _titleFocusNode = FocusNode();
    _companyFocusNode = FocusNode();
    _watermarkFocusNode = FocusNode();
  }

  @override
  void didUpdateWidget(covariant LayoutConfigPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    final bool externalResetOrSwitch =
        oldWidget.preset.id != widget.preset.id ||
        oldWidget.document.id != widget.document.id ||
        oldWidget.selectedPresetId != widget.selectedPresetId;

    if (externalResetOrSwitch) {
      _titleExplicitlyCleared = false;
      _companyExplicitlyCleared = false;
      _lastDispatchedTitle = null;
      _lastDispatchedCompany = null;
      _lastDispatchedWatermark = null;
    }

    // 标题输入框同步：结合 FocusNode.hasFocus 与显式清空态，允许清空重写且响应模板切换/重置
    final String nextTitle = _resolvedTitleText(widget.preset);
    final bool hasNewExternalTitleOverride =
        widget.preset.titleOverride != null &&
        widget.preset.titleOverride != _lastDispatchedTitle;
    if (externalResetOrSwitch || hasNewExternalTitleOverride) {
      _titleExplicitlyCleared = false;
      if (_titleController.text != nextTitle) {
        _titleController.text = nextTitle;
      }
      _lastDispatchedTitle = nextTitle;
    } else if (!_titleFocusNode.hasFocus &&
        !_titleExplicitlyCleared &&
        nextTitle != _titleController.text &&
        nextTitle != _lastDispatchedTitle) {
      _titleController.text = nextTitle;
      _lastDispatchedTitle = nextTitle;
    }

    // 公司抬头输入框同步
    final String nextCompany = _resolvedCompanyText(widget.preset);
    final bool hasNewExternalCompanyOverride =
        widget.preset.companyNameOverride != null &&
        widget.preset.companyNameOverride != _lastDispatchedCompany;
    if (externalResetOrSwitch || hasNewExternalCompanyOverride) {
      _companyExplicitlyCleared = false;
      if (_companyController.text != nextCompany) {
        _companyController.text = nextCompany;
      }
      _lastDispatchedCompany = nextCompany;
    } else if (!_companyFocusNode.hasFocus &&
        !_companyExplicitlyCleared &&
        nextCompany != _companyController.text &&
        nextCompany != _lastDispatchedCompany) {
      _companyController.text = nextCompany;
      _lastDispatchedCompany = nextCompany;
    }

    // 水印输入框同步
    final String nextWatermark = _resolvedWatermarkText(widget.preset);
    if (externalResetOrSwitch ||
        (!_watermarkFocusNode.hasFocus &&
            nextWatermark != _watermarkController.text &&
            nextWatermark != _lastDispatchedWatermark)) {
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
    _titleFocusNode.dispose();
    _companyFocusNode.dispose();
    _watermarkFocusNode.dispose();
    super.dispose();
  }

  void _handleResetPressed() {
    _titleExplicitlyCleared = false;
    _companyExplicitlyCleared = false;
    _lastDispatchedTitle = null;
    _lastDispatchedCompany = null;
    _lastDispatchedWatermark = null;
    _titleFocusNode.unfocus();
    _companyFocusNode.unfocus();
    _watermarkFocusNode.unfocus();
    widget.onReset();

    final String defaultTitle = _headerBlock?.title ?? widget.document.title;
    final String defaultCompany = _headerBlock?.companyName ?? '';
    final String defaultWatermark =
        widget.document.chrome.watermark?.text ?? '';
    if (_titleController.text != defaultTitle) {
      _titleController.text = defaultTitle;
    }
    if (_companyController.text != defaultCompany) {
      _companyController.text = defaultCompany;
    }
    if (_watermarkController.text != defaultWatermark) {
      _watermarkController.text = defaultWatermark;
    }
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
      onPressed: widget.isSaving ? null : _handleResetPressed,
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
          onTap: () => _mutate(() => _activeTab = idx),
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
}
