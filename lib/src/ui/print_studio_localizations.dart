import 'package:flutter/widgets.dart';

/// 自定义文案热覆盖回调（用于接入宿主 App 多语种词库）。
typedef PrintStudioTextOverride = String? Function(String key, String fallback);

/// 打印预览工作台双语（中/英）本地化文案表。
class PrintStudioLocalizations {
  const PrintStudioLocalizations({
    required this.isEnglish,
    this.overrideResolver,
  });

  const PrintStudioLocalizations.zh({this.overrideResolver}) : isEnglish = false;

  const PrintStudioLocalizations.en({this.overrideResolver}) : isEnglish = true;

  factory PrintStudioLocalizations.of(
    BuildContext context, {
    PrintStudioTextOverride? overrideResolver,
  }) {
    final Locale? locale = Localizations.maybeLocaleOf(context);
    final bool isEn = locale?.languageCode.toLowerCase() == 'en';
    return PrintStudioLocalizations(
      isEnglish: isEn,
      overrideResolver: overrideResolver,
    );
  }

  final bool isEnglish;
  final PrintStudioTextOverride? overrideResolver;

  String _t(String key, String zh, String en) {
    final String fallback = isEnglish ? en : zh;
    final String? custom = overrideResolver?.call(key, fallback);
    return (custom != null && custom.isNotEmpty) ? custom : fallback;
  }

  String get studioTitle => _t('studioTitle', '打印预览与排版', 'Print Studio');
  String get configTitle => _t('configTitle', '排版配置', 'Layout Settings');
  String get tabLayout => _t('tabLayout', '排版设置', 'Layout');
  String get tabBlocks => _t('tabBlocks', '区块与字段', 'Blocks & Fields');
  String get collapseConfig => _t('collapseConfig', '收起配置', 'Hide Panel');
  String get expandConfig => _t('expandConfig', '展开配置', 'Show Panel');
  String get actionExportPdf => _t('actionExportPdf', '导出 PDF', 'Export PDF');
  String get themeSection => _t('themeSection', '单据主题', 'Document Theme');
  String get themeErpGrid => _t('themeErpGrid', 'ERP 网格', 'ERP Grid');
  String get themeCleanDetail => _t('themeCleanDetail', '清爽详情', 'Clean Detail');
  String get themeOfficialDoc => _t('themeOfficialDoc', '公文红头', 'Official Doc');
  String get themeMinimal => _t('themeMinimal', '商务极简', 'Minimal');

  String get pageSection => _t('pageSection', '纸张与字号', 'Paper & Font');
  String get paperLabel => _t('paperLabel', '纸张', 'Paper');
  String get orientationLabel => _t('orientationLabel', '方向', 'Orientation');
  String get portrait => _t('portrait', '纵向', 'Portrait');
  String get landscape => _t('landscape', '横向', 'Landscape');
  String get fontScaleLabel => _t('fontScaleLabel', '字号', 'Font Size');
  String get fontCompact => _t('fontCompact', '紧凑', 'Compact');
  String get fontStandard => _t('fontStandard', '标准', 'Standard');
  String get fontComfortable => _t('fontComfortable', '舒适', 'Large');

  String get mainColumnsLabel => _t('mainColumnsLabel', '主表列数', 'Form Columns');
  String get oneColumn => _t('oneColumn', '1 列', '1 Col');
  String get twoColumns => _t('twoColumns', '2 列', '2 Cols');
  String get threeColumns => _t('threeColumns', '3 列', '3 Cols');

  String get wideTableModeLabel =>
      _t('wideTableModeLabel', '宽明细表', 'Wide Tables');
  String get tableModeAutoFit =>
      _t('tableModeAutoFit', '单表自适应', 'Single Table');
  String get tableModeSplitBands =>
      _t('tableModeSplitBands', '超宽分带', 'Split Bands');

  String get previewAllRows => _t('previewAllRows', '预览全部', 'Preview All');
  String get previewSampledRows => _t('previewSampledRows', '抽样预览', 'Fast Preview');
  String get quickLandscape => _t('quickLandscape', '切横向', 'Landscape');
  String get quickHideEmpty => _t('quickHideEmpty', '隐藏空列', 'Hide Empty');

  String get borderSection => _t('borderSection', '分区域边框', 'Borders');
  String get borderMain => _t('borderMain', '主表', 'Main');
  String get borderTable => _t('borderTable', '明细', 'Tables');
  String get borderApproval => _t('borderApproval', '审批', 'Approval');
  String get borderFooter => _t('borderFooter', '页脚', 'Footer');

  String get chromeSection => _t('chromeSection', '显示与水印', 'Display & Watermark');
  String get showPageNumbers => _t('showPageNumbers', '显示页码', 'Page Numbers');
  String get hideEmptyFields =>
      _t('hideEmptyFields', '隐藏主表空字段', 'Hide Empty Fields');
  String get hideEmptyColumns =>
      _t('hideEmptyColumns', '隐藏明细空列', 'Hide Empty Columns');
  String get autoTableSummary =>
      _t('autoTableSummary', '明细自动合计', 'Auto Table Summary');
  String get showHeaderBarcode =>
      _t('showHeaderBarcode', '显示单据二维码', 'Header QR Code');
  String get showWatermark => _t('showWatermark', '平铺水印', 'Watermark');
  String get selectAllCols => _t('selectAllCols', '全选', 'All');
  String get selectNonEmptyCols => _t('selectNonEmptyCols', '仅非空', 'Non-Empty');
  String get watermarkHint =>
      _t('watermarkHint', '输入水印文案（支持 {userName}）', 'Watermark text');

  String get blocksSection =>
      _t('blocksSection', '区块与字段（可拖拽排序）', 'Blocks & Fields');
  String get spanOneThird => _t('spanOneThird', '1/3', '1/3');
  String get spanHalf => _t('spanHalf', '1/2', '1/2');
  String get spanTwoThirds => _t('spanTwoThirds', '2/3', '2/3');
  String get spanFull => _t('spanFull', '整行', 'Full');

  String get actionConfig => _t('actionConfig', '配置', 'Config');
  String get actionPrint => _t('actionPrint', '打印', 'Print');
  String get actionShare => _t('actionShare', '导出', 'Export');
  String get actionReset => _t('actionReset', '恢复默认', 'Reset');
  String get actionClose => _t('actionClose', '完成', 'Done');

  String get previousDoc => _t('previousDoc', '上一份', 'Prev');
  String get nextDoc => _t('nextDoc', '下一份', 'Next');
  String get partialFailureTitle =>
      _t('partialFailureTitle', '部分单据生成失败', 'Partial Batch Failure');
  String get allFailureTitle =>
      _t('allFailureTitle', '批量单据生成失败', 'Batch Generation Failed');
  String get buildingPreview =>
      _t('buildingPreview', '正在生成矢量 PDF 预览...', 'Rendering vector PDF...');
  String get previewError =>
      _t('previewError', 'PDF 预览生成失败', 'Failed to render PDF');
}
