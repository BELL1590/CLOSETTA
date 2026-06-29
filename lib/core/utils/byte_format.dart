/// バイト数を人間が読みやすい単位へ整形する。
class ByteFormat {
  const ByteFormat._();

  static const int _kb = 1024;
  static const int _mb = 1024 * 1024;
  static const int _gb = 1024 * 1024 * 1024;

  /// 例: 0 → '0 MB'、42_300_000 → '40.3 MB'、5_368_709_120 → '5.0 GB'
  static String human(int bytes) {
    if (bytes >= _gb) {
      return '${(bytes / _gb).toStringAsFixed(1)} GB';
    }
    if (bytes >= _mb) {
      return '${(bytes / _mb).toStringAsFixed(1)} MB';
    }
    if (bytes >= _kb) {
      return '${(bytes / _kb).toStringAsFixed(0)} KB';
    }
    return '$bytes B';
  }
}
