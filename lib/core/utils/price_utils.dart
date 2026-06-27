import 'package:intl/intl.dart';

/// 価格表示ユーティリティ
class PriceUtils {
  static final _yen = NumberFormat('#,##0', 'ja_JP');

  /// 1234567 -> "¥1,234,567"
  static String yen(num? value) {
    if (value == null) return '—';
    return '¥${_yen.format(value)}';
  }

  /// 入力文字列を整数価格にパース（カンマ・全角・円記号許容）
  static int? parse(String? input) {
    if (input == null) return null;
    final normalized = input
        .replaceAll(',', '')
        .replaceAll('¥', '')
        .replaceAll('円', '')
        .replaceAll('　', '')
        .trim();
    if (normalized.isEmpty) return null;
    return int.tryParse(normalized);
  }
}
