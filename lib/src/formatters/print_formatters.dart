import 'dart:convert';

/// 字典项结构（支持平铺与树形子节点，`id` 与 `enCode` 双匹配）。
class PrintDictionaryEntry {
  const PrintDictionaryEntry({
    required this.id,
    required this.fullName,
    this.enCode,
    this.children = const <PrintDictionaryEntry>[],
  });

  final String id;
  final String? enCode;
  final String fullName;
  final List<PrintDictionaryEntry> children;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    if (enCode != null) 'enCode': enCode,
    'fullName': fullName,
    if (children.isNotEmpty)
      'children': children.map((PrintDictionaryEntry e) => e.toJson()).toList(),
  };

  factory PrintDictionaryEntry.fromJson(Map<String, dynamic> json) {
    final Object? rawChildren = json['children'];
    final List<PrintDictionaryEntry> parsedChildren = <PrintDictionaryEntry>[];
    if (rawChildren is List) {
      for (final Object? child in rawChildren) {
        if (child is Map<String, dynamic>) {
          parsedChildren.add(PrintDictionaryEntry.fromJson(child));
        } else if (child is Map) {
          parsedChildren.add(
            PrintDictionaryEntry.fromJson(Map<String, dynamic>.from(child)),
          );
        }
      }
    }
    return PrintDictionaryEntry(
      id: (json['id'] ?? json['value'] ?? json['enCode'] ?? '').toString(),
      enCode: json['enCode']?.toString() ?? json['code']?.toString(),
      fullName:
          (json['fullName'] ?? json['label'] ?? json['name'] ?? '').toString(),
      children: parsedChildren,
    );
  }
}

/// 财务、业务与模板通用格式化器集合。
///
/// 对标 PC 端 `useFormat.js` 与 WJC `junny-low-code` 5 大打印内置函数，并严格免疫 IO-03（保全 `0`/`false`）。
class PrintFormatters {
  PrintFormatters._();

  static const List<String> _cnDigits = <String>[
    '零',
    '壹',
    '贰',
    '叁',
    '肆',
    '伍',
    '陆',
    '柒',
    '捌',
    '玖',
  ];
  static const List<String> _cnRadices = <String>['', '拾', '佰', '仟'];
  static const List<String> _cnBigRadices = <String>['', '万', '亿', '兆'];

  static const Map<int, String> _approvalActions = <int, String>{
    0: '退回',
    1: '同意',
    2: '发起',
    3: '撤回',
    4: '终止',
    5: '指派',
    6: '后加签',
    7: '转办',
    8: '变更',
    9: '复活',
    10: '前加签',
    11: '挂起',
    12: '恢复',
    13: '转向',
  };

  /// 解析输入为有限数值；无法解析时返回 `null`。
  static num? tryParseNum(Object? value) {
    if (value == null) return null;
    if (value is num) {
      return value.isFinite ? value : null;
    }
    final String cleaned = value.toString().trim().replaceAll(',', '');
    if (cleaned.isEmpty) return null;
    final num? parsed = num.tryParse(cleaned);
    return (parsed != null && parsed.isFinite) ? parsed : null;
  }

  /// 千位分隔符格式化。
  ///
  /// - 严格保全 `0` -> `'0'`（指定 `decimals: 2` 时为 `'0.00'`）；
  /// - 未指定 [decimals] 时保留原小数位数；
  /// - 无法解析为数字时返回原始字符串（`null` 返回 `''`）。
  static String thousands(Object? value, {int? decimals}) {
    if (value == null) return '';
    final String rawStr = value.toString().trim();
    if (rawStr.isEmpty) return '';

    final num? parsed = tryParseNum(value);
    if (parsed == null) return rawStr;

    final int effectiveDecimals;
    if (decimals != null) {
      effectiveDecimals = decimals.clamp(0, 12);
    } else {
      final String normalized = rawStr.replaceAll(',', '');
      final int dot = normalized.indexOf('.');
      effectiveDecimals = dot == -1 ? 0 : (normalized.length - dot - 1).clamp(0, 12);
    }

    final bool isNegative = parsed < 0;
    final double absVal = parsed.abs().toDouble();
    final String fixed = absVal.toStringAsFixed(effectiveDecimals);
    final List<String> parts = fixed.split('.');
    final String intPart = parts[0].replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (Match _) => ',',
    );
    final String sign = (isNegative && absVal > 0) ? '-' : '';
    if (parts.length > 1 && parts[1].isNotEmpty) {
      return '$sign$intPart.${parts[1]}';
    }
    return '$sign$intPart';
  }

  /// 人民币金额大写转换（使用定点整数分运算，彻底消除浮点误差）。
  ///
  /// 示例：
  /// - `0` -> `'零元整'`
  /// - `100` -> `'壹佰元整'`
  /// - `10010.05` -> `'壹万零壹拾元零伍分'`
  /// - `-1234.56` -> `'负壹仟贰佰叁拾肆元伍角陆分'`
  static String amountInWords(Object? value) {
    if (value == null) return '';
    final String raw = value.toString().trim().replaceAll(',', '');
    if (raw.isEmpty) return '';

    final BigInt? cents = _parseToCents(raw);
    if (cents == null) return '';

    if (cents == BigInt.zero) {
      return '零元整';
    }

    final bool negative = cents.isNegative;
    final BigInt absCents = cents.abs();
    final BigInt yuan = absCents ~/ BigInt.from(100);
    final int subCents = (absCents % BigInt.from(100)).toInt();
    final int jiao = subCents ~/ 10;
    final int fen = subCents % 10;

    final StringBuffer buffer = StringBuffer();
    if (negative) {
      buffer.write('负');
    }

    if (yuan > BigInt.zero) {
      buffer.write(_convertIntegerToChinese(yuan));
      buffer.write('元');
    }

    if (jiao == 0 && fen == 0) {
      buffer.write('整');
    } else if (jiao > 0 && fen == 0) {
      buffer.write('${_cnDigits[jiao]}角整');
    } else if (jiao == 0 && fen > 0) {
      if (yuan > BigInt.zero) {
        buffer.write('零');
      }
      buffer.write('${_cnDigits[fen]}分');
    } else {
      buffer.write('${_cnDigits[jiao]}角${_cnDigits[fen]}分');
    }

    return buffer.toString();
  }

  static BigInt? _parseToCents(String cleaned) {
    final RegExpMatch? match = RegExp(
      r'^([+-]?)(\d+)(?:\.(\d+))?$',
    ).firstMatch(cleaned);
    if (match == null) {
      final num? fallback = num.tryParse(cleaned);
      if (fallback == null || !fallback.isFinite) return null;
      return _parseToCents(fallback.toStringAsFixed(2));
    }

    final bool negative = match.group(1) == '-';
    final BigInt intPart = BigInt.parse(match.group(2)!);
    final String fracRaw = match.group(3) ?? '';

    int fracCents = 0;
    int carry = 0;
    if (fracRaw.isNotEmpty) {
      final String padded = fracRaw.padRight(3, '0');
      fracCents = int.parse(padded.substring(0, 2));
      final int thirdDigit = int.parse(padded.substring(2, 3));
      if (thirdDigit >= 5) {
        fracCents += 1;
        if (fracCents >= 100) {
          fracCents -= 100;
          carry = 1;
        }
      }
    }

    final BigInt total =
        (intPart + BigInt.from(carry)) * BigInt.from(100) +
        BigInt.from(fracCents);
    return negative ? -total : total;
  }

  static String _convertIntegerToChinese(BigInt number) {
    final String digits = number.toString();
    final int len = digits.length;
    final StringBuffer out = StringBuffer();
    int zeroCount = 0;

    for (int i = 0; i < len; i++) {
      final int p = len - i - 1;
      final int digit = int.parse(digits[i]);
      final int quotient = p ~/ 4;
      final int modulus = p % 4;

      if (digit == 0) {
        zeroCount++;
      } else {
        if (zeroCount > 0) {
          out.write(_cnDigits[0]);
        }
        zeroCount = 0;
        out.write(_cnDigits[digit]);
        out.write(_cnRadices[modulus]);
      }

      if (modulus == 0 && zeroCount < 4) {
        if (quotient < _cnBigRadices.length) {
          out.write(_cnBigRadices[quotient]);
        }
        zeroCount = 0;
      }
    }

    return out.toString();
  }

  /// 中文万/亿金额换算（如 `125000` -> `'12.50万'`）。
  static String compactChineseAmount(Object? value, {int decimals = 2}) {
    final num? parsed = tryParseNum(value);
    if (parsed == null) return value?.toString() ?? '';
    final int d = decimals.clamp(0, 6);
    final double absVal = parsed.abs().toDouble();
    final String sign = parsed < 0 ? '-' : '';
    if (absVal >= 1e8) {
      return '$sign${(absVal / 1e8).toStringAsFixed(d)}亿';
    }
    if (absVal >= 1e4) {
      return '$sign${(absVal / 1e4).toStringAsFixed(d)}万';
    }
    return thousands(parsed, decimals: d);
  }

  /// 百分比/税率格式化。
  ///
  /// 当 [alreadyPercent] 为 `false`（默认）时按小数倍率乘以 100（如 `0.13` -> `'13.00%'`）；
  /// 为 `true` 时直接追加 `%`（如 `13` -> `'13.00%'`）。
  static String percentage(
    Object? value, {
    int decimals = 2,
    bool alreadyPercent = false,
  }) {
    final num? parsed = tryParseNum(value);
    if (parsed == null) return value?.toString() ?? '';
    final double scaled = alreadyPercent
        ? parsed.toDouble()
        : parsed.toDouble() * 100.0;
    return '${scaled.toStringAsFixed(decimals.clamp(0, 6))}%';
  }

  /// 日期时间格式化。
  ///
  /// 支持 [DateTime]、毫秒/秒时间戳、ISO-8601 字符串及 `yyyy-MM-dd HH:mm:ss` / `YYYY-MM-DD` 等大小写模板。
  static String formatDate(
    Object? value, {
    String pattern = 'yyyy-MM-dd HH:mm:ss',
  }) {
    if (value == null) return '';
    DateTime? dt;
    if (value is DateTime) {
      dt = value;
    } else if (value is int) {
      dt = _fromEpoch(value);
    } else if (value is num) {
      dt = _fromEpoch(value.toInt());
    } else {
      final String text = value.toString().trim();
      if (text.isEmpty) return '';
      final int? epoch = int.tryParse(text);
      if (epoch != null && text.length >= 10) {
        dt = _fromEpoch(epoch);
      } else {
        dt = DateTime.tryParse(text) ??
            DateTime.tryParse(text.replaceFirst(' ', 'T').replaceAll('/', '-'));
      }
      if (dt == null) return text;
    }

    final String effectivePattern =
        pattern.trim().isEmpty ? 'yyyy-MM-dd HH:mm:ss' : pattern.trim();

    String two(int n) => n.toString().padLeft(2, '0');
    String four(int n) => n.toString().padLeft(4, '0');

    return effectivePattern
        .replaceAll('YYYY', four(dt.year))
        .replaceAll('yyyy', four(dt.year))
        .replaceAll('MM', two(dt.month))
        .replaceAll('DD', two(dt.day))
        .replaceAll('dd', two(dt.day))
        .replaceAll('HH', two(dt.hour))
        .replaceAll('hh', two(dt.hour % 12 == 0 ? 12 : dt.hour % 12))
        .replaceAll('mm', two(dt.minute))
        .replaceAll('ss', two(dt.second));
  }

  static DateTime _fromEpoch(int epoch) {
    // 10 位及以下按秒处理，11 位及以上按毫秒处理
    if (epoch.abs() < 100000000000) {
      return DateTime.fromMillisecondsSinceEpoch(epoch * 1000);
    }
    return DateTime.fromMillisecondsSinceEpoch(epoch);
  }

  /// 手机号脱敏（如 `13812345678` -> `138****5678`）。
  static String maskPhone(Object? value) {
    final String raw = value?.toString().trim() ?? '';
    if (raw.length < 7) return raw;
    if (raw.length == 11) {
      return '${raw.substring(0, 3)}****${raw.substring(7)}';
    }
    final int prefix = (raw.length / 3).floor();
    final int suffix = (raw.length / 3).floor();
    final int hidden = raw.length - prefix - suffix;
    return '${raw.substring(0, prefix)}${'*' * hidden}${raw.substring(raw.length - suffix)}';
  }

  /// 身份证号脱敏（保留前 6 位与后 4 位）。
  static String maskIdCard(Object? value) {
    final String raw = value?.toString().trim() ?? '';
    if (raw.length <= 10) return raw;
    return '${raw.substring(0, 6)}${'*' * (raw.length - 10)}${raw.substring(raw.length - 4)}';
  }

  /// 姓名脱敏（2 字隐藏末字，3 字及以上保留首尾）。
  static String maskName(Object? value) {
    final String raw = value?.toString().trim() ?? '';
    final List<int> runes = raw.runes.toList();
    if (runes.length <= 1) return raw;
    if (runes.length == 2) {
      return '${String.fromCharCode(runes.first)}*';
    }
    return '${String.fromCharCode(runes.first)}'
        '${'*' * (runes.length - 2)}'
        '${String.fromCharCode(runes.last)}';
  }

  /// 数据字典翻译（`id` 与 `enCode` 双匹配 + 支持 JSON 数组多选 + 树形拍平 + 未命中回退原值）。
  static String resolveDictionary(
    Object? value,
    List<PrintDictionaryEntry> entries,
  ) {
    if (value == null) return '';
    final List<PrintDictionaryEntry> flat = _flattenDictionary(entries);
    if (flat.isEmpty) {
      return _normalizeScalar(value);
    }

    String resolveSingle(String token) {
      for (final PrintDictionaryEntry item in flat) {
        if (item.id == token || (item.enCode != null && item.enCode == token)) {
          return item.fullName;
        }
      }
      return token;
    }

    final List<String>? multi = _tryExtractMultiTokens(value);
    if (multi != null) {
      return multi.map(resolveSingle).join(',');
    }

    final String single = _normalizeScalar(value);
    if (single.isEmpty) return '';
    return resolveSingle(single);
  }

  static List<PrintDictionaryEntry> _flattenDictionary(
    List<PrintDictionaryEntry> entries,
  ) {
    final List<PrintDictionaryEntry> out = <PrintDictionaryEntry>[];
    void walk(List<PrintDictionaryEntry> list) {
      for (final PrintDictionaryEntry item in list) {
        out.add(item);
        if (item.children.isNotEmpty) {
          walk(item.children);
        }
      }
    }

    walk(entries);
    return out;
  }

  /// 静态选项映射解析（如 `"1:是,0:否"`，支持 JSON 数组多选与 `0`/`false` 语义保全）。
  static String resolveStaticOptions(Object? value, String mapping) {
    if (value == null) return '';
    final String normalizedMapping = mapping.trim();
    if (normalizedMapping.isEmpty) return _normalizeScalar(value);

    final Map<String, String> pairs = <String, String>{};
    for (final String segment in normalizedMapping.split(',')) {
      final int colon = segment.indexOf(':');
      if (colon > 0) {
        final String k = segment.substring(0, colon).trim();
        final String v = segment.substring(colon + 1).trim();
        pairs[k] = v;
      }
    }
    if (pairs.isEmpty) return _normalizeScalar(value);

    String resolveSingle(String token) => pairs[token] ?? token;

    final List<String>? multi = _tryExtractMultiTokens(value);
    if (multi != null) {
      return multi.map(resolveSingle).join(',');
    }
    final String single = _normalizeScalar(value);
    if (single.isEmpty) return '';
    return resolveSingle(single);
  }

  static String _normalizeScalar(Object? value) {
    if (value == null) return '';
    if (value is bool) return value ? 'true' : 'false';
    if (value is num) return value == 0 ? '0' : value.toString();
    return value.toString().trim();
  }

  static List<String>? _tryExtractMultiTokens(Object? value) {
    if (value is Iterable) {
      return value
          .where((Object? e) => e != null)
          .map(_normalizeScalar)
          .where((String s) => s.isNotEmpty)
          .toList();
    }
    if (value is String) {
      final String trimmed = value.trim();
      if (trimmed.startsWith('[') && trimmed.endsWith(']')) {
        try {
          final Object? decoded = jsonDecode(trimmed);
          if (decoded is List) {
            return decoded
                .where((Object? e) => e != null)
                .map(_normalizeScalar)
                .where((String s) => s.isNotEmpty)
                .toList();
          }
        } catch (_) {
          return null;
        }
      }
    }
    return null;
  }

  /// 审批动作状态码映射（完整对齐 WJC 0–13 执行动作语义）。
  static String approvalActionLabel(Object? statusCode) {
    if (statusCode == null) return '';
    if (statusCode is int) {
      return _approvalActions[statusCode] ?? '';
    }
    if (statusCode is num) {
      return _approvalActions[statusCode.toInt()] ?? '';
    }
    final String str = statusCode.toString().trim();
    final int? parsed = int.tryParse(str);
    if (parsed != null) {
      return _approvalActions[parsed] ?? '';
    }
    return str;
  }

  static final RegExp _midnightDateRegex = RegExp(
    r'^(\d{4}[-/]\d{1,2}[-/]\d{1,2})[ T]00:00:00(?:\.0+)?$',
  );
  static final RegExp _numericDisplayRegex = RegExp(
    r'^[+-]?[¥￥$€£]?\s*\d{1,3}(?:,\d{3})*(?:\.\d+)?%?$|^[-+]?[¥￥$€£]?\s*\d+(?:\.\d+)?%?$',
  );
  static final RegExp _dateLikeDisplayRegex = RegExp(
    r'^\d{4}[-/]\d{1,2}[-/]\d{1,2}(?:[ T]\d{2}:\d{2}(?::\d{2})?)?$',
  );

  /// 清理纯日期字符串末尾冗余的 `00:00:00` 午夜时分秒（非午夜真实时刻原样保留）。
  static String cleanDateDisplay(String text) {
    final String trimmed = text.trim();
    if (trimmed.isEmpty) return text;
    final RegExpMatch? m = _midnightDateRegex.firstMatch(trimmed);
    return m != null ? m.group(1)! : text;
  }

  /// 判断展示文本是否为纯数值/货币/百分比格式（如 `-1,220`、`1,151.89`、`6%`、`0`）。
  static bool isNumericDisplayText(String text) {
    final String trimmed = text.trim();
    if (trimmed.isEmpty) return false;
    return _numericDisplayRegex.hasMatch(trimmed);
  }

  /// 判断展示文本是否为标准日期/日期时间格式（如 `2026-12-17` 或 `2026-12-17 14:30:00`）。
  static bool isDateDisplayText(String text) {
    final String trimmed = text.trim();
    if (trimmed.isEmpty) return false;
    return _dateLikeDisplayRegex.hasMatch(trimmed);
  }

  /// 判断列标题是否属于标识符/非累加类字段（编号、单号、卡号、账号、经办人、电话等，不应右对齐数值化或求和）。
  static bool isIdentifierColumnTitle(String title) {
    final String t = title.trim().toLowerCase();
    if (t.isEmpty) return false;
    const List<String> markers = <String>[
      '编号',
      '单号',
      '编码',
      '卡号',
      '账号',
      '联行号',
      '序号',
      '经办人',
      '操作人',
      '填报人',
      '电话',
      '手机',
      '身份证',
      '税号',
      '邮编',
      'code',
      'no.',
      'id',
      'phone',
    ];
    for (final String m in markers) {
      if (t.contains(m)) return true;
    }
    return false;
  }

  /// 判断列标题是否适合在「明细自动合计」中参与求和（仅累加数量/金额/税额/支付等，严禁对单价/税率/结算价/编号求和）。
  static bool isAdditiveFinancialColumnTitle(String title) {
    final String t = title.trim().toLowerCase();
    if (t.isEmpty || isIdentifierColumnTitle(t)) return false;
    const List<String> excludes = <String>[
      '单价',
      '结算价',
      '市场价',
      '合同价',
      '税率',
      '比例',
      '占比',
      '折扣',
      '系数',
      '%',
      '日期',
      '时间',
      '年份',
      '月份',
      'rate',
      'price',
    ];
    for (final String ex in excludes) {
      if (t.contains(ex)) return false;
    }
    const List<String> includes = <String>[
      '金额',
      '总额',
      '税额',
      '小计',
      '合计',
      '数量',
      '扣款',
      '扣减',
      '实付',
      '已付',
      '未付',
      '支付',
      '付款',
      '收款',
      '费用',
      '价款',
      '重量',
      '面积',
      '体积',
      'amount',
      'total',
      'qty',
      'quantity',
      'tax',
    ];
    for (final String inc in includes) {
      if (t.contains(inc)) return true;
    }
    return false;
  }

  /// 判断列标题是否为纯数量/计数类列（全整数时合计不强补 `.00`）。
  static bool isQuantityColumnTitle(String title) {
    final String t = title.trim().toLowerCase();
    const List<String> qtyMarkers = <String>[
      '数量',
      '件数',
      '人数',
      '条数',
      '套数',
      '台数',
      'qty',
      'quantity',
      'count',
    ];
    for (final String m in qtyMarkers) {
      if (t.contains(m)) return true;
    }
    return false;
  }

  /// 判断列标题是否属于叙述/文本说明类列（即使单元格填了纯数字测试文本如 `"1"` 也不应按财务数值右对齐）。
  static bool isTextualColumnTitle(String title) {
    final String t = title.trim().toLowerCase();
    if (t.isEmpty) return false;
    const List<String> markers = <String>[
      '意见',
      '说明',
      '备注',
      '描述',
      '原因',
      '内容',
      '名称',
      '摘要',
      '地址',
      '规格',
      '型号',
      '品牌',
      '单位',
      '类别',
      '来源',
      '节点',
      '动作',
      '状态',
      'opinion',
      'comment',
      'remark',
      'note',
      'desc',
      'name',
      'reason',
    ];
    for (final String m in markers) {
      if (t.contains(m)) return true;
    }
    return false;
  }

  /// 计算字符串视觉宽度（以单个汉字 `1.0` 为基准，粗体中文按 `1.12` 估算防宽列低估）。
  static double estimateTextWidthPt(
    String text,
    double fontSize, {
    bool bold = false,
  }) {
    final double cjkFactor = bold ? 1.12 : 1.02;
    final double asciiFactor = bold ? 0.62 : 0.56;
    double units = 0;
    for (final int rune in text.runes) {
      units += rune > 0x7F ? cjkFactor : asciiFactor;
    }
    return units * fontSize;
  }

  /// 智能表头断行：避免在窄列中出现孤立右括号 `)` 或末行单字挂尾（如 `所属成本结\n构`、`税率(%\n)`）。
  static String smartWrapHeader(
    String title, {
    required double availablePt,
    required double fontSize,
    bool bold = true,
  }) {
    final String clean = title.trim();
    if (clean.isEmpty || clean.contains('\n') || availablePt <= 0) {
      return title;
    }
    // 放得下 1 行时绝不人为折行
    if (estimateTextWidthPt(clean, fontSize, bold: bold) <=
        availablePt * 0.90) {
      return clean;
    }

    // 1. 优先在半角/全角左括号前断行（如 `单价(含税)` -> `单价\n(含税)`、`税率(%)` -> `税率\n(%)`）
    final int parenIdx = clean.indexOf(RegExp(r'[\(（]'));
    if (parenIdx >= 2 && parenIdx < clean.length - 1) {
      final String head = clean.substring(0, parenIdx).trimRight();
      final String tail = clean.substring(parenIdx).trimLeft();
      if (head.isNotEmpty && tail.isNotEmpty) {
        return '$head\n$tail';
      }
    }

    // 2. 含斜杠 `/` 时在最接近视觉中点的 `/` 后断行（如 `描述/规格/特征` -> `描述/\n规格/特征`）
    if (clean.contains('/')) {
      final List<int> slashIndices = <int>[];
      for (int i = 1; i < clean.length - 1; i++) {
        if (clean[i] == '/') slashIndices.add(i);
      }
      if (slashIndices.isNotEmpty) {
        final double target = clean.length / 2.0;
        int bestSlash = slashIndices.first;
        double bestDist = (bestSlash + 1 - target).abs();
        for (final int idx in slashIndices) {
          final double dist = (idx + 1 - target).abs();
          if (dist < bestDist) {
            bestDist = dist;
            bestSlash = idx;
          }
        }
        final String left = clean.substring(0, bestSlash + 1);
        final String right = clean.substring(bestSlash + 1);
        if (right.length >= 2) {
          return '$left\n$right';
        }
      }
    }

    // 3. 纯文本无法单行容纳时，主动做均衡两行切分（避免受字体度量 ±1 字漂移导致自然折行留下孤字）
    final List<int> runes = clean.runes.toList();
    if (runes.length >= 4 && !clean.contains(' ')) {
      int splitAt = (runes.length / 2).ceil();
      // 6 字表头在首行放得下 4 字时优先拆为 4+2 偶数词界（如「所属成本\n结构」「成本结构\n编号」）
      if (runes.length == 6) {
        final String firstFour = String.fromCharCodes(runes.sublist(0, 4));
        if (estimateTextWidthPt(firstFour, fontSize, bold: bold) <=
            availablePt * 0.96) {
          splitAt = 4;
        }
      }
      if (splitAt >= 2 && runes.length - splitAt >= 2) {
        final String first = String.fromCharCodes(runes.sublist(0, splitAt));
        final String second = String.fromCharCodes(runes.sublist(splitAt));
        return '$first\n$second';
      }
    }

    return clean;
  }
}
