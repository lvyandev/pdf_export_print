import 'dart:typed_data';

import '../theme/print_theme.dart';
import 'print_block.dart';
import 'print_page_chrome.dart';
import 'print_page_setup.dart';

/// 统一声明式 PDF 文档中间表示（Document IR）。
class PrintDocument {
  PrintDocument({
    required this.id,
    required this.title,
    this.subtitle,
    required this.blocks,
    this.pageSetup = const PrintPageSetup.a4(),
    this.chrome = const PrintPageChrome(),
    PrintThemeData? theme,
    this.metadata = const <String, Object?>{},
  }) : theme = theme ?? PrintThemeData.erpGrid();

  final String id;
  final String title;
  final String? subtitle;
  final List<PrintBlock> blocks;
  final PrintPageSetup pageSetup;
  final PrintPageChrome chrome;
  final PrintThemeData theme;
  final Map<String, Object?> metadata;

  /// 所有处于可见状态的顶层区块。
  List<PrintBlock> get visibleBlocks =>
      blocks.where((PrintBlock b) => b.visible).toList(growable: false);

  PrintDocument copyWith({
    String? id,
    String? title,
    String? subtitle,
    List<PrintBlock>? blocks,
    PrintPageSetup? pageSetup,
    PrintPageChrome? chrome,
    PrintThemeData? theme,
    Map<String, Object?>? metadata,
  }) {
    return PrintDocument(
      id: id ?? this.id,
      title: title ?? this.title,
      subtitle: subtitle ?? this.subtitle,
      blocks: blocks ?? this.blocks,
      pageSetup: pageSetup ?? this.pageSetup,
      chrome: chrome ?? this.chrome,
      theme: theme ?? this.theme,
      metadata: metadata ?? this.metadata,
    );
  }
}

/// 批量多单据打印请求容器。
class PrintBatchDocument {
  const PrintBatchDocument({
    required this.title,
    required this.documents,
    this.separatePages = true,
  });

  final String title;
  final List<PrintDocument> documents;
  final bool separatePages;
}

/// 批量打印结果总体状态（设计级免疫 IO-05：严禁将残缺批次伪装为成功）。
enum BatchPrintStatus {
  /// 全部单据均成功渲染
  complete,

  /// 部分单据成功，部分单据失败（需明确向用户提示失败明细）
  partial,

  /// 全部单据均失败或列表为空
  failed,
}

/// 批量打印中的单条失败明细。
class BatchPrintItemFailure {
  const BatchPrintItemFailure({
    required this.documentId,
    required this.title,
    required this.index,
    required this.error,
    this.stackTrace,
  });

  final String documentId;
  final String title;
  final int index;
  final Object error;
  final StackTrace? stackTrace;

  @override
  String toString() =>
      'BatchPrintItemFailure(index=$index, id=$documentId, title=$title, error=$error)';
}

/// 批量打印结构化结果（严格免疫 IO-05）。
class BatchPrintResult {
  const BatchPrintResult({
    required this.status,
    required this.totalCount,
    required this.succeededIds,
    required this.failures,
    this.pdfBytes,
  });

  final BatchPrintStatus status;
  final int totalCount;
  final List<String> succeededIds;
  final List<BatchPrintItemFailure> failures;
  final Uint8List? pdfBytes;

  bool get isComplete => status == BatchPrintStatus.complete;
  bool get isPartial => status == BatchPrintStatus.partial;
  bool get isFailed => status == BatchPrintStatus.failed;
  bool get hasPdf => pdfBytes != null && pdfBytes!.isNotEmpty;
}
