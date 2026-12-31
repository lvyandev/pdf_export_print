# Changelog

## [1.5.1] - 2026-12-31

### 🐛 修复长文本小表/主表/页脚触发 `PdfException: Widget won't fit into the page` 崩溃
- **先测高再决定是否整块防拆页（`PrintBlockRenderers`）**：
  - 将 `PrintBlockRenderers.renderBlocks` 移入 `pw.MultiPage.build(pageCtx)` 回调内执行，使排版阶段直接复用已加载字体的真实 `pw.Context` 测高；
  - `_renderGrid`（`<= 6` 行）、`_renderTableBand`（`<= 5` 行，含委托渲染的 `PrintApprovalBlock`）与 `_renderFooter` 不再仅凭行数盲目锁死 `_KeepTogether` / `allowPageSplit: false`，当实测高度超过单页安全阈值（`min(availH - 84, availH * 0.78)`）时自动降级为可跨页排版（子表自动将标题纳入 `repeat` 表头带）。
- **超高单行纯文本安全跨页续行（`SpanGridRenderer`）**：
  - 新增 `SpanGridRenderer.measureWidgetHeight` 与 `_splitOversizedRowBands`，当单行非表头单元格（如数千字备注/审批意见）实测高度超出扣除重复表头后的可用页高时，按 Unicode Rune 边界（绝不撕裂 Emoji 代理对，优先在换行符或中文标点断段）将长 `PrintTextCell` 拆为多段续行，彻底杜绝 `pw.Table` 零进展 `PdfTooBigPageException` 或死循环。
- **动态页数上限覆盖长文本（`PdfDocumentEngine`）**：
  - `_estimateRequiredMaxPages` 递归统计 `PrintTableBlock` / `PrintGridBlock` / `PrintApprovalBlock` / `PrintFooterBlock` / `PrintParagraphBlock` / `PrintSpanGridBlock` / `PrintRichHtmlBlock` 的文本字符总数，避免少量行但超长文本单据触碰默认 `maxPages` 上限。
- **同步修正 `PdfDocumentEngine` 内置 `creator` 元数据版本号为 `pdf_export_print 1.5.1`**。

## [1.5.0] - 2026-12-30

### 🔒 安全红线、防炸弹 DoS 与全链路鲁棒性加固
- **HTML 注入/SSRF 与跨域鉴权头泄露阻断**：`{systemPrinter}`/`{systemPrintTime}` 迁至 DOM 文本求值阶段单趟解析转义；图片 URL 清洗控制字符并用 `Uri.resolve` 规范相对路径；`PdfImageLoader` 新增 `allowedHeaderOrigins`、`headerProvider(Uri)` 与纯 Dart 私网/回环守卫 `allowPrivateNetworkHosts`，关闭自动重定向改为手动 5 跳跟踪并在跨域跳转严格剥离 `Authorization`/`Cookie` 等敏感头，日志脱敏查询串与凭据。
- **无界递归 DoS、单坏图降级与 PNG 64 位乘法溢出修复**：HTML 编译器/网格渲染/块渲染全链路补齐 `maxNestingDepth = 32` 上限，将子表/嵌套表探测改为显式迭代栈并消除 `SpanGridRenderer` 深层嵌套 $2^D$ 布局退化；`PdfImageLoader` 预检 `Content-Type` 与图像魔数并在 `buildImageWidget` 捕获解码异常安全降级为占位组件；`adaptWhiteTransparentLogoForPaper` 修复 IHDR `ihdrWidth * ihdrHeight` 64 位溢出漏洞。
- **批量性能、UI 稳定性与模块化架构**：`buildBatch` 复用批次级 Logo 适配与 `pw.ImageProvider` 缓存避免重复编解码与重复 XObject 膨胀并支持阈值 Isolate 构建；`prefetch` 直返预取字节防 LRU 淘汰丢图、负缓存增设 30s TTL 与 500 上限；`PdfFontRegistry`/`PrintThemeData` 新增 `fontFallback` 与缺失主字体诊断保护；修复 `LayoutConfigPanel` 清空标题/公司名被回填、`PrintPreviewStudio` 抽屉关闭后 `sheetSetState` 崩溃及销毁前丢失防抖保存；平衡括号扫描替换 `([^)]*)` 正则；面板补齐 `offsetXMm`/`offsetYMm` 套打偏移步进控件；将 `layout_config_panel.dart` 与 `html_template_compiler.dart` 拆为模块化 `part` 文件并新增 `tool/check_architecture_boundary.dart`。

## [1.4.0] - 2026-12-30

### 🚀 批量合并打印/导出闭环 + 全端纯 Dart Logo 纸面适配 + HTML 编译器加固与套打偏移校准
- **批量多单据工作台真正支持打印/导出全部合并 PDF（`PrintPreviewStudio` + `PdfDocumentEngine.buildBatch`）**：
  - `PrintPreviewStudio`、`showPrintPreviewStudio` 与 `showBatchPrintPreviewStudio` 新增可选 `onPrintBatch` / `onShareBatch` 回调（100% 向后兼容 `onPrint` / `onShare`）；
  - 批量多单模式下顶栏/底栏「打印」「导出 PDF」提供清晰双选项：「打印/导出全部 N 份（合并 PDF）」（首选）与「仅打印/导出当前单据」；合并结果若发生部分/全部失败严格遵循 IO-05 弹出成功与失败单据数提示，宿主仅传 `onPrint`/`onShare` 时自动传入合并字节与汇总文档对象不静默丢失；
  - `didUpdateWidget` 在 `batchDocuments` 缩小时安全钳制 `_currentDocIndex`；打印/导出全链路补齐 `try / catch` 错误 `SnackBar` 反馈；
  - `PdfDocumentEngine.buildBatch` 升级为「乐观快路径单次 `merged.save()` + 异常自动精准降级逐单 `probe.save()` 隔离」，正常批次构建耗时与内存减半且严格保持 IO-05 语义。
- **零 `dart:ui` 纯 Dart `PdfRasterBase` 透明反白 Logo 全端纸面适配**：
  - 彻底移除 `pdf_document_engine.dart` 对 `dart:ui` 的依赖，改用 `package:pdf` 自带纯 Dart `PdfRasterBase` + PNG IHDR 尺寸防炸弹检查重写 `adaptWhiteTransparentLogoForPaper`；
  - 同时支持 `PrintImageSource.url` 与 `PrintImageSource.bytes` 内存字节来源，在 Web CanvasKit / Web Wasm / Native / 后台 Isolate 全端 100% 稳定将透明反白 Logo 重染为深墨色 `#1E293B`。
- **HTML 模板编译器安全净化、深层嵌套表、超高图防崩溃、套打偏移校准与 l10n 全收归**：
  - `HtmlTemplateCompiler` 跳过 `<script>`/`<style>`/`<head>`/`<meta>`/`<link>`/`<title>`/`<noscript>`/`<template>`/`<iframe>`/`<object>`/`<embed>` 非正文标签，图片 `src` 显式阻断 `javascript:`/`vbscript:`/`file:` 等危险协议，并升级深层嵌套表检测（`querySelector('table') != null`）支持 `<td><div><table>...</table></div></td>`；
  - `PrintRenderContext` 按纸张可用高度钳制图片、签名与条码最大渲染高度，杜绝超高图触发 `TooManyPagesException`；
  - `PrintPageSetup` 向后兼容新增 `offsetXMm` / `offsetYMm` 毫米套打偏移（完整支持 `toJson`/`fromJson`/`copyWith`/`==`/`hashCode`），在页面排版边距中精确生效；
  - 大表抽样横幅、宽表建议横幅、默认水印文案及新增批量操作菜单与提示文案全部收归 `PrintStudioLocalizations`（双语 + 支持 `overrideResolver`）。

## [1.3.1] - 2026-12-30

### ✨ 真实业务服逐像素审图捕获的 3 项体验与打印纸面细节打磨
- **反白透明企业 Logo 自动纸面适配**：`PdfDocumentEngine` 自动检测透明背景的纯白/极浅色 PNG 抬头徽标（如深色侧栏反白租户 Logo，透明像素占比 ≥ 18% 且平均亮度 ≥ 235），在保留完整抗锯齿 Alpha 通道前提下转为清晰深墨色（`#1E293B`），杜绝白纸 PDF 上企业 Logo 隐身；普通彩色/深色 Logo 原样输出零改动；
- **区块标题点按即展开字段/列编辑器**：`LayoutConfigPanel` Tab 1 点击区块名称直接展开或收起字段/列精细编辑器，仅点击复选框切换区块显隐，杜绝误隐藏区块；
- **纸质签字栏手写留白高度优化**：`PrintFooterBlock` 含留白纸质签字槽位时自动加高行内垂直留白（`10pt`），打印后更便于纸面手写签字。

## [1.3.0] - 2026-12-30

### 🚀 企业级打印底座全面升级（真实 `web_framework` 协议对齐 + 字段/列级精细工作台 + 模板记忆 + Native Isolate 防掉帧）
- **彻底对齐真实 `web_framework` 协议（`WebFrameworkTemplateCodec`）**：
  - 彻底分离 `printMainList`（表头 `companyFullName`/`title`/`logoShow` 与 `approvalRecord` 开关项）与 `masterDataList`（主表字段，缺失时安全回退解析 `printMainList` 非表头项保持向后兼容）；
  - 全面兼容 `columnCode`/`prop`/`code`/`key`/`field`、子表 `valueCode`/`id`/`tableCode`/`key` 与 `tableList`/`columns`/`columnList`、`sorts`/`sort`/`order` 稳定升序排序、`printing.borderList` 的 `'01'`..`'04'`/`'main'`..`'footer'` 编码，以及审批列双向别名（`autograph <-> signature`、`assigneeName <-> approver`、`executeDate <-> time`、`approval <-> action`、`comment <-> opinion`）；
  - 支持读取主表/页脚 `width` 栅格宽、`labelWidth` 标签列宽占比映射（钳制 `0.18..0.55`），并识别自定义新增字段（`statusCode != '01'`，区分 `typeCode == '01'` 动态取表单值与 `typeCode == '02'` 固定文案）建模为 `PrintCustomFieldSpec`。
- **增强 `PrintLayoutPreset` / `PrintBlockPreset` / `PrintPresetStore` 与 `applyTo()`**：
  - 新增 `PrintCustomFieldSpec`、`PrintPresetStore` + `InMemoryPrintPresetStore`、`PrintFooterPresets`（`standard3` 制单/复核/审批 与 `finance4` 制单/审核/财务/批准）；
  - `PrintLayoutPreset` 新增完整可序列化字段：`titleOverride`、`companyNameOverride`、`showCompanyName`、`showHeaderLogo`、`mainLabelWidthRatio`、`showSignOffFooter`、`customFooterItems`；
  - `applyTo()` 全面强化：多分组 `PrintGridBlock` 自动回退匹配 `main_grid` 并将自定义字段挂至末尾可见主表、子表 `table_` 前缀/去前缀智能匹配、审批列别名自动归一与列宽生效、抬头覆盖与纸质签字栏自动合成/隐藏，全链路严守 IO-02 权限显隐不变量。
- **标准本地化委托（`PrintStudioLocalizationsDelegate`）**：
  - 新增 `PrintStudioLocaleOverrideResolver`（与 `junny_core` `JunnyLocalizationOverrideResolver` 签名一致，零包耦合）与 `PrintStudioLocalizationsDelegate`，并导出至 `pdf_export_print.dart` 与 `ui.dart`；补全全部 P0/P1 新增控件双语文案。
- **跨端工作台追平并反超 PC（`PrintPreviewStudio` & `LayoutConfigPanel`）**：
  - 新增多模板切换（`availablePresets` + `onPresetSelected` 异步加载）、本地偏好记忆（`presetStore` + `persistenceKey` 打开恢复/防抖落盘/重置清除）与显式「保存配置」（`onSavePreset`）；
  - Tab 0 新增「抬头与签字栏」编辑卡片（单据标题、公司抬头、显示公司抬头/Logo、底部纸质签字栏 3/4 栏快捷方案与自定义签字位增删）；
  - Tab 1 升级为字段/列级精细排版工作台：主表支持「全选/仅非空」、字段上移/下移排序与单字段跨度切换（`自动/1/3/1/2/2/3/整行`）；子表支持列上移/下移排序与列宽权重切换（`窄 0.7×/标准 1.0×/宽 1.4×/特宽 2.0×`）；审批记录支持列排序与显隐；全组件保持 `320×640 @ 2.0x` Light/Dark 零溢出。
- **大数据 Native 后台 Isolate 构建保护 + 100% Wasm/Web 零 `dart:io`**：
  - `PdfFontRegistry` 缓存只读 TTF 原始字节（`cachedRegularBytes`/`cachedBoldBytes`），新增条件导出 `pdf_isolate_runner`（仅 `*_io.dart` 引入 `dart:isolate`）；
  - `PdfDocumentEngine` 新增 `isolateRowThreshold = 120`：Native 端大表自动切入后台 `Isolate.run` 排版生成且异常安全回退主线程，Web 端自动让出一帧保证加载指示器流畅渲染。

## [1.2.1] - 2026-12-30

### 🐛 二次真服逐页审图捕获的 5 项精细排版修复
- **页脚单行防折行**：`PdfDocumentEngine._buildChromeSlot` 当中间槽位为空时释放冗余 1/3 占位，确保 `打印人：系统管理员   打印时间：2026-12-30 09:10` 在 A4 纵向完整单行呈现；
- **审批意见文本列禁误判数值右对齐**：`PrintFormatters.isTextualColumnTitle` 显式排除 `意见/备注/说明/描述/原因` 等文本列，杜绝测试审批意见填 `"1"` 时被右对齐；
- **粗体中文表头精准宽度估算**：`PrintFormatters.smartWrapHeader` 计入粗体中文 `1.12×` 字宽，彻底消除 `审核扣减明细`（`所属成本结\n构`、`成本结构编\n号`）与 `实际支付情况`（`回执单或其他附\n件`）残留的单字挂尾；
- **清爽详情 3 列标签防挤折**：无边框主题标签统一左留白 `2pt`、列间留白全归值单元格右侧 `14pt`，让 `截止当期累计已收票：` 与 `截止当期累计已付款：` 3 列完整单行呈现；
- **审批记录待办未执行节点签名留空**：`PrintApprovalBlock` 当节点尚无执行时间且无手写签名图时签名格保持留白，不误填代签姓名。

## [1.2.0] - 2026-12-30

### ✨ 财务级排版精细打磨 + 续页页眉 + 双页签零闪烁打印工作台
- **表头与主表标签防孤字/防孤立括号断行**：
  - `PrintFormatters.smartWrapHeader` 根据每列真实物理宽度自动在 `(` / `（` 前或 `/` 后断行，并对纯中文窄表头做均衡两行切分，彻底消除 `单价(含税\n)`、`税率(%\n)`、`所属成本结\n构`、`成本结构编\n号` 等孤字与孤立右括号折行；
  - `PrintBlockRenderers` 跨分组统一推导 2 列主表基准标签列宽（存在 8–9 字长标签时自动全文档同步为 `5/24`），既让「截止当期累计已执行 / 已收票 / 已付款」单行展示，又保持跨分组竖线上下像素级对齐；
  - 修正宽表横向场景下 `序号` 列最小宽度计算，彻底杜绝 `序号` 竖排拆成两行。
- **财务数值自动右对齐 + 日期去冗余 `00:00:00` + 无边框清爽详情对比增强**：
  - 子表自动识别纯数值/金额/百分比列（排除编号/单号/经办人等标识列）默认右对齐，日期列自动居中并清理尾部冗余 `00:00:00`（真实非零时分秒原样保留）；
  - `cleanDetail` 等无竖线主题为主表标签自动补齐柔和冒号与灰调层级，并在非末列值单元格右侧补齐列间留白沟槽（`PrintSpanGridCell.paddingLeft`/`paddingRight`）；同时修复 `roundedOuterBorder` 在多页子表下外框与单元格边框双重绘制的问题。
- **续页自动页眉 + 紧凑行距防孤页 + 隐藏主表空字段 & 明细自动合计**：
  - `PrintPageChrome` 新增 `showContinuationHeader = true`，多页文档在第 2 页及之后顶部自动呈现精简续页页眉（单据标题 + 单据编号 + 细分隔线，第 1 页不占高）；
  - 优化 `erpGrid` 默认垂直韵律与 `compact` 紧凑字号档边距缩放，减少短单据尾部孤行溢页；
  - `PrintLayoutPreset` 新增 `hideEmptyFields`（隐藏主表空字段，保留图片/签名/0/false）、`autoTableSummary`（对数量/金额/税额/支付等可累加列自动生成定点 `BigInt` 合计行，自动排除单价/税率/编号，且纯整数数量不强补 `.00`）与 `showHeaderBarcode` 开关。
- **打印工作台交互全面升级**：
  - `LayoutConfigPanel` 升级为「排版设置 | 区块与字段」双页签布局（等宽 2×2 主题网格、等宽单行 4 列边框芯片、底部固定「恢复默认」、子表列支持一键「全选 / 仅非空」）；
  - `PrintPreviewStudio` 宽屏顶栏展示清晰文字按钮（「收起配置 / 导出 PDF / 打印」），并新增 `rebuildPreviewOnChange`（默认 `true`；宿主预览器支持热更新字节时传 `false` 复用同一 iframe 零闪烁刷新）。

## [1.1.0] - 2026-12-29

### ✨ 主表动态 1–3 列合并单元格 + 单表唯一表头 + 几百行大表全链路优化
- **主表动态列数配置（1 列 / 2 列 / 3 列）与合并单元格对齐**：
  - `PrintLayoutPreset` 新增 `mainGridColumns`（`1`/`2`/`3`），`LayoutConfigPanel` 新增显式「主表列数：1 列 | 2 列 | 3 列」切换，同时保留展开区块后的单字段粒度 `1/3` / `1/2` / `2/3` / `整行` 覆盖；
  - `PrintGridBlock` 新增 `mergeTrailingCell = true`，自动将 2 列/3 列行尾孤项的值单元格向右合并占满剩余栅格（消除孤立空白格）；整行合并字段（1 列 `span == 24`）自动对齐同表基准标签列宽，竖线上下完全对齐。
- **子表回归「单表唯一表头」+ 宽表智能自适应**：
  - 新增 `PrintTableOverflowMode`（默认 `autoFit` 单表自适应 / 可选 `splitBands` 超宽分带），默认永远输出单张完整子表与唯一表头（仅跨页时在下一页顶重复一次），不再默认将一张宽表拆成多个堆叠表头；
  - 内置内容感知智能列宽分配 + 超宽表自适应紧凑字号/内边距 + 工作台一键「隐藏空列 / 切横向」快捷提示条。
- **几百行大明细表性能与体验全面升级**：
  - `SpanGridRenderer.layoutBands` 由 $O(N^2)$ 降至 $O(N)$ 单趟按行分桶，大幅缩短 500–2,000 行构建耗时；
  - `PrintPreviewStudio` 新增「抽样预览（默认前 50 行，精确保留全量 `BigInt` 合计）+ 打印/导出全量输出」双轨机制及一键「预览全部 / 抽样预览」切换；
  - `PdfDocumentEngine` 按明细行数动态抬升 `MultiPage.maxPages` 上限（最高 `2000`），且跨页大表自动将子表标题纳入 `repeat` 表头带杜绝页底孤立标题。

## [1.0.5] - 2026-12-29

- 修复 `_KeepTogether` 继承 `pw.SingleChildWidget` 未调用 `paintChild(context)` 与覆写 `hasMoreWidgets => false` 导致包裹区块不可见的严重缺陷，并补齐渲染内容字节回归测试。

## [1.0.4] - 2026-12-29

- 修复 `SingleChildWidget` 在 `package:pdf` 内默认委托 `SpanningWidget.canSpan` 导致仍会跨页拆开分组标题与表体的问题，新增显式 `canSpan => false` 的 `_KeepTogether` 原子容器，实测彻底根除页底孤立标题。

## [1.0.3] - 2026-12-29

- 修正 `pw.Container` 无修饰时作为 `StatelessWidget` 会被 `pw.MultiPage` 解包回可拆页 `pw.Column` 的细节，改用真实非 `SpanningWidget` 的 `pw.Padding(padding: pw.EdgeInsets.zero, ...)` 结合可用页高自适应行数阈值，彻底根除页底孤立分组/明细标题且兼容 A5/横向小页高。

## [1.0.2] - 2026-12-29

- 修复 `pw.Column` 在 `package:pdf` 中作为 `SpanningWidget` 仍会在页底将分组标题与紧随表体拆页的问题：将小分组与小明细带改由非 `SpanningWidget` 的 `pw.Container` 包裹，彻底杜绝页底残留孤立分组/明细标题。

## [1.0.1] - 2026-12-29

### 🐛 真实业务单据端到端实测缺陷修复与排版升级
- **全页斜向平铺水印定位修复**：`PdfDocumentEngine._buildWatermarkLayer` 改用 `pw.Stack` + `pw.Positioned` + `pw.Transform.rotateBox`，彻底修复此前 `pw.Transform.rotate` 在 `pw.Row` 内旋转中心漂移导致水印仅偏向右侧边缘裁剪的问题。
- **超宽明细子表（15–30 列）自动分带与序号防重叠**：
  - `PrintBlockRenderers._renderTable` 按纸张实际可用宽度（A4 纵向默认每带 9 数据列，横向 14 数据列）自动将超宽 ERP 子表切分为多个可读水平带（如 `明细清单（1/3）`），延续带自动保留首列作为行锚点，彻底杜绝列宽被压扁成单字竖排；
  - 保障「序号」列最小物理宽度 ≥ 30pt，杜绝序号列与第二列表头文字重叠；
  - 行数较少的子表带（≤ 8 行）与主表分组（≤ 12 行）保持标题与表体整体不拆页，消除页底孤立表头。
- **消除排版配置面板重复分组项**：`DefaultLayoutBuilder` 改为直接通过 `PrintGridBlock(showTitle: true)` 承载分组标题，不再在主表网格上方重复插入同名 `PrintSectionBlock`，拖拽排序与显隐开关一步联动标题与字段。
- **新增「隐藏明细空列」开关**：`PrintLayoutPreset` 新增 `hideEmptyColumns`（支持 `toJson`/`fromJson`），`LayoutConfigPanel` 提供实时一键隐藏全部为空值的子表列。

## [1.0.0] - 2026-12-29

### ⚠️ 架构彻底重写（无旧 demo API 包袱）
- 彻底移除旧版 `ModuleType` 6 枚举、`PDFBuilder`、`DataAdapter`、`picsum.photos` 占位图逻辑、`FieldStyle` 死代码与 `CorporateTheme` 空壳，全面重构为 **「统一强类型文档 IR + 多协议模板编解码/HTML 编译器 + 2D 合并单元格矢量引擎 + 跨端实时打印预览工作台」**。
- 保留 100% 本地离线中文字体资产（`AlibabaPuHuiTi-3-55-Regular.ttf` & `AlibabaPuHuiTi-3-85-Bold.ttf`），全仓 `lib/` 保持 100% Wasm/Web 兼容（零 `dart:io` 导入）。

### ✨ 全新核心能力
- **三入口洁净导出**：
  - `package:pdf_export_print/pdf_export_print.dart`：纯文档 IR、主题、离线字体中心、格式化器、模板编解码与矢量排版引擎（不强制拉入 Studio UI）；
  - `package:pdf_export_print/ui.dart`：跨端响应式实时配置与预览工作台 `PrintPreviewStudio`、`LayoutConfigPanel`、`BatchDocumentPager`、`PrintStudioLocalizations`；
  - `package:pdf_export_print/pdf_widgets.dart`：透传 `package:pdf/pdf.dart` 与 `package:pdf/widgets.dart` 供高阶自定义。
- **统一强类型文档 IR（`lib/src/ir/`）**：
  - `PrintDocument`、`PrintBatchDocument`、`BatchPrintResult`（区分 `complete` / `partial` / `failed` 与单条失败明细，免疫 IO-05）；
  - `PrintPageSetup`（A4/A5/A3/B5 + 自定义 mm、纵横向、四边距、缩放、字号档位）与 `PrintPageChrome`（每页真页眉/页脚、真 `{page}/{pages}` 页码、斜向平铺多行水印）；
  - 密封 `PrintBlock`（唯一 `id` 彻底消除多子表覆盖）：`PrintHeaderBlock`、`PrintSectionBlock`、`PrintGridBlock`（24 栅格）、`PrintTableBlock`（双层分组表头、跨页重复表头、定点 `BigInt` 合计）、`PrintApprovalBlock`、`PrintGalleryBlock`、`PrintFooterBlock`、`PrintSpanGridBlock`、`PrintRichHtmlBlock`、`PrintParagraphBlock`、`PrintDividerBlock`、`PrintPageBreakBlock`；
  - 密封 `PrintCellValue`：严格保全 `0`/`false`（免疫 IO-03）、纯文本不解析 HTML（免疫 IO-04）、支持 `pw.BarcodeWidget` 原生矢量 QR/Code128；
  - 通用零依赖表单快照 `PrintFormSnapshot`（分离 `authorizedVisible` 与 `visible`，交集计算 `effectiveVisible` 免疫 IO-02）。
- **4 套企业单据视觉主题与离线字体中心（`lib/src/theme/`）**：
  - `PrintThemeData.erpGrid()`、`PrintThemeData.cleanDetail()`（精准对齐 WJC `defaultPrint.vue` 与联小君蓝竖条分组头）、`PrintThemeData.officialDoc()`（公文红头双横线）、`PrintThemeData.minimal()`；
  - `PdfFontRegistry` 支持全量自定义字体跳过内置加载与 `releaseFonts()` 世代号竞态保护。
- **财务与业务格式化器（`lib/src/formatters/`）**：
  - 千分位、定点整数人民币大写、万/亿换算、百分比、日期格式化、手机/身份证/姓名脱敏、树形数据字典（`id` + `enCode` 双匹配 + JSON 数组多选）、静态选项映射、WJC 0–13 审批动作映射。
- **三代 PC 打印模板全量打通（`lib/src/templates/`）**：
  - `PrintLayoutPreset` + `DefaultLayoutBuilder`（无模板零配置自动分组、长文本占 24 格、子表定点合计）；
  - `WebFrameworkTemplateCodec`（双向编解码施企云 `printContent` JSON，多子表独立隔离）；
  - `LegacyTenantTemplateCodec`（兼容 `jmc` 旧版 `sort` + `detailShow`，按 `subtableKey` 防串表）；
  - `HtmlTemplateCompiler`（基于 `package:html` 零 WebView 编译 WJC `junny-low-code` TinyMCE HTML 模板：完整实现 `mergeChangeData` 保护 `isFileJson`、`parsePageParam` 生效纸张边距、系统变量、`T1/T2` 子表循环、5 大内置函数、`<img>`/`<qrCode>`/`<barCode>`、`<!-- pagebreak -->` 与 `colspan`/`rowspan`/嵌套表边框合并）。
- **2D 合并单元格矢量内核与图片加载器（`lib/src/engine/`）**：
  - `SpanGridRenderer`：任意 `colspan`/`rowspan` 精确测量与垂直带分页切分 + 跨页重复多行合并表头；
  - 升级 `PdfImageLoader`（复用 `http.Client`、并发限流、单图上限与总 LRU 字节上限、鉴权 `headers`、`imagePreprocessor`、零拷贝 SVG 检测）。
- **跨端实时打印工作台（`lib/src/ui/`）**：
  - 宽屏 `>= 600` 左配置右预览、窄屏 `< 600` 全屏预览 + 底部抽屉，纯矢量图标零 Emoji，完整适配 Light/Dark 及 `320×640 @ TextScaler.linear(2.0)` 零溢出。

## [0.2.4] - 2026-12-29

- **图片加载内存安全与鉴权增强（`PDFImageLoader`）**：
  - 新增可选 `maxImageBytes`（默认 10 MB，支持 HTTP `Content-Length` 与流式分片双重截断防 OOM）、`maxTotalCacheBytes`（默认 50 MB，按 LRU 淘汰最久未使用的非空缓存条目）、`headers`（透传至网络图片请求解决鉴权附件 401/403）及 `imagePreprocessor`（支持业务压缩/缩略图预处理）；
  - 新增 `cachedBytes`、`cacheEntryCount` 与 `clearCache()` 辅助接口；`dispose()` 同步清理字节缓存；
  - `PDFImageLoader.isSvg` 改用 `Uint8List.sublistView` 零拷贝读取头部字节，消除 `bytes.take(256).toList()` 拷贝分配。
- **字体按需加载与释放 & 渲染对齐修复**：
  - `PDFPrintBuilder.build()` 先校验配置与适配器，并在主题已完整提供 `defaultFont` / `titleFont` / `boldFont` 时跳过冗余 `DefaultTheme.initChineseFont()`；
  - `DefaultTheme` 新增 `releaseFonts()` 释放静态字体缓存（保留已注册的 `ChineseFontLoader` 以便按需重载，并防并发在途写回竞态）；
  - 修复 `TextCellRenderer` 写死 `pw.TextAlign.center` 忽略 `context.config.dataAlignment` 的问题，改为按 `dataAlignment.x` 正确映射 `pw.TextAlign`；
  - `PDFConfig` 新增 `emptyStateText`（默认 `'No modules!'`）及 `DataAdapterConfig` 新增 `imagePlaceholderText`（默认 `'[图片]'`），支持本地化覆盖且保持向后兼容。
- **测试覆盖补齐**：
  - 新增 `test/v024_optimizations_test.dart`，覆盖 `TextCellRenderer`、`FooterModule`、`PDFImageLoader`（单图上限/LRU 淘汰/鉴权头/预处理/SVG 零拷贝）、自定义字体跳过默认加载、`DefaultTheme.releaseFonts()` 与可配置空状态/图片占位文案。

## [0.2.3] - 2026-12-29

- **布局、分页与数据适配高危修复**：
  - 修复 `CustomTableLayout` 死分支使 `fieldsPerRow`/`maxColumnsPerRow` 生效，改为可跨页自适应行高 `pw.Table` 消除长表 `TooManyPagesException` 与文本裁切，修复 `labelContentRatio` 与末列双右边框；
  - 修复 `_isImageField` 子串 `'pic'` 误将 `topic`/`epic`/`typical` 等文本列当图片请求，保留 `moduleId` 并逐行校验子表类型；
  - 新增 `PDFConfig.maxPages`（默认 100），修复横屏 `PdfPageFormat.landscape` 二次反转、为 `pw.Document` 设置默认中文字体主题、尊重 `moduleConfig.required` 必填报错；
  - 启用子表跨页重复表头（`repeat: true`）、新增构建级并发缓存 `PDFImageLoader`、修复 `ImageCellRenderer` 33% 撑破列宽与 `TitleModule` 忽略自定义字体。

## [0.2.2] - 2026-12-28

- **离线中文字体子集化瘦身（100% 本地自包含，零联网依赖）**：
  - 使用可复现脚本 `tool/subset_fonts.py` 将随包 `AlibabaPuHuiTi-3-55-Regular.ttf`（8.14 MB）与 `AlibabaPuHuiTi-3-85-Bold.ttf`（7.98 MB）按完整 GB2312（6,763 汉字）+ 工程/财务/常见人名扩展字 + 全 ASCII/标点/数学/单位符号 + 公司多端种子词库子集化，双字重总体积由 **16.12 MB 压降至 ~3.5 MB（直减 ~12.6 MB / 78%）**，保持 100% 离线渲染可用；
  - 新增随包裁剪字体实测加载与中文字形 PDF 渲染回归单测。

## [0.2.1] - 2026-12-25

- **测试覆盖增强**：新增 `TypeSafeDataAdapter` 全模块数据适配、图片识别、异常边界与 `PDFPrintBuilder` 端到端 PDF 生成单测。

## [0.2.0] - 2026-12-24

### ⚠️ 破坏性变更（导出面收窄）
- 主入口 `package:pdf_export_print/pdf_export_print.dart` 移除全量 `export 'package:pdf/widgets.dart'`，仅导出与 Flutter Material 无冲突的基础签名（`PdfColor`/`PdfColors`/`PdfPageFormat`/`Document`/`Font`/`PageOrientation`）。
- 新增按需前缀入口 `package:pdf_export_print/pdf_widgets.dart`（建议配合 `as pw` 导入使用）。

### 🐛 修复与增强
- `DefaultTheme` 修复 `initChineseFont()` 失败后永久锁死的问题，增加单飞保护、按需注册（`registerChineseFont`/`registerFontLoader`）与 `resetForTesting()`。
- 补齐 `.pubignore`，排除测试、缓存与示例构建产物；新增 `test/wave3_export_and_theme_test.dart`。

## [0.1.1] - 2026-12-14

### 🐛 修复与增强
- **PDF 主题字体与标题/水印回退**：`TitleModule`、`SubTableModule`、`CommonTableWidget`、`CustomTableLayout`、`CellRenderer` 与 `PDFPrintBuilder` 水印统一优先使用配置的 `theme.titleFont` / `theme.boldFont` / `theme.defaultFont` / `config.font`，并回退到 `DefaultTheme`。
- **SVG 与图片渲染增强**：`ImageCellRenderer` 新增 `.svg`/XML 内容自动识别并以 `pw.SvgImage` 渲染，统一套用最大高度与对齐约束；`LogoModule` 远端拉图增加 5 秒超时保护。
- **表格布局与数据适配器修复**：
  - `PDFPrintBuilder` 分离追踪手动 `addModule` 注册项，修复多次调用 `build()` 重复叠加模块并同步维护 `removeModule`/`clearModules`/`replaceModule`/`reset`。
  - `CustomTableLayout` 消除 `availableWidth` 对左右边距的重复扣减并添加 `1.0` 除零下限保护。
  - `CommonTableWidget` 修复未设列宽时 `defaultColumnWidths` 被空列表覆盖及重复表头列名在排序映射时互相覆盖的问题。
  - `TypeSafeDataAdapter` 与 `LogoData`/`MainTableData`/`SubTableData` 兼容 JSON `int` 作为 `double`/`int` 字段的 `num` 解析。
- 新增 `flutter_test` 依赖与 `test/pdf_export_fixes_regression_test.dart` 回归单测。

## [0.1.0] - 2025-07-19

### ✨ 新增功能
- **图片展示功能**: 子表模块支持图片内容展示，图片高度基于列宽自适应缩放
- **类型安全数据适配器**: 全新的 TypeSafeDataAdapter 替代原有适配器，提供完整的类型安全保障
- **模块化配置系统**: 基于泛型的配置基类方案，支持类型安全的模块配置转换
- **智能图片识别**: 支持 picsum.photos 等图片服务域名，自动识别图片URL和字段名关键词
- **增强字段标签映射**: 支持嵌套Map结构的分层配置，实现全局映射和模块特定映射
- **单元格渲染器**: 策略模式的CellRenderer系统，支持文本和图片内容的统一渲染

### 🐛 修复问题
- **图片显示问题**: 修复TypeSafeDataAdapter强制字符串转换导致的图片数据丢失问题
- **类型转换错误**: 为所有配置类添加完整的copyWith方法，避免强制类型转换异常
- **表格对齐问题**: 修复ImageCellRenderer缺少对齐包装和Table垂直对齐问题
- **字段参数传递**: 修复MainTableConfig中fieldsPerRow参数传递问题
- **僵尸参数清理**: 移除未使用的配置参数，简化配置结构

### 🚀 性能优化
- **PDF构建器优化**: 使用预处理+单循环替代嵌套循环，支持一对多的模块映射关系
- **图片渲染优化**: 图片直接撑满列宽显示，高度自适应，简化实现和使用方式
- **配置验证增强**: 完善的配置验证系统，提供详细的错误和警告信息

### 📚 文档更新
- **使用指南完善**: 更新图片展示功能使用说明，修复配置示例错误
- **API文档增强**: 为所有公开API添加完整的文档注释
- **示例代码整合**: 合并示例文件，提供完整的TypeSafe配置演示

### 🔧 技术改进
- **架构重构**: 采用ModuleDescriptor统一数据源，简化数据流转
- **类型安全增强**: 全面使用强类型声明，禁用var和dynamic
- **代码规范**: 严格遵循Dart/Flutter编码规范，通过静态分析检查

---

## [0.0.1] - 2025-07-12

### Added
- 初始版本发布
- 核心PDF生成框架
- 模块化设计架构
- 标题模块 (TitleModule)
- 主表模块 (MainTableModule)
- 子表模块 (SubTableModule)
- 数据适配器系统
- 配置管理系统
- 样式主题支持
- 示例应用

### Features
- 支持多种PDF模块
- 高度可配置的样式系统
- 灵活的数据适配机制
- 自动分页处理
- 跨列布局支持
- 自定义主题

### Technical
- 基于 pdf ^3.11.3
- 支持 Flutter 3.0+
- 符合 Dart 包发布规范
- 完整的类型安全
