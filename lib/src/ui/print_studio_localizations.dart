import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// 自定义文案热覆盖回调（旧版按 key+fallback 覆写，保持向后兼容）。
typedef PrintStudioTextOverride = String? Function(String key, String fallback);

/// 宿主 App 多语种桥接回调（与 `junny_core` 的 `JunnyLocalizationOverrideResolver` 签名 100% 一致，零包耦合）。
typedef PrintStudioLocaleOverrideResolver =
    String? Function(Locale locale, String key);

/// 打印预览工作台双语（中/英）本地化文案表。
class PrintStudioLocalizations {
  const PrintStudioLocalizations({
    required this.isEnglish,
    Locale? locale,
    this.overrideResolver,
    this.localeOverrideResolver,
  }) : locale = locale ?? (isEnglish ? const Locale('en') : const Locale('zh'));

  const PrintStudioLocalizations.zh({
    this.overrideResolver,
    this.localeOverrideResolver,
  }) : isEnglish = false,
       locale = const Locale('zh');

  const PrintStudioLocalizations.en({
    this.overrideResolver,
    this.localeOverrideResolver,
  }) : isEnglish = true,
       locale = const Locale('en');

  /// 优先从 [Localizations] 树获取已挂载的 [PrintStudioLocalizationsDelegate] 实例，
  /// 未注册时自动按当前 [Locale] 回退构造。
  factory PrintStudioLocalizations.of(
    BuildContext context, {
    PrintStudioTextOverride? overrideResolver,
    PrintStudioLocaleOverrideResolver? localeOverrideResolver,
  }) {
    if (overrideResolver == null && localeOverrideResolver == null) {
      final PrintStudioLocalizations? inherited =
          Localizations.of<PrintStudioLocalizations>(
            context,
            PrintStudioLocalizations,
          );
      if (inherited != null) {
        return inherited;
      }
    }
    final Locale? resolvedLocale = Localizations.maybeLocaleOf(context);
    final bool isEn = resolvedLocale?.languageCode.toLowerCase() == 'en';
    return PrintStudioLocalizations(
      isEnglish: isEn,
      locale: resolvedLocale,
      overrideResolver: overrideResolver,
      localeOverrideResolver: localeOverrideResolver,
    );
  }

  /// 标准本地化委托工厂（可直接注册至 `MaterialApp.localizationsDelegates` 或桥接至 `JunnyLocalizationBridge`）。
  static const PrintStudioLocalizationsDelegate delegate =
      PrintStudioLocalizationsDelegate();

  final bool isEnglish;
  final Locale locale;
  final PrintStudioTextOverride? overrideResolver;
  final PrintStudioLocaleOverrideResolver? localeOverrideResolver;

  String _t(String key, String zh, String en) {
    final String? byLocale = localeOverrideResolver?.call(locale, key);
    if (byLocale != null && byLocale.isNotEmpty) {
      return byLocale;
    }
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

  // 模板切换
  String get templateSection => _t('templateSection', '打印模板', 'Print Template');
  String get templateSmartDefault =>
      _t('templateSmartDefault', '智能默认', 'Smart Default');
  String get templateLoading =>
      _t('templateLoading', '正在加载模板...', 'Loading template...');

  // 单据主题
  String get themeSection => _t('themeSection', '单据主题', 'Document Theme');
  String get themeErpGrid => _t('themeErpGrid', 'ERP 网格', 'ERP Grid');
  String get themeCleanDetail => _t('themeCleanDetail', '清爽详情', 'Clean Detail');
  String get themeOfficialDoc => _t('themeOfficialDoc', '公文红头', 'Official Doc');
  String get themeMinimal => _t('themeMinimal', '商务极简', 'Minimal');

  // 抬头与签字栏
  String get headerAndSignOffSection =>
      _t('headerAndSignOffSection', '抬头与签字栏', 'Header & Sign-Off');
  String get documentTitleLabel =>
      _t('documentTitleLabel', '单据标题', 'Document Title');
  String get documentTitleHint =>
      _t('documentTitleHint', '输入自定义单据标题', 'Custom document title');
  String get companyNameLabel =>
      _t('companyNameLabel', '公司抬头', 'Company Header');
  String get companyNameHint =>
      _t('companyNameHint', '输入公司名称', 'Company name');
  String get showCompanyName =>
      _t('showCompanyName', '显示公司抬头', 'Show Company Header');
  String get showHeaderLogo =>
      _t('showHeaderLogo', '显示企业 Logo', 'Show Company Logo');
  String get showSignOffFooter =>
      _t('showSignOffFooter', '底部纸质签字栏', 'Paper Sign-Off Footer');
  String get signOffPreset3 =>
      _t('signOffPreset3', '3 栏：制单/复核/审批', '3-Col: Maker/Review/Approve');
  String get signOffPreset4 =>
      _t('signOffPreset4', '4 栏：制单/审核/财务/批准', '4-Col: Maker/Audit/Fin/Approve');
  String get addSignOffItem =>
      _t('addSignOffItem', '添加签字位', 'Add Sign-Off');
  String get signOffLabelHint =>
      _t('signOffLabelHint', '输入签字位名称（如：项目经理）', 'Sign-off label (e.g. PM)');
  String get actionConfirm => _t('actionConfirm', '确定', 'Confirm');
  String get actionCancel => _t('actionCancel', '取消', 'Cancel');

  // 纸张与字号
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

  // 套打毫米偏移微调
  String get printOffsetLabel =>
      _t('printOffsetLabel', '套打偏移 (mm)', 'Print Offset (mm)');
  String get offsetXLabel => _t('offsetXLabel', '水平 X', 'Offset X');
  String get offsetYLabel => _t('offsetYLabel', '垂直 Y', 'Offset Y');
  String get offsetReset => _t('offsetReset', '归零', 'Zero');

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
  String get defaultWatermarkText => _t(
    'defaultWatermarkText',
    '内部单据 · 严禁外传',
    'INTERNAL · DO NOT DISTRIBUTE',
  );

  // 预览提示横幅（大表抽样 / 宽表建议）
  String largeTableSampledBanner(int sampledRows, int totalRows) => _t(
    'largeTableSampledBanner',
    '明细共 {total} 行，实时预览已抽样前 {sampled} 行；打印/导出将输出完整 {total} 行',
    'Showing first {sampled} of {total} rows for fast preview; Print/Export outputs all {total} rows.',
  )
      .replaceAll('{sampled}', '$sampledRows')
      .replaceAll('{total}', '$totalRows');

  String largeTableAllRowsBanner(int totalRows) => _t(
    'largeTableAllRowsBanner',
    '当前正在预览全部 {total} 行明细',
    'Previewing all {total} rows.',
  ).replaceAll('{total}', '$totalRows');

  String wideTableHintBanner(int colCount) => _t(
    'wideTableHintBanner',
    '明细共 {cols} 列，建议隐藏空列或切换横向打印',
    'Wide table ({cols} cols): try Hide Empty or Landscape.',
  ).replaceAll('{cols}', '$colCount');

  // 区块与字段精细排版
  String get blocksSection =>
      _t('blocksSection', '区块与字段（可拖拽排序）', 'Blocks & Fields');
  String get spanAuto => _t('spanAuto', '自动', 'Auto');
  String get spanOneThird => _t('spanOneThird', '1/3', '1/3');
  String get spanHalf => _t('spanHalf', '1/2', '1/2');
  String get spanTwoThirds => _t('spanTwoThirds', '2/3', '2/3');
  String get spanFull => _t('spanFull', '整行', 'Full');
  String get widthNarrow => _t('widthNarrow', '窄 0.7×', '0.7×');
  String get widthNormal => _t('widthNormal', '标准 1.0×', '1.0×');
  String get widthWide => _t('widthWide', '宽 1.4×', '1.4×');
  String get widthExtraWide => _t('widthExtraWide', '特宽 2.0×', '2.0×');
  String get moveUp => _t('moveUp', '上移', 'Move Up');
  String get moveDown => _t('moveDown', '下移', 'Move Down');

  // 底部操作与提示
  String get actionConfig => _t('actionConfig', '配置', 'Config');
  String get actionPrint => _t('actionPrint', '打印', 'Print');
  String get actionShare => _t('actionShare', '导出', 'Export');
  String printAllMerged(int count) => _t(
    'printAllMerged',
    '打印全部 {count} 份（合并 PDF）',
    'Print All {count} (Merged PDF)',
  ).replaceAll('{count}', '$count');
  String get printCurrentOnly =>
      _t('printCurrentOnly', '仅打印当前单据', 'Print Current Only');
  String exportAllMerged(int count) => _t(
    'exportAllMerged',
    '导出全部 {count} 份（合并 PDF）',
    'Export All {count} (Merged PDF)',
  ).replaceAll('{count}', '$count');
  String get exportCurrentOnly =>
      _t('exportCurrentOnly', '仅导出当前单据', 'Export Current Only');
  String batchDocumentTitle(String firstTitle, int count) => _t(
    'batchDocumentTitle',
    '{title}等{count}份',
    '{title} ({count} docs)',
  )
      .replaceAll('{title}', firstTitle)
      .replaceAll('{count}', '$count');
  String batchPartialTip(int succeeded, int failed) => _t(
    'batchPartialTip',
    '批量生成部分成功：成功 {succeeded} 份，失败 {failed} 份',
    'Batch partially succeeded: {succeeded} succeeded, {failed} failed',
  )
      .replaceAll('{succeeded}', '$succeeded')
      .replaceAll('{failed}', '$failed');
  String batchFailedTip(int succeeded, int failed) => _t(
    'batchFailedTip',
    '批量生成失败：成功 {succeeded} 份，失败 {failed} 份',
    'Batch generation failed: {succeeded} succeeded, {failed} failed',
  )
      .replaceAll('{succeeded}', '$succeeded')
      .replaceAll('{failed}', '$failed');
  String actionErrorTip(Object error) => _t(
    'actionErrorTip',
    '操作失败：{error}',
    'Operation failed: {error}',
  ).replaceAll('{error}', '$error');
  String get actionReset => _t('actionReset', '恢复默认', 'Reset');
  String get actionSave => _t('actionSave', '保存配置', 'Save Config');
  String get savedSuccessTip => _t('savedSuccessTip', '配置已保存', 'Configuration saved');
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

/// 标准 Flutter [LocalizationsDelegate]，支持通过 [overrideResolver] 零耦合接入 `JunnyLocalizationBridge`。
class PrintStudioLocalizationsDelegate
    extends LocalizationsDelegate<PrintStudioLocalizations> {
  const PrintStudioLocalizationsDelegate({this.overrideResolver});

  final PrintStudioLocaleOverrideResolver? overrideResolver;

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<PrintStudioLocalizations> load(Locale locale) {
    return SynchronousFuture<PrintStudioLocalizations>(
      PrintStudioLocalizations(
        isEnglish: locale.languageCode.toLowerCase() == 'en',
        locale: locale,
        localeOverrideResolver: overrideResolver,
      ),
    );
  }

  @override
  bool shouldReload(covariant PrintStudioLocalizationsDelegate old) =>
      old.overrideResolver != overrideResolver;
}
