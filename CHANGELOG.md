# Changelog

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
