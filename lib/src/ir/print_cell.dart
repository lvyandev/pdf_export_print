import 'dart:typed_data';

import '../formatters/print_formatters.dart';
import 'print_page_chrome.dart';

/// 原生矢量条码类型（复用 `package:pdf` 原生 `pw.BarcodeWidget`）。
enum PrintBarcodeType {
  qrCode,
  code128,
}

/// 二维码 / 一维码规格。
class PrintBarcodeSpec {
  const PrintBarcodeSpec({
    required this.type,
    required this.data,
    this.width = 64,
    this.height = 64,
    this.drawText = false,
  });

  const PrintBarcodeSpec.qr(
    String data, {
    double size = 64,
  }) : this(
         type: PrintBarcodeType.qrCode,
         data: data,
         width: size,
         height: size,
         drawText: false,
       );

  const PrintBarcodeSpec.code128(
    String data, {
    double width = 120,
    double height = 40,
    bool drawText = true,
  }) : this(
         type: PrintBarcodeType.code128,
         data: data,
         width: width,
         height: height,
         drawText: drawText,
       );

  final PrintBarcodeType type;
  final String data;
  final double width;
  final double height;
  final bool drawText;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'type': type.name,
    'data': data,
    'width': width,
    'height': height,
    'drawText': drawText,
  };

  factory PrintBarcodeSpec.fromJson(Map<String, dynamic> json) {
    return PrintBarcodeSpec(
      type: PrintBarcodeType.values.firstWhere(
        (PrintBarcodeType e) => e.name == json['type'],
        orElse: () => PrintBarcodeType.qrCode,
      ),
      data: json['data']?.toString() ?? '',
      width: (json['width'] as num?)?.toDouble() ?? 64,
      height: (json['height'] as num?)?.toDouble() ?? 64,
      drawText: json['drawText'] as bool? ?? false,
    );
  }
}

/// 图片来源描述（支持远程 URL、Data URI、打包资源路径或内存字节）。
class PrintImageSource {
  const PrintImageSource({
    this.url,
    this.bytes,
    this.name,
    this.width,
    this.height,
    this.altText,
  });

  const PrintImageSource.url(
    String url, {
    String? name,
    double? width,
    double? height,
    String? altText,
  }) : this(
         url: url,
         name: name,
         width: width,
         height: height,
         altText: altText,
       );

  const PrintImageSource.bytes(
    Uint8List bytes, {
    String? name,
    double? width,
    double? height,
    String? altText,
  }) : this(
         bytes: bytes,
         name: name,
         width: width,
         height: height,
         altText: altText,
       );

  final String? url;
  final Uint8List? bytes;
  final String? name;
  final double? width;
  final double? height;
  final String? altText;

  bool get hasSource =>
      (bytes != null && bytes!.isNotEmpty) ||
      (url != null && url!.trim().isNotEmpty);

  Map<String, dynamic> toJson() => <String, dynamic>{
    if (url != null) 'url': url,
    if (name != null) 'name': name,
    if (width != null) 'width': width,
    if (height != null) 'height': height,
    if (altText != null) 'altText': altText,
  };

  factory PrintImageSource.fromJson(Map<String, dynamic> json) {
    return PrintImageSource(
      url: json['url']?.toString(),
      name: json['name']?.toString(),
      width: (json['width'] as num?)?.toDouble(),
      height: (json['height'] as num?)?.toDouble(),
      altText: json['altText']?.toString(),
    );
  }
}

/// 附件条目（用于图片画廊与非图片附件清单）。
class PrintAttachmentItem {
  const PrintAttachmentItem({
    required this.name,
    this.url,
    this.sizeBytes,
    this.mimeType,
    this.bytes,
    bool? isImage,
  }) : _isImageOverride = isImage;

  final String name;
  final String? url;
  final int? sizeBytes;
  final String? mimeType;
  final Uint8List? bytes;
  final bool? _isImageOverride;

  static const Set<String> _imageExtensions = <String>{
    'png',
    'jpg',
    'jpeg',
    'webp',
    'gif',
    'bmp',
    'svg',
  };

  /// 是否应作为图片附件渲染。
  bool get isImage {
    if (_isImageOverride != null) return _isImageOverride;
    final String? mime = mimeType?.toLowerCase();
    if (mime != null && mime.startsWith('image/')) {
      return true;
    }
    final String probe = (url != null && url!.trim().isNotEmpty) ? url! : name;
    final String lower = probe.trim().toLowerCase();
    if (lower.startsWith('data:image/')) {
      return true;
    }
    final String path = Uri.tryParse(lower)?.path ?? lower;
    final int dot = path.lastIndexOf('.');
    if (dot != -1 && dot < path.length - 1) {
      return _imageExtensions.contains(path.substring(dot + 1));
    }
    return false;
  }

  /// 转换为 [PrintImageSource]。
  PrintImageSource toImageSource() => PrintImageSource(
    url: url,
    bytes: bytes,
    name: name,
    altText: name,
  );

  /// 人类可读的文件体积。
  String get formattedSize {
    final int? size = sizeBytes ?? bytes?.length;
    if (size == null || size < 0) return '';
    if (size < 1024) return '$size B';
    if (size < 1024 * 1024) {
      return '${(size / 1024).toStringAsFixed(1)} KB';
    }
    return '${(size / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'name': name,
    if (url != null) 'url': url,
    if (sizeBytes != null) 'sizeBytes': sizeBytes,
    if (mimeType != null) 'mimeType': mimeType,
    if (_isImageOverride != null) 'isImage': _isImageOverride,
  };

  factory PrintAttachmentItem.fromJson(Map<String, dynamic> json) {
    String? pickNonEmpty(List<String> keys) {
      for (final String key in keys) {
        final Object? raw = json[key];
        if (raw != null) {
          final String trimmed = raw.toString().trim();
          if (trimmed.isNotEmpty) return trimmed;
        }
      }
      return null;
    }

    int? pickSize(List<String> keys) {
      for (final String key in keys) {
        final Object? raw = json[key];
        if (raw is num) return raw.toInt();
        if (raw is String) {
          final int? parsed = int.tryParse(raw.trim());
          if (parsed != null) return parsed;
        }
      }
      return null;
    }

    return PrintAttachmentItem(
      name: pickNonEmpty(const <String>[
            'name',
            'fileName',
            'originalName',
            'fileKey',
          ]) ??
          '未命名附件',
      url: pickNonEmpty(const <String>[
        'url',
        'fileUrl',
        'downloadUrl',
        'previewUrl',
      ]),
      sizeBytes: pickSize(const <String>['sizeBytes', 'fileSize', 'size']),
      mimeType: pickNonEmpty(const <String>['mimeType', 'contentType']),
      isImage: json['isImage'] as bool?,
    );
  }
}

/// 富文本内联片段（仅用于显式富文本/编译后段落）。
class PrintRichSpan {
  const PrintRichSpan({
    required this.text,
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.lineThrough = false,
    this.fontSize,
    this.colorHex,
    this.backgroundColorHex,
  });

  final String text;
  final bool bold;
  final bool italic;
  final bool underline;
  final bool lineThrough;
  final double? fontSize;
  final String? colorHex;
  final String? backgroundColorHex;

  PrintRichSpan copyWith({
    String? text,
    bool? bold,
    bool? italic,
    bool? underline,
    bool? lineThrough,
    double? fontSize,
    String? colorHex,
    String? backgroundColorHex,
  }) {
    return PrintRichSpan(
      text: text ?? this.text,
      bold: bold ?? this.bold,
      italic: italic ?? this.italic,
      underline: underline ?? this.underline,
      lineThrough: lineThrough ?? this.lineThrough,
      fontSize: fontSize ?? this.fontSize,
      colorHex: colorHex ?? this.colorHex,
      backgroundColorHex: backgroundColorHex ?? this.backgroundColorHex,
    );
  }
}

/// 强类型单元格值（密封类）。
///
/// 设计安全不变量：
/// - **IO-03**：[PrintTextCell.fromDynamic] 与 [PrintNumberCell] 严格保全 `0` 与 `false` 语义，绝不按 falsy 吞为空白；
/// - **IO-04**：[PrintTextCell] 始终按纯文本绘制，绝不解析 HTML 标签。
sealed class PrintCellValue {
  const PrintCellValue();

  /// 纯文本摘要（用于宽度估算、测试断言与搜索）。
  String get plainText;
}

/// 纯文本单元格（严禁解释 HTML，免疫 IO-04）。
final class PrintTextCell extends PrintCellValue {
  const PrintTextCell(
    this.text, {
    this.alignment,
    this.bold = false,
    this.colorHex,
  });

  /// 从任意动态业务值安全构造文本单元格（免疫 IO-03：`0` -> `'0'`，`false` -> `'否'`/`'false'`）。
  factory PrintTextCell.fromDynamic(
    Object? value, {
    String trueText = '是',
    String falseText = '否',
    bool preserveBoolLiteral = false,
    String emptyText = '',
    PrintTextAlignment? alignment,
    bool bold = false,
    String? colorHex,
  }) {
    if (value == null) {
      return PrintTextCell(
        emptyText,
        alignment: alignment,
        bold: bold,
        colorHex: colorHex,
      );
    }
    if (value is bool) {
      return PrintTextCell(
        preserveBoolLiteral
            ? (value ? 'true' : 'false')
            : (value ? trueText : falseText),
        alignment: alignment,
        bold: bold,
        colorHex: colorHex,
      );
    }
    if (value is num) {
      if (value == 0) {
        return PrintTextCell(
          '0',
          alignment: alignment,
          bold: bold,
          colorHex: colorHex,
        );
      }
      return PrintTextCell(
        value.toString(),
        alignment: alignment,
        bold: bold,
        colorHex: colorHex,
      );
    }
    if (value is Iterable) {
      final List<String> parts = <String>[];
      for (final Object? item in value) {
        if (item == null) continue;
        final String text = PrintTextCell.fromDynamic(
          item,
          trueText: trueText,
          falseText: falseText,
          preserveBoolLiteral: preserveBoolLiteral,
        ).text;
        if (text.isNotEmpty) {
          parts.add(text);
        }
      }
      return PrintTextCell(
        parts.isEmpty ? emptyText : parts.join(', '),
        alignment: alignment,
        bold: bold,
        colorHex: colorHex,
      );
    }
    final String str = value.toString();
    return PrintTextCell(
      str.isEmpty ? emptyText : str,
      alignment: alignment,
      bold: bold,
      colorHex: colorHex,
    );
  }

  final String text;
  final PrintTextAlignment? alignment;
  final bool bold;
  final String? colorHex;

  @override
  String get plainText => text;
}

/// 数值/金额单元格（默认右对齐，严格保全 `0` 语义）。
final class PrintNumberCell extends PrintCellValue {
  const PrintNumberCell(
    this.value, {
    this.formattedText,
    this.decimals,
    this.useThousandsSeparator = false,
    this.prefix,
    this.suffix,
    this.emptyText = '',
    this.alignment = PrintTextAlignment.right,
    this.bold = false,
    this.colorHex,
  });

  final num? value;
  final String? formattedText;
  final int? decimals;
  final bool useThousandsSeparator;
  final String? prefix;
  final String? suffix;
  final String emptyText;
  final PrintTextAlignment alignment;
  final bool bold;
  final String? colorHex;

  String resolveDisplayText() {
    if (formattedText != null) {
      return formattedText!;
    }
    final num? raw = value;
    if (raw == null) {
      return emptyText;
    }
    String body;
    if (useThousandsSeparator) {
      body = PrintFormatters.thousands(raw, decimals: decimals);
    } else if (decimals != null) {
      body = raw.toStringAsFixed(decimals!);
    } else if (raw == 0) {
      body = '0';
    } else {
      body = raw.toString();
    }
    return '${prefix ?? ''}$body${suffix ?? ''}';
  }

  @override
  String get plainText => resolveDisplayText();
}

/// 图片集合单元格（支持单图或多图横向排布）。
final class PrintImageCell extends PrintCellValue {
  const PrintImageCell(
    this.images, {
    this.maxWidth,
    this.maxHeight = 72,
    this.spacing = 4,
    this.placeholderText = '[图片]',
    this.alignment = PrintTextAlignment.left,
  });

  final List<PrintImageSource> images;
  final double? maxWidth;
  final double maxHeight;
  final double spacing;
  final String placeholderText;
  final PrintTextAlignment alignment;

  @override
  String get plainText => images.isEmpty ? '' : placeholderText;
}

/// 手写签名单元格。
final class PrintSignatureCell extends PrintCellValue {
  const PrintSignatureCell(
    this.image, {
    this.signerName,
    this.maxWidth = 84,
    this.maxHeight = 32,
  });

  final PrintImageSource? image;
  final String? signerName;
  final double maxWidth;
  final double maxHeight;

  @override
  String get plainText => signerName ?? '';
}

/// 原生矢量二维码 / 条码单元格。
final class PrintBarcodeCell extends PrintCellValue {
  const PrintBarcodeCell(
    this.spec, {
    this.alignment = PrintTextAlignment.center,
  });

  final PrintBarcodeSpec spec;
  final PrintTextAlignment alignment;

  @override
  String get plainText => spec.data;
}

/// 附件名称清单单元格。
final class PrintAttachmentListCell extends PrintCellValue {
  const PrintAttachmentListCell(this.items);

  final List<PrintAttachmentItem> items;

  @override
  String get plainText => items
      .map(
        (PrintAttachmentItem e) =>
            e.formattedSize.isEmpty ? e.name : '${e.name} (${e.formattedSize})',
      )
      .join('\n');
}

/// 内联富文本片段单元格（用于编译后的 HTML 单元格或强调文案）。
final class PrintRichSpanCell extends PrintCellValue {
  const PrintRichSpanCell(
    this.spans, {
    this.alignment,
  });

  final List<PrintRichSpan> spans;
  final PrintTextAlignment? alignment;

  @override
  String get plainText => spans.map((PrintRichSpan s) => s.text).join();
}
