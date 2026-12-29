import 'package:flutter/material.dart';

import '../ir/print_document.dart';
import 'print_studio_localizations.dart';

/// 批量多单据翻页条与部分失败明细提示横幅（严格免疫 IO-05）。
class BatchDocumentPager extends StatelessWidget {
  const BatchDocumentPager({
    super.key,
    required this.currentIndex,
    required this.totalCount,
    required this.currentTitle,
    required this.onIndexChanged,
    this.batchResult,
    this.localizations,
  });

  final int currentIndex;
  final int totalCount;
  final String currentTitle;
  final ValueChanged<int> onIndexChanged;
  final BatchPrintResult? batchResult;
  final PrintStudioLocalizations? localizations;

  @override
  Widget build(BuildContext context) {
    final PrintStudioLocalizations l10n =
        localizations ?? PrintStudioLocalizations.of(context);
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final BatchPrintResult? result = batchResult;
    final bool showFailureBanner =
        result != null && (result.isPartial || result.isFailed);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (totalCount > 1)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: colors.surfaceContainerLow,
              border: Border(
                bottom: BorderSide(color: colors.outlineVariant, width: 1),
              ),
            ),
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: l10n.previousDoc,
                      icon: const Icon(Icons.chevron_left),
                      onPressed: currentIndex > 0
                          ? () => onIndexChanged(currentIndex - 1)
                          : null,
                    ),
                    Text(
                      '${currentIndex + 1} / $totalCount',
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: l10n.nextDoc,
                      icon: const Icon(Icons.chevron_right),
                      onPressed: currentIndex < totalCount - 1
                          ? () => onIndexChanged(currentIndex + 1)
                          : null,
                    ),
                  ],
                ),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 220),
                  child: Text(
                    currentTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (showFailureBanner)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            color: result.isFailed
                ? colors.errorContainer
                : colors.tertiaryContainer,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Icon(
                  result.isFailed
                      ? Icons.error_outline
                      : Icons.warning_amber_rounded,
                  size: 18,
                  color: result.isFailed
                      ? colors.onErrorContainer
                      : colors.onTertiaryContainer,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        '${result.isFailed ? l10n.allFailureTitle : l10n.partialFailureTitle} '
                        '(${result.succeededIds.length}/${result.totalCount})',
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: result.isFailed
                              ? colors.onErrorContainer
                              : colors.onTertiaryContainer,
                        ),
                      ),
                      for (final BatchPrintItemFailure item in result.failures)
                        Text(
                          '• ${item.title} (${item.documentId}): ${item.error}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: result.isFailed
                                ? colors.onErrorContainer
                                : colors.onTertiaryContainer,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
