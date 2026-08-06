import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../models/release_policy.dart';

/// インストール済みアプリの Version Name / Build Number を取得する（OPS-7 §11）。
///
/// - **UI から `PackageInfo` を直接呼ばない**（必ずこの DataSource 経由）
/// - 取得できないときは `buildNumber = null` を返す。
///   **不正な Build Number で強制更新しない**ための境界
/// - `AppConstants.appVersion` は表示用の定数であり、更新判定の正本にしない
class InstalledAppInfoDataSource {
  const InstalledAppInfoDataSource();

  /// 1 プロセスに 1 回だけ取得すればよいのでキャッシュする。
  static InstalledAppInfo? _cached;

  @visibleForTesting
  static void resetCacheForTest() => _cached = null;

  /// テストや mock モードのために差し替える。
  @visibleForTesting
  static void overrideForTest(InstalledAppInfo info) => _cached = info;

  Future<InstalledAppInfo> read() async {
    final cached = _cached;
    if (cached != null) return cached;

    final platform = currentPlatform();
    try {
      final info = await PackageInfo.fromPlatform();
      final resolved = InstalledAppInfo(
        versionName: info.version,
        buildNumber: parseBuildNumber(info.buildNumber),
        platform: platform,
      );
      _cached = resolved;
      return resolved;
    } catch (e) {
      // 取得できなくてもアプリを止めない。**強制更新もしない。**
      debugPrint('[release] package info unavailable: ${e.runtimeType}');
      final fallback = InstalledAppInfo(
        versionName: '',
        buildNumber: null,
        platform: platform,
      );
      _cached = fallback;
      return fallback;
    }
  }

  /// 実行中のプラットフォーム。Android / iOS 以外は `null`。
  static AppPlatform? currentPlatform() {
    if (kIsWeb) return null;
    try {
      if (Platform.isAndroid) return AppPlatform.android;
      if (Platform.isIOS) return AppPlatform.ios;
    } catch (_) {
      // テスト環境などで判定できない場合。
    }
    return null;
  }

  /// Build Number の文字列を整数へ変換する。
  ///
  /// **辞書順比較をしないため、整数にできない値は `null`**（＝判定に使わない）。
  @visibleForTesting
  static int? parseBuildNumber(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    // 先頭の 0 埋めや余分な空白は許すが、数字以外が混ざる値は捨てる。
    if (!RegExp(r'^\d{1,10}$').hasMatch(trimmed)) return null;
    final value = int.tryParse(trimmed);
    if (value == null || value < 1) return null;
    return value;
  }
}
