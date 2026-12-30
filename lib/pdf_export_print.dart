/// 企业级声明式 PDF 文档引擎、多协议模板编译器（结构化 & HTML）与财务格式化内核。
///
/// 本入口保持纯渲染内核洁净（不强制拉入 Studio UI 控件）；如需跨端打印配置与实时预览界面，
/// 请按需引入 `package:pdf_export_print/ui.dart`。
library;

// 与 Flutter Material 无命名冲突的底层 PDF 基础类型
export 'package:pdf/pdf.dart' show PdfColor, PdfColors, PdfPageFormat;
export 'package:pdf/widgets.dart' show Document, Font, PageOrientation;

// 1. 强类型文档 IR（Document Intermediate Representation）
export 'src/ir/print_block.dart';
export 'src/ir/print_cell.dart';
export 'src/ir/print_document.dart';
export 'src/ir/print_form_snapshot.dart';
export 'src/ir/print_page_chrome.dart';
export 'src/ir/print_page_setup.dart';

// 2. 企业单据视觉主题与 100% 本地离线字体中心
export 'src/theme/font_registry.dart';
export 'src/theme/print_theme.dart';

// 3. 财务与业务格式化器
export 'src/formatters/print_formatters.dart';

// 4. 统一模板协议编解码与编译层（无模板默认 / 施企云 / 旧租户 / WJC TinyMCE HTML）
export 'src/templates/default_layout_builder.dart';
export 'src/templates/html_template_compiler.dart';
export 'src/templates/legacy_tenant_codec.dart';
export 'src/templates/print_layout_preset.dart';
export 'src/templates/web_framework_codec.dart';

// 5. 矢量排版内核、合并单元格引擎与图片加载器
export 'src/engine/block_renderers.dart';
export 'src/engine/pdf_document_engine.dart';
export 'src/engine/pdf_image_loader.dart';
export 'src/engine/span_grid_renderer.dart';

// 6. 本地化委托（零 Material 依赖，便于宿主在 MaterialApp 顶层直接注册）
export 'src/ui/print_studio_localizations.dart';
