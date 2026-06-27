import 'package:intl/intl.dart';

/// 日付ユーティリティ
class AppDateUtils {
  static final _ymd = DateFormat('yyyy/M/d');
  static final _md = DateFormat('M/d');
  static final _ymdJa = DateFormat('yyyy年M月d日');

  static String ymd(DateTime? d) => d == null ? '—' : _ymd.format(d);
  static String md(DateTime? d) => d == null ? '—' : _md.format(d);
  static String ymdJa(DateTime? d) => d == null ? '—' : _ymdJa.format(d);

  /// ISO日付文字列（yyyy-MM-dd）。null安全。
  static String? toIsoDate(DateTime? d) =>
      d?.toIso8601String().split('T').first;

  static DateTime? parse(dynamic v) =>
      (v is String && v.isNotEmpty) ? DateTime.tryParse(v) : null;

  /// 「3日前」のような相対表記
  static String relative(DateTime? d) {
    if (d == null) return '—';
    final diff = DateTime.now().difference(d).inDays;
    if (diff <= 0) return '今日';
    if (diff == 1) return '昨日';
    if (diff < 7) return '$diff日前';
    if (diff < 30) return '${(diff / 7).floor()}週間前';
    return md(d);
  }
}
