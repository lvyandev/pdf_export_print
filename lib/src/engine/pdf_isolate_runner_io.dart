import 'dart:isolate';

/// 当前运行平台是否支持后台 Isolate 执行 PDF 构建（Native 平台为 `true`）。
const bool pdfIsolateSupported = true;

/// 在 Native 后台 Isolate 中执行 PDF 构建任务，避免大表阻塞 UI 线程帧率。
Future<R> runPdfBuildTask<R>(Future<R> Function() task) {
  return Isolate.run<R>(task);
}
