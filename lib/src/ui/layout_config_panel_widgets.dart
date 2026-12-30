part of 'layout_config_panel.dart';

extension _LayoutConfigPanelWidgets on _LayoutConfigPanelState {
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
