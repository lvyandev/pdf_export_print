import 'dart:developer';

import 'package:http/http.dart' as http;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:pdf_export_print/src/configs/watermark_config.dart';
import 'package:pdf_export_print/src/constants/adapter_constants.dart';
import 'package:pdf_export_print/src/core/core.dart';
import 'package:pdf_export_print/src/themes/themes.dart';

/// PDF构建器主类
///
/// 数据现在完全来自 ModuleDescriptor，不再需要外部传入数据
class PDFPrintBuilder {
  PDFConfig? _config;
  DataAdapter? _dataAdapter;
  http.Client? _httpClient;
  final List<PDFModule> _modules = [];
  final List<PDFModule> _manualModules = [];

  /// 设置可选的 HTTP 客户端（用于图片加载，外部注入时由调用方管理其生命周期）
  PDFPrintBuilder withHttpClient(http.Client? client) {
    _httpClient = client;
    return this;
  }

  /// 设置PDF配置
  ///
  /// ### 参数
  /// - [config] PDF配置对象
  /// ### 返回值
  /// 返回构建器实例，支持链式调用
  PDFPrintBuilder withConfig(PDFConfig config) {
    _config = config;
    return this;
  }

  /// 设置数据适配器
  ///
  /// ### 参数
  /// - [adapter] 数据适配器实例
  /// ### 返回值
  /// 返回构建器实例，支持链式调用
  PDFPrintBuilder withDataAdapter(DataAdapter adapter) {
    _dataAdapter = adapter;
    return this;
  }

  /// 添加PDF模块
  ///
  /// ### 参数
  /// - [module] PDF模块实例
  /// ### 返回值
  /// 返回构建器实例，支持链式调用
  PDFPrintBuilder addModule(PDFModule module) {
    if (!_manualModules.contains(module)) {
      _manualModules.add(module);
    }
    if (!_modules.contains(module)) {
      _modules.add(module);
    }
    return this;
  }

  /// 构建PDF文档
  ///
  /// 数据完全来自 ModuleDescriptor，无需外部传入
  /// ### 返回值
  /// 返回生成的PDF文档
  /// ### 异常
  /// 如果配置或适配器未设置，抛出StateError
  Future<pw.Document> build() async {
    // 初始化中文字体支持
    await DefaultTheme.initChineseFont();
    // 验证必需的组件
    if (_config == null) {
      throw StateError('PDF配置未设置，请调用withConfig()方法');
    }
    if (_dataAdapter == null) {
      throw StateError('数据适配器未设置，请调用withDataAdapter()方法');
    }

    // 创建本次构建作用域的图片加载器（复用于 Logo / 子表等所有图片请求）
    final PDFImageLoader imageLoader = PDFImageLoader(client: _httpClient);

    // 创建PDF上下文
    final context = _createPDFContext(imageLoader: imageLoader);

    // 渲染所有模块
    final List<pw.Widget> allWidgets = [];

    // 预处理：创建包含优先级与必需标记的描述符列表，实现单循环优化
    final descriptorWithPriorities =
        <({ModuleDescriptor descriptor, int priority, bool required})>[];

    for (final descriptor in _dataAdapter!.config.moduleDescriptors) {
      final moduleConfig = _dataAdapter!.config.moduleConfigs[descriptor.type];
      if (moduleConfig != null && moduleConfig.enabled) {
        descriptorWithPriorities.add((
          descriptor: descriptor,
          priority: moduleConfig.priority,
          required: moduleConfig.required,
        ));
      }
    }

    // 按优先级排序所有描述符（数值越小优先级越高）
    descriptorWithPriorities.sort((a, b) => a.priority.compareTo(b.priority));

    // 每次构建重建有效模块列表，保留调用方手动 addModule 注册且未被适配器覆盖的模块
    _modules.clear();

    final Set<String> renderedModuleIds = <String>{};
    final Set<ModuleType> renderedModuleTypes = <ModuleType>{};

    try {
      // 单循环处理所有排序后的描述符
      for (final item in descriptorWithPriorities) {
        final descriptor = item.descriptor;

        try {
          // 使用适配器将描述符转换为模块实例
          final module = _dataAdapter!.adaptModule(descriptor);
          if (module != null && module.canRender(module.descriptor)) {
            log('开始渲染模块: ${module.descriptor}');
            _modules.add(module);
            renderedModuleIds.add(module.descriptor.moduleId);
            final widgets = await module.render(module.descriptor, context);
            if (widgets.isNotEmpty) {
              renderedModuleTypes.add(descriptor.type);
              allWidgets.addAll(widgets);
            }
          }
        } catch (e) {
          log('模块 ${descriptor.moduleId} 渲染失败: $e');
          if (item.required) {
            throw PDFBuildException('必需模块 ${descriptor.moduleId} 渲染失败', e);
          }
        }
      }

      for (final manualModule in _manualModules) {
        if (renderedModuleIds.contains(manualModule.descriptor.moduleId)) {
          continue;
        }
        final adapterModuleConfig =
            _dataAdapter!.config.moduleConfigs[manualModule.descriptor.type];
        final bool isRequired =
            manualModule.config.required ||
            (adapterModuleConfig?.enabled == true &&
                adapterModuleConfig?.required == true);
        try {
          if (manualModule.canRender(manualModule.descriptor)) {
            _modules.add(manualModule);
            final widgets = await manualModule.render(
              manualModule.descriptor,
              context,
            );
            if (widgets.isNotEmpty) {
              renderedModuleTypes.add(manualModule.descriptor.type);
              allWidgets.addAll(widgets);
            }
          }
        } catch (e) {
          log('手动模块 ${manualModule.descriptor.moduleId} 渲染失败: $e');
          if (isRequired) {
            throw PDFBuildException(
              '必需模块 ${manualModule.descriptor.moduleId} 渲染失败',
              e,
            );
          }
        }
      }

      // 校验所有启用且标记为 required 的模块是否均已成功渲染
      for (final entry in _dataAdapter!.config.moduleConfigs.entries) {
        if (entry.value.enabled &&
            entry.value.required &&
            !renderedModuleTypes.contains(entry.key)) {
          throw PDFBuildException('必需模块 ${entry.key.value} 缺少有效数据或未成功渲染');
        }
      }
    } finally {
      imageLoader.dispose();
    }

    // 创建PDF文档（注入已加载的中文字体主题，避免默认文本或占位符回退到无中文支持的 Helvetica）
    final pw.ThemeData? documentTheme = _createDocumentTheme();
    final pdf = pw.Document(theme: documentTheme);
    final int effectiveMaxPages = _config!.maxPages > 0
        ? _config!.maxPages
        : PDFConfig.defaultMaxPages;

    // 添加页面到PDF
    if (allWidgets.isNotEmpty) {
      // 创建页面主题（包含水印）
      final pageTheme = _createPageTheme();

      if (pageTheme != null) {
        // 如果有水印，使用 pageTheme
        pdf.addPage(
          pw.MultiPage(
            pageTheme: pageTheme,
            maxPages: effectiveMaxPages,
            build: (pw.Context pdfContext) => allWidgets,
          ),
        );
      } else {
        // 如果没有水印，使用常规页面设置
        pdf.addPage(
          pw.MultiPage(
            pageFormat: _config!.pageSize,
            orientation: _config!.orientation,
            margin: _config!.margins,
            maxPages: effectiveMaxPages,
            build: (pw.Context pdfContext) => allWidgets,
          ),
        );
      }
    } else {
      log('没有可渲染的模块');
      pdf.addPage(
        pw.Page(
          pageFormat: _config!.pageSize,
          orientation: _config!.orientation,
          margin: _config!.margins,
          build: (pw.Context pdfContext) =>
              pw.Center(child: pw.Text('No modules!')),
        ),
      );
    }

    return pdf;
  }

  /// 构建文档级默认字体主题
  pw.ThemeData? _createDocumentTheme() {
    final pw.Font? baseFont =
        _config!.theme.defaultFont ?? DefaultTheme.getFontByWeight(400);
    final pw.Font? boldFont =
        _config!.theme.boldFont ??
        DefaultTheme.getFontByWeight(700) ??
        baseFont;
    if (baseFont == null && boldFont == null) {
      return null;
    }

    final pw.Font resolvedBase = baseFont ?? boldFont!;
    final pw.Font resolvedBold = boldFont ?? resolvedBase;
    return pw.ThemeData.withFont(
      base: resolvedBase,
      bold: resolvedBold,
      italic: resolvedBase,
      boldItalic: resolvedBold,
    );
  }

  /// 创建页面主题（包含水印）
  ///
  /// ### 功能说明
  /// 根据水印配置创建包含水印的页面主题，支持文本和图片水印
  ///
  /// ### 透明度处理
  /// 使用 pw.Opacity 组件统一处理透明度，确保文本和图片水印的一致性
  ///
  /// ### 返回值
  /// 如果水印未启用或创建失败，返回 null；否则返回包含水印的 PageTheme
  pw.PageTheme? _createPageTheme() {
    final watermarkConfig = _config!.watermarkConfig;

    // 如果水印未启用，返回null
    if (!watermarkConfig.enabled) {
      return null;
    }

    // 创建水印Widget
    pw.Widget? watermarkWidget;

    // 根据水印类型创建相应的水印组件
    switch (watermarkConfig.type) {
      case WatermarkType.text:
        watermarkWidget = _createTextWatermark(watermarkConfig);
        break;
      case WatermarkType.image:
        if (watermarkConfig.imageData != null) {
          watermarkWidget = _createImageWatermark(watermarkConfig);
        }
        break;
    }

    if (watermarkWidget == null) {
      return null;
    }

    // 应用透明度：使用 Opacity 组件统一处理文本和图片水印的透明度
    watermarkWidget = pw.Opacity(
      opacity: watermarkConfig.opacity,
      child: watermarkWidget,
    );

    // 根据水印模式和位置创建PageTheme
    if (watermarkConfig.mode == WatermarkMode.background) {
      // 背景水印
      return pw.PageTheme(
        pageFormat: _config!.pageSize,
        orientation: _config!.orientation,
        margin: _config!.margins,
        buildBackground: (pw.Context context) => pw.FullPage(
          ignoreMargins: true,
          child: _positionWatermark(watermarkWidget!, watermarkConfig),
        ),
      );
    } else {
      // 前景水印
      return pw.PageTheme(
        pageFormat: _config!.pageSize,
        orientation: _config!.orientation,
        margin: _config!.margins,
        buildForeground: (pw.Context context) => pw.FullPage(
          ignoreMargins: true,
          child: _positionWatermark(watermarkWidget!, watermarkConfig),
        ),
      );
    }
  }

  /// 根据位置配置水印（复用 WatermarkConfig.getAlignment() 避免重复映射）
  pw.Widget _positionWatermark(pw.Widget watermark, WatermarkConfig config) {
    return pw.Align(alignment: config.getAlignment(), child: watermark);
  }

  /// 创建文本水印组件
  ///
  /// ### 参数
  /// - [config] 水印配置
  /// ### 返回值
  /// 文本水印组件
  pw.Widget _createTextWatermark(WatermarkConfig config) {
    final baseColor = config.textColor ?? PdfColors.grey600;

    return pw.Watermark.text(
      config.content,
      style: pw.TextStyle(
        fontSize: config.fontSize ?? 48,
        color: baseColor,
        font:
            config.font ??
            _config?.theme.defaultFont ??
            DefaultTheme.getFontByWeight(400),
        fontWeight: config.fontWeight,
      ),
      angle: config.rotation,
      fit: pw.BoxFit.contain,
    );
  }

  /// 创建图片水印组件（对损坏或不可解码字节安全降级返回 null）
  ///
  /// ### 参数
  /// - [config] 水印配置
  /// ### 返回值
  /// 图片水印组件，字节无效时返回 null
  pw.Widget? _createImageWatermark(WatermarkConfig config) {
    final imageData = config.imageData;
    if (imageData == null || imageData.isEmpty) {
      return null;
    }

    try {
      final image = pw.MemoryImage(imageData);
      return pw.Watermark(
        child: pw.Image(image),
        angle: config.rotation,
        fit: pw.BoxFit.contain,
      );
    } catch (e) {
      log('图片水印解码失败，已跳过水印: $e');
      return null;
    }
  }

  /// 创建PDF上下文
  PDFContext _createPDFContext({PDFImageLoader? imageLoader}) {
    final pageSize = _config!.pageSize;
    final margins = _config!.margins;
    final orientation = _config!.orientation;

    // 与 dart_pdf PageTheme.mustRotate 保持一致：仅在实际方向与目标方向相反时交换宽高，
    // 防止 PdfPageFormat.a4.landscape + PageOrientation.landscape 被二次反转回竖屏尺寸。
    final bool shouldSwap =
        (orientation == pw.PageOrientation.landscape &&
            pageSize.width < pageSize.height) ||
        (orientation == pw.PageOrientation.portrait &&
            pageSize.width > pageSize.height);

    final double actualWidth = shouldSwap ? pageSize.height : pageSize.width;
    final double actualHeight = shouldSwap ? pageSize.width : pageSize.height;

    // 计算可用区域
    final double availableWidth = actualWidth - margins.left - margins.right;
    final double availableHeight = actualHeight - margins.top - margins.bottom;

    return PDFContext(
      availableWidth: availableWidth,
      availableHeight: availableHeight,
      currentPage: 1,
      theme: _config!.theme,
      margins: margins,
      imageLoader: imageLoader,
    );
  }

  /// 获取已添加的模块列表
  List<PDFModule> getModules() {
    return List.unmodifiable(_modules);
  }

  /// 移除指定模块
  ///
  /// ### 参数
  /// - [moduleId] 模块ID
  /// ### 返回值
  /// 如果成功移除返回true，否则返回false
  bool removeModule(String moduleId) {
    _manualModules.removeWhere(
      (module) => module.descriptor.moduleId == moduleId,
    );
    final index = _modules.indexWhere(
      (module) => module.descriptor.moduleId == moduleId,
    );
    if (index != -1) {
      _modules.removeAt(index);
      return true;
    }
    return false;
  }

  /// 清空所有模块
  void clearModules() {
    _manualModules.clear();
    _modules.clear();
  }

  /// 检查是否包含指定模块
  ///
  /// ### 参数
  /// - [moduleId] 模块ID
  /// ### 返回值
  /// 如果包含该模块返回true，否则返回false
  bool hasModule(String moduleId) {
    return _modules.any((module) => module.descriptor.moduleId == moduleId);
  }

  /// 获取指定模块
  ///
  /// ### 参数
  /// - [moduleId] 模块ID
  /// ### 返回值
  /// 返回模块实例，如果不存在返回null
  PDFModule? getModule(String moduleId) {
    try {
      return _modules.firstWhere(
        (module) => module.descriptor.moduleId == moduleId,
      );
    } catch (e) {
      return null;
    }
  }

  /// 替换指定模块
  ///
  /// ### 参数
  /// - [moduleId] 要替换的模块ID
  /// - [newModule] 新的模块实例
  /// ### 返回值
  /// 如果成功替换返回true，否则返回false
  bool replaceModule(String moduleId, PDFModule newModule) {
    final manualIndex = _manualModules.indexWhere(
      (module) => module.descriptor.moduleId == moduleId,
    );
    if (manualIndex != -1) {
      _manualModules[manualIndex] = newModule;
    }
    final index = _modules.indexWhere(
      (module) => module.descriptor.moduleId == moduleId,
    );
    if (index != -1) {
      _modules[index] = newModule;
      return true;
    }
    return false;
  }

  /// 重置构建器状态
  void reset() {
    _config = null;
    _dataAdapter = null;
    _httpClient = null;
    _manualModules.clear();
    _modules.clear();
  }
}

/// PDF构建异常
class PDFBuildException implements Exception {
  final String message;
  final dynamic cause;

  PDFBuildException(this.message, [this.cause]);

  @override
  String toString() {
    if (cause != null) {
      return 'PDFBuildException: $message\nCaused by: $cause';
    }
    return 'PDFBuildException: $message';
  }
}
