import 'dart:io';

/// `pdf_export_print` 根包架构边界静态守护脚本。
///
/// 运行方式：`dart run tool/check_architecture_boundary.dart`
///
/// 校验项目：
/// 1. Web/Wasm 兼容边界：禁止非条件路径引入 `dart:io` / `dart:ffi` / `dart:html` / `dart:js`，
///    仅允许 `pdf_isolate_runner_io.dart` 引入 `dart:isolate`；
/// 2. 纯渲染内核与 Studio UI 分层隔离：内核层禁止依赖 Material / Cupertino / printing / Studio UI；
/// 3. `print_studio_localizations.dart` 保持零 Material 依赖；
/// 4. 100% 离线中文字体红线：禁止引用 `google_fonts` 或远程字体域名；
/// 5. Flutter UI 零 Emoji 红线：禁止在 `lib/src/ui/` 中引入 Emoji 字符；
/// 6. 禁止根包反向依赖子包 `pdf_export_print_form`；
/// 7. 单文件复杂度防膨胀守卫（单文件 <= 1800 行）。
void main() {
  final Directory libDir = Directory('lib');
  if (!libDir.existsSync()) {
    stderr.writeln('错误：未找到 lib/ 目录，请在 pdf_export_print 根包目录下执行。');
    exit(2);
  }

  final List<File> dartFiles = libDir
      .listSync(recursive: true)
      .whereType<File>()
      .where((File f) => f.path.endsWith('.dart'))
      .toList()
    ..sort((File a, File b) => a.path.compareTo(b.path));

  final List<String> violations = <String>[];
  final RegExp importExportRe = RegExp(
    r'''^\s*(?:import|export)\s+['"]([^'"]+)['"]''',
  );
  const Set<String> forbiddenPlatformImports = <String>{
    'dart:io',
    'dart:ffi',
    'dart:html',
    'dart:js',
    'dart:js_util',
  };
  const String allowedIsolateFile = 'lib/src/engine/pdf_isolate_runner_io.dart';
  const int maxLinesPerFile = 1800;

  for (final File file in dartFiles) {
    final String relPath = file.path.replaceAll('\\', '/');
    final List<String> lines = file.readAsLinesSync();

    // 7. 单文件行数防膨胀检查
    if (lines.length > maxLinesPerFile) {
      violations.add(
        '[MAX_LINES] $relPath 共 ${lines.length} 行，超过上限 $maxLinesPerFile 行，请合理模块化拆分。',
      );
    }

    final bool isCoreLayer =
        relPath == 'lib/pdf_export_print.dart' ||
        relPath.startsWith('lib/src/ir/') ||
        relPath.startsWith('lib/src/theme/') ||
        relPath.startsWith('lib/src/formatters/') ||
        relPath.startsWith('lib/src/templates/') ||
        relPath.startsWith('lib/src/engine/');
    final bool isUiLayer = relPath.startsWith('lib/src/ui/');
    final bool isLocalizations =
        relPath == 'lib/src/ui/print_studio_localizations.dart';

    for (int i = 0; i < lines.length; i++) {
      final int lineNo = i + 1;
      final String line = lines[i];

      // 4. 离线字体红线
      final String lowerLine = line.toLowerCase();
      if (lowerLine.contains('google_fonts') ||
          lowerLine.contains('fonts.googleapis.com') ||
          lowerLine.contains('fonts.gstatic.com')) {
        violations.add(
          '[OFFLINE_FONT] $relPath:$lineNo 检测到禁止的远程字体引用: ${line.trim()}',
        );
      }

      // 5. UI 零 Emoji 红线
      if (isUiLayer && _containsEmoji(line)) {
        violations.add(
          '[NO_EMOJI_UI] $relPath:$lineNo Flutter UI 严禁包含 Emoji 字符: ${line.trim()}',
        );
      }

      final RegExpMatch? match = importExportRe.firstMatch(line);
      if (match == null) continue;
      final String uri = match.group(1)!;

      // 1. Web/Wasm 平台导入守卫
      if (forbiddenPlatformImports.contains(uri)) {
        violations.add(
          '[WASM_SAFE] $relPath:$lineNo 禁止引入平台限定库 $uri',
        );
      }
      if (uri == 'dart:isolate' && relPath != allowedIsolateFile) {
        violations.add(
          '[ISOLATE_BOUNDARY] $relPath:$lineNo 仅允许 $allowedIsolateFile 通过条件导入引入 dart:isolate',
        );
      }

      // 6. 禁止反向依赖子包
      if (uri.contains('pdf_export_print_form')) {
        violations.add(
          '[REVERSE_DEP] $relPath:$lineNo 根包严禁反向依赖子包 $uri',
        );
      }

      // 2. 内核与 UI 分层隔离
      if (isCoreLayer) {
        if (uri == 'package:flutter/material.dart' ||
            uri == 'package:flutter/cupertino.dart' ||
            uri.startsWith('package:printing/')) {
          violations.add(
            '[CORE_ISOLATION] $relPath:$lineNo 纯渲染内核禁止引入 $uri',
          );
        }
        if (uri.contains('/ui/') &&
            !uri.endsWith('print_studio_localizations.dart')) {
          violations.add(
            '[CORE_ISOLATION] $relPath:$lineNo 纯渲染内核禁止引入 UI 模块 $uri',
          );
        }
      }

      // 3. 本地化委托零 Material 依赖
      if (isLocalizations &&
          (uri == 'package:flutter/material.dart' ||
              uri == 'package:flutter/cupertino.dart')) {
        violations.add(
          '[L10N_ZERO_MATERIAL] $relPath:$lineNo 本地化委托必须保持零 Material/Cupertino 依赖',
        );
      }
    }
  }

  if (violations.isNotEmpty) {
    stderr.writeln('架构边界检查失败，共发现 ${violations.length} 项违规：');
    for (final String v in violations) {
      stderr.writeln('  - $v');
    }
    exit(1);
  }

  stdout.writeln(
    '架构边界检查通过：共扫描 ${dartFiles.length} 个源文件，0 违规'
    '（Web/Wasm 安全、内核/UI 隔离、离线字体、零 Emoji、单文件复杂度均达标）。',
  );
}

bool _containsEmoji(String line) {
  for (final int rune in line.runes) {
    if ((rune >= 0x1F300 && rune <= 0x1FAFF) ||
        (rune >= 0x2600 && rune <= 0x27BF) ||
        rune == 0xFE0F ||
        rune == 0x200D) {
      return true;
    }
  }
  return false;
}
