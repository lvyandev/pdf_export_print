part of 'layout_config_panel.dart';

extension _LayoutConfigPanelBlocksTab on _LayoutConfigPanelState {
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
                            _mutate(() {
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
                      _mutate(() {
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
        block.items
            .where((PrintGridItem item) => item.authorizedVisible)
            .toList(),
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
        block.columns
            .where((PrintTableColumn c) => c.authorizedVisible)
            .toList(),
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
      final List<String> keys = orderedItems
          .map((PrintGridItem e) => e.key)
          .toList();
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
      final List<String> keys = orderedCols
          .map((PrintTableColumn c) => c.key)
          .toList();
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
}
