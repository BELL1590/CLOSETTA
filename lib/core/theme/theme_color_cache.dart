import 'package:shared_preferences/shared_preferences.dart';

import 'app_theme_color.dart';

/// 前回選んだテーマカラーの補助キャッシュ（Phase 5.25.1）。
/// Supabase の users.theme_color が「正」。これはプロフィール取得前の起動画面を
/// 前回色で表示するための SharedPreferences キャッシュ。
class ThemeColorCache {
  static const String key = 'last_theme_color';

  const ThemeColorCache();

  /// 保存済みの色を返す。未保存・未知値は closettaPink。
  Future<AppThemeColor> readLastThemeColor() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return AppThemeColor.fromValue(prefs.getString(key));
    } catch (_) {
      return AppThemeColor.closettaPink;
    }
  }

  Future<void> saveLastThemeColor(AppThemeColor color) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(key, color.value);
    } catch (_) {
      // 補助キャッシュのため、保存失敗はユーザーに通知しない。
    }
  }

  Future<void> clearLastThemeColor() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(key);
    } catch (_) {}
  }
}
