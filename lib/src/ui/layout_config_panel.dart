import 'package:flutter/material.dart';

import '../ir/print_block.dart';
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
    this.localizations,
  });

  final PrintDocument document;
  final PrintLayoutPreset preset;
  final ValueChanged<PrintLayoutPreset> onPresetChanged;
  final VoidCallback onReset;
  final PrintStudioLocalizations? localizations;

  @override
  State<LayoutConfigPanel> createState() => _LayoutConfigPanelState();
}

class _LayoutConfigPanelState extends State<LayoutConfigPanel> {
  late final TextEditingController _watermarkController;
  final Set<String> _expandedBlockIds = <String>{};

  @override
  void initState() {
    super.initState();
    _watermarkController = TextEditingController(
      text: widget.preset.watermark?.text ??
          widget.document.chrome.watermark?.text ??
          '',
    );
  }

  @override
  void didUpdateWidget(covariant LayoutConfigPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    final String nextText = widget.preset.watermark?.text ?? '';
    if (nextText != _watermarkController.text &&
        !_watermarkController.selection.isValid) {
      _watermarkController.text = nextText;
    }
  }

  @override
  void dispose() {
    _watermarkController.dispose();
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

    final List<PrintBlockPreset> orderedBlocks = _resolvedBlockPresets();

    return ListView(
      padding: const EdgeInsets.all(12),
      children: <Widget>[
        _buildCard(
          cardBg: cardBg,
          borderColor: borderColor,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              _buildSectionHeader(l10n.themeSection, brandBlue, theme),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  _buildChoiceChip(
                    label: l10n.themeErpGrid,
                    selected: currentTheme == PrintThemePreset.erpGrid,
                    brandBlue: brandBlue,
                    isDark: isDark,
                    onSelected: () => widget.onPresetChanged(
                      widget.preset.copyWith(
                        themePreset: PrintThemePreset.erpGrid,
                      ),
                    ),
                  ),
                  _buildChoiceChip(
                    label: l10n.themeCleanDetail,
                    selected: currentTheme == PrintThemePreset.cleanDetail,
                    brandBlue: brandBlue,
                    isDark: isDark,
                    onSelected: () => widget.onPresetChanged(
                      widget.preset.copyWith(
                        themePreset: PrintThemePreset.cleanDetail,
                      ),
                    ),
                  ),
                  _buildChoiceChip(
                    label: l10n.themeOfficialDoc,
                    selected: currentTheme == PrintThemePreset.officialDoc,
                    brandBlue: brandBlue,
                    isDark: isDark,
                    onSelected: () => widget.onPresetChanged(
                      widget.preset.copyWith(
                        themePreset: PrintThemePreset.officialDoc,
                      ),
                    ),
                  ),
                  _buildChoiceChip(
                    label: l10n.themeMinimal,
                    selected: currentTheme == PrintThemePreset.minimal,
                    brandBlue: brandBlue,
                    isDark: isDark,
                    onSelected: () => widget.onPresetChanged(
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
        const SizedBox(height: 10),
        _buildCard(
          cardBg: cardBg,
          borderColor: borderColor,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              _buildSectionHeader(l10n.pageSection, brandBlue, theme),
              const SizedBox(height: 10),
              Text(l10n.paperLabel, style: theme.textTheme.labelMedium),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <PrintPaperPreset>[
                  PrintPaperPreset.a4,
                  PrintPaperPreset.a5,
                  PrintPaperPreset.a3,
                  PrintPaperPreset.b5,
                ].map((PrintPaperPreset paper) {
                  return _buildChoiceChip(
                    label: paper.name.toUpperCase(),
                    selected: currentSetup.preset == paper,
                    brandBlue: brandBlue,
                    isDark: isDark,
                    onSelected: () => widget.onPresetChanged(
                      widget.preset.copyWith(
                        pageSetup: currentSetup.copyWith(preset: paper),
                      ),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 10),
              Text(l10n.orientationLabel, style: theme.textTheme.labelMedium),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  _buildChoiceChip(
                    label: l10n.portrait,
                    icon: Icons.stay_current_portrait,
                    selected:
                        currentSetup.orientation == PrintOrientation.portrait,
                    brandBlue: brandBlue,
                    isDark: isDark,
                    onSelected: () => widget.onPresetChanged(
                      widget.preset.copyWith(
                        pageSetup: currentSetup.copyWith(
                          orientation: PrintOrientation.portrait,
                        ),
                      ),
                    ),
                  ),
                  _buildChoiceChip(
                    label: l10n.landscape,
                    icon: Icons.stay_current_landscape,
                    selected:
                        currentSetup.orientation == PrintOrientation.landscape,
                    brandBlue: brandBlue,
                    isDark: isDark,
                    onSelected: () => widget.onPresetChanged(
                      widget.preset.copyWith(
                        pageSetup: currentSetup.copyWith(
                          orientation: PrintOrientation.landscape,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(l10n.fontScaleLabel, style: theme.textTheme.labelMedium),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  _buildChoiceChip(
                    label: l10n.fontCompact,
                    selected: currentSetup.fontScale == PrintFontScale.compact,
                    brandBlue: brandBlue,
                    isDark: isDark,
                    onSelected: () => widget.onPresetChanged(
                      widget.preset.copyWith(
                        pageSetup: currentSetup.copyWith(
                          fontScale: PrintFontScale.compact,
                        ),
                      ),
                    ),
                  ),
                  _buildChoiceChip(
                    label: l10n.fontStandard,
                    selected: currentSetup.fontScale == PrintFontScale.standard,
                    brandBlue: brandBlue,
                    isDark: isDark,
                    onSelected: () => widget.onPresetChanged(
                      widget.preset.copyWith(
                        pageSetup: currentSetup.copyWith(
                          fontScale: PrintFontScale.standard,
                        ),
                      ),
                    ),
                  ),
                  _buildChoiceChip(
                    label: l10n.fontComfortable,
                    selected:
                        currentSetup.fontScale == PrintFontScale.comfortable,
                    brandBlue: brandBlue,
                    isDark: isDark,
                    onSelected: () => widget.onPresetChanged(
                      widget.preset.copyWith(
                        pageSetup: currentSetup.copyWith(
                          fontScale: PrintFontScale.comfortable,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(l10n.mainColumnsLabel, style: theme.textTheme.labelMedium),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <(int, String)>[
                  (1, l10n.oneColumn),
                  (2, l10n.twoColumns),
                  (3, l10n.threeColumns),
                ].map(((int, String) opt) {
                  final int currentCols = widget.preset.mainGridColumns ?? 2;
                  return _buildChoiceChip(
                    label: opt.$2,
                    selected: currentCols == opt.$1,
                    brandBlue: brandBlue,
                    isDark: isDark,
                    onSelected: () => _updateMainGridColumns(opt.$1),
                  );
                }).toList(),
              ),
              const SizedBox(height: 10),
              Text(l10n.wideTableModeLabel, style: theme.textTheme.labelMedium),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  _buildChoiceChip(
                    label: l10n.tableModeAutoFit,
                    selected: widget.preset.tableOverflowMode ==
                        PrintTableOverflowMode.autoFit,
                    brandBlue: brandBlue,
                    isDark: isDark,
                    onSelected: () => widget.onPresetChanged(
                      widget.preset.copyWith(
                        tableOverflowMode: PrintTableOverflowMode.autoFit,
                      ),
                    ),
                  ),
                  _buildChoiceChip(
                    label: l10n.tableModeSplitBands,
                    selected: widget.preset.tableOverflowMode ==
                        PrintTableOverflowMode.splitBands,
                    brandBlue: brandBlue,
                    isDark: isDark,
                    onSelected: () => widget.onPresetChanged(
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
        const SizedBox(height: 10),
        _buildCard(
          cardBg: cardBg,
          borderColor: borderColor,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              _buildSectionHeader(l10n.borderSection, brandBlue, theme),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  _buildFilterChip(
                    label: l10n.borderMain,
                    selected: currentBorders.main,
                    brandBlue: brandBlue,
                    isDark: isDark,
                    onChanged: (bool v) => _updateBorders(
                      currentBorders.copyWith(main: v),
                    ),
                  ),
                  _buildFilterChip(
                    label: l10n.borderTable,
                    selected: currentBorders.table,
                    brandBlue: brandBlue,
                    isDark: isDark,
                    onChanged: (bool v) => _updateBorders(
                      currentBorders.copyWith(table: v),
                    ),
                  ),
                  _buildFilterChip(
                    label: l10n.borderApproval,
                    selected: currentBorders.approval,
                    brandBlue: brandBlue,
                    isDark: isDark,
                    onChanged: (bool v) => _updateBorders(
                      currentBorders.copyWith(approval: v),
                    ),
                  ),
                  _buildFilterChip(
                    label: l10n.borderFooter,
                    selected: currentBorders.footer,
                    brandBlue: brandBlue,
                    isDark: isDark,
                    onChanged: (bool v) => _updateBorders(
                      currentBorders.copyWith(footer: v),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        _buildCard(
          cardBg: cardBg,
          borderColor: borderColor,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              _buildSectionHeader(l10n.chromeSection, brandBlue, theme),
              const SizedBox(height: 6),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(l10n.showPageNumbers),
                value: showPageNumbers,
                activeThumbColor: brandBlue,
                onChanged: (bool v) => widget.onPresetChanged(
                  widget.preset.copyWith(showPageNumbers: v),
                ),
              ),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(l10n.hideEmptyColumns),
                value: widget.preset.hideEmptyColumns,
                activeThumbColor: brandBlue,
                onChanged: (bool v) => widget.onPresetChanged(
                  widget.preset.copyWith(hideEmptyColumns: v),
                ),
              ),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(l10n.showWatermark),
                value: currentWatermark.enabled,
                activeThumbColor: brandBlue,
                onChanged: (bool v) {
                  final String text = _watermarkController.text.trim().isEmpty
                      ? '内部单据 · 严禁外传'
                      : _watermarkController.text.trim();
                  if (_watermarkController.text.trim().isEmpty && v) {
                    _watermarkController.text = text;
                  }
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
                  decoration: InputDecoration(
                    hintText: l10n.watermarkHint,
                    isDense: true,
                    filled: true,
                    fillColor: isDark
                        ? theme.colorScheme.surfaceContainerHighest
                        : const Color(0xFFF5F8FF),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(
                        color: isDark
                            ? theme.colorScheme.outlineVariant
                            : const Color(0xFFDFE7F9),
                      ),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(
                        color: isDark
                            ? theme.colorScheme.outlineVariant
                            : const Color(0xFFDFE7F9),
                      ),
                    ),
                  ),
                  onChanged: (String text) {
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
        const SizedBox(height: 10),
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
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: widget.onReset,
            icon: const Icon(Icons.restart_alt, size: 18),
            label: Text(
              l10n.actionReset,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
      ],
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
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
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
                  child: Text(
                    block.displayName,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                if (expandable)
                  IconButton(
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
      final List<PrintGridItem> authItems = block.items
          .where((PrintGridItem item) => item.authorizedVisible)
          .toList();
      return Column(
        children: authItems.map((PrintGridItem item) {
          final bool visible = !blockPreset.hiddenFields.contains(item.key);
          final int colsMode = (widget.preset.mainGridColumns ?? 2).clamp(1, 3);
          final int effectiveDefaultSpan = colsMode == 1
              ? 24
              : (item.span >= 24 ? 24 : (24 ~/ colsMode));
          final int span =
              blockPreset.fieldSpans[item.key] ?? effectiveDefaultSpan;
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
                  ],
                ),
                if (visible)
                  Padding(
                    padding: const EdgeInsets.only(left: 32, bottom: 4),
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: <(int, String)>[
                        (8, l10n.spanOneThird),
                        (12, l10n.spanHalf),
                        (16, l10n.spanTwoThirds),
                        (24, l10n.spanFull),
                      ].map(((int, String) option) {
                        final bool selected = span == option.$1;
                        return _buildChoiceChip(
                          label: option.$2,
                          selected: selected,
                          brandBlue: brandBlue,
                          isDark: isDark,
                          compact: true,
                          onSelected: () {
                            final Map<String, int> nextSpans =
                                Map<String, int>.of(blockPreset.fieldSpans)
                                  ..[item.key] = option.$1;
                            _replaceBlockPreset(
                              allPresets,
                              blockPreset.copyWith(fieldSpans: nextSpans),
                            );
                          },
                        );
                      }).toList(),
                    ),
                  ),
              ],
            ),
          );
        }).toList(),
      );
    }

    if (block is PrintTableBlock) {
      final List<PrintTableColumn> authCols = block.columns
          .where((PrintTableColumn c) => c.authorizedVisible)
          .toList();
      return Wrap(
        spacing: 6,
        runSpacing: 6,
        children: authCols.map((PrintTableColumn col) {
          final bool visible = !blockPreset.hiddenColumns.contains(col.key);
          return _buildFilterChip(
            label: col.title,
            selected: visible,
            brandBlue: brandBlue,
            isDark: isDark,
            onChanged: (bool checked) {
              final Set<String> nextHidden = Set<String>.of(
                blockPreset.hiddenColumns,
              );
              if (!checked) {
                nextHidden.add(col.key);
              } else {
                nextHidden.remove(col.key);
              }
              _replaceBlockPreset(
                allPresets,
                blockPreset.copyWith(hiddenColumns: nextHidden),
              );
            },
          );
        }).toList(),
      );
    }

    if (block is PrintApprovalBlock) {
      return Wrap(
        spacing: 6,
        runSpacing: 6,
        children: block.columns.map((PrintApprovalColumn col) {
          final bool visible = !blockPreset.hiddenColumns.contains(col.key);
          return _buildFilterChip(
            label: col.title,
            selected: visible,
            brandBlue: brandBlue,
            isDark: isDark,
            onChanged: (bool checked) {
              final Set<String> nextHidden = Set<String>.of(
                blockPreset.hiddenColumns,
              );
              if (!checked) {
                nextHidden.add(col.key);
              } else {
                nextHidden.remove(col.key);
              }
              _replaceBlockPreset(
                allPresets,
                blockPreset.copyWith(hiddenColumns: nextHidden),
              );
            },
          );
        }).toList(),
      );
    }

    return const SizedBox.shrink();
  }

  List<PrintBlockPreset> _resolvedBlockPresets() {
    final Map<String, PrintBlockPreset> existing = <String, PrintBlockPreset>{
      for (final PrintBlockPreset bp in widget.preset.blocks) bp.id: bp,
    };
    final List<PrintBlockPreset> list = <PrintBlockPreset>[];
    for (int i = 0; i < widget.document.blocks.length; i++) {
      final PrintBlock b = widget.document.blocks[i];
      list.add(
        existing[b.id] ??
            PrintBlockPreset(id: b.id, visible: b.visible, order: i),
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
        .map((PrintBlockPreset item) => item.id == updatedItem.id ? updatedItem : item)
        .toList();
    widget.onPresetChanged(widget.preset.copyWith(blocks: updated));
  }

  void _updateMainGridColumns(int cols) {
    // 切换主表全局列数（1/2/3 列）时，清除旧的单字段非整行 span 覆盖，
    // 保留 2/3 列下用户手动固定为整行（24）的长文本字段；切 1 列时全量合并整行。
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
    // 清除单块 showBorder 覆盖以便区域边框立即生效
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
        padding: const EdgeInsets.all(12),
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
    IconData? icon,
    bool compact = false,
  }) {
    return ChoiceChip(
      label: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (icon != null) ...<Widget>[
            Icon(icon, size: 14),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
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

  Widget _buildFilterChip({
    required String label,
    required bool selected,
    required Color brandBlue,
    required bool isDark,
    required ValueChanged<bool> onChanged,
  }) {
    return FilterChip(
      label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      selected: selected,
      selectedColor: brandBlue.withValues(alpha: isDark ? 0.28 : 0.14),
      checkmarkColor: brandBlue,
      side: BorderSide(
        color: selected
            ? brandBlue
            : (isDark ? Colors.white24 : const Color(0xFFDFE7F9)),
      ),
      onSelected: onChanged,
    );
  }
}
