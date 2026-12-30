/// 当前运行平台是否支持后台 Isolate 执行 PDF 构建（Web/Wasm 平台为 `false`）。
const bool pdfIsolateSupported = false;

/// Web/Wasm 平台先让出事件循环一帧（确保加载指示器渲染），随后在当前线程执行构建。
Future<R> runPdfBuildTask<R>(Future<R> Function() task) async {
  await Future<void>.delayed(Duration.zero);
  return task();
}
