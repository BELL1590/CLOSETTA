import 'package:shared_preferences/shared_preferences.dart';

import 'app_design_theme.dart';

/// 前回選んだデザインスキンの補助キャッシュ（Phase UI-7A）。
/// Supabase の users.design_theme が「正」。これは認証前（ログイン・
/// オンボーディング）の画面を前回スキンで表示するための SharedPreferences
/// キャッシュ。未保存・未知値は既定（standard）のまま変更しない。
class DesignThemeCache {
  static const String key = 'last_design_theme';

  const DesignThemeCache();

  /// 保存済みのスキンを返す。未保存・未知値は standard。
  Future<AppDesignTheme> readLastDesignTheme() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return AppDesignTheme.fromValue(prefs.getString(key));
    } catch (_) {
      return AppDesignTheme.standard;
    }
  }

  Future<void> saveLastDesignTheme(AppDesignTheme theme) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(key, theme.value);
    } catch (_) {
      // 補助キャッシュのため、保存失敗はユーザーに通知しない。
    }
  }

  Future<void> clearLastDesignTheme() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(key);
    } catch (_) {}
  }
}
