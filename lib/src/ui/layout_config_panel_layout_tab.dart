part of 'layout_config_panel.dart';

extension _LayoutConfigPanelLayoutTab on _LayoutConfigPanelState {
  static const double _offsetStepMm = 0.5;
  static const double _minOffsetMm = -50.0;
  static const double _maxOffsetMm = 50.0;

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
    final int currentMainCols = (widget.preset.mainGridColumns ?? 2).clamp(
      1,
      3,
    );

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

        // 2. 纸张与版式（等宽分组控件 + 套打毫米偏移微调）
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
                    selected:
                        widget.preset.tableOverflowMode ==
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
                    selected:
                        widget.preset.tableOverflowMode ==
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
              const SizedBox(height: 10),
              _buildOffsetSection(
                currentSetup: currentSetup,
                l10n: l10n,
                brandBlue: brandBlue,
                isDark: isDark,
                theme: theme,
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
                  focusNode: _watermarkFocusNode,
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

  Widget _buildOffsetSection({
    required PrintPageSetup currentSetup,
    required PrintStudioLocalizations l10n,
    required Color brandBlue,
    required bool isDark,
    required ThemeData theme,
  }) {
    final bool hasOffset =
        currentSetup.offsetXMm != 0.0 || currentSetup.offsetYMm != 0.0;

    double snapOffset(double raw) {
      final double clamped = raw.clamp(_minOffsetMm, _maxOffsetMm);
      return (clamped * 2).round() / 2.0;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(child: _buildFieldLabel(l10n.printOffsetLabel, theme)),
            if (hasOffset)
              TextButton(
                key: const ValueKey<String>('offset_reset_btn'),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: () => widget.onPresetChanged(
                  widget.preset.copyWith(
                    pageSetup: currentSetup.copyWith(
                      offsetXMm: 0.0,
                      offsetYMm: 0.0,
                    ),
                  ),
                ),
                child: Text(l10n.offsetReset),
              ),
          ],
        ),
        const SizedBox(height: 5),
        _buildOffsetStepperRow(
          axisKeyPrefix: 'offset_x',
          label: l10n.offsetXLabel,
          valueMm: currentSetup.offsetXMm,
          brandBlue: brandBlue,
          isDark: isDark,
          theme: theme,
          onChanged: (double next) => widget.onPresetChanged(
            widget.preset.copyWith(
              pageSetup: currentSetup.copyWith(offsetXMm: snapOffset(next)),
            ),
          ),
        ),
        const SizedBox(height: 5),
        _buildOffsetStepperRow(
          axisKeyPrefix: 'offset_y',
          label: l10n.offsetYLabel,
          valueMm: currentSetup.offsetYMm,
          brandBlue: brandBlue,
          isDark: isDark,
          theme: theme,
          onChanged: (double next) => widget.onPresetChanged(
            widget.preset.copyWith(
              pageSetup: currentSetup.copyWith(offsetYMm: snapOffset(next)),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildOffsetStepperRow({
    required String axisKeyPrefix,
    required String label,
    required double valueMm,
    required Color brandBlue,
    required bool isDark,
    required ThemeData theme,
    required ValueChanged<double> onChanged,
  }) {
    final bool nonZero = valueMm.abs() >= 0.05;
    final String formatted = _formatOffsetMm(valueMm);
    final Color boxBg = isDark
        ? theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.45)
        : const Color(0xFFF7F9FE);
    final Color boxBorder = nonZero
        ? brandBlue.withValues(alpha: isDark ? 0.65 : 0.45)
        : (isDark ? Colors.white24 : const Color(0xFFDFE7F9));

    Widget stepBtn({
      required Key key,
      required IconData icon,
      required bool enabled,
      required VoidCallback onTap,
    }) {
      return Material(
        color: isDark ? theme.colorScheme.surfaceContainerLow : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(6),
          side: BorderSide(
            color: isDark ? Colors.white24 : const Color(0xFFDFE7F9),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: key,
          onTap: enabled ? onTap : null,
          child: Padding(
            padding: const EdgeInsets.all(5),
            child: Icon(
              icon,
              size: 14,
              color: enabled
                  ? (isDark ? const Color(0xFF93C5FD) : const Color(0xFF2468D8))
                  : theme.disabledColor,
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: boxBg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: boxBorder),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(width: 6),
          stepBtn(
            key: ValueKey<String>('${axisKeyPrefix}_dec'),
            icon: Icons.remove,
            enabled: valueMm > _minOffsetMm,
            onTap: () => onChanged(valueMm - _offsetStepMm),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              formatted,
              key: ValueKey<String>('${axisKeyPrefix}_value'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: nonZero ? FontWeight.w600 : FontWeight.w500,
                color: nonZero
                    ? (isDark
                          ? const Color(0xFF93C5FD)
                          : const Color(0xFF2468D8))
                    : theme.colorScheme.onSurface,
              ),
            ),
          ),
          stepBtn(
            key: ValueKey<String>('${axisKeyPrefix}_inc'),
            icon: Icons.add,
            enabled: valueMm < _maxOffsetMm,
            onTap: () => onChanged(valueMm + _offsetStepMm),
          ),
        ],
      ),
    );
  }

  String _formatOffsetMm(double valueMm) {
    final double rounded = (valueMm * 2).round() / 2.0;
    if (rounded.abs() < 0.05) return '0';
    final String sign = rounded > 0 ? '+' : '';
    final String numStr = rounded == rounded.truncateToDouble()
        ? rounded.toInt().toString()
        : rounded.toStringAsFixed(1);
    return '$sign$numStr';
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
            focusNode: _titleFocusNode,
            decoration: _softBlueInputDecoration(
              hintText: l10n.documentTitleHint,
              theme: theme,
              isDark: isDark,
            ),
            onChanged: (String text) {
              final bool empty = text.trim().isEmpty;
              _titleExplicitlyCleared = empty;
              _lastDispatchedTitle = text;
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
            focusNode: _companyFocusNode,
            decoration: _softBlueInputDecoration(
              hintText: l10n.companyNameHint,
              theme: theme,
              isDark: isDark,
            ),
            onChanged: (String text) {
              final bool empty = text.trim().isEmpty;
              _companyExplicitlyCleared = empty;
              _lastDispatchedCompany = text;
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
                _mutate(() => _addingSignOff = false);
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
                  _mutate(() => _addingSignOff = true);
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
                        onPressed: () => _mutate(() => _addingSignOff = false),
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
      _mutate(() => _addingSignOff = false);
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
    _mutate(() {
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
}
