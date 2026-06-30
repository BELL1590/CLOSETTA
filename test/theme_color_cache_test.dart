import 'package:closetta/core/theme/app_theme_color.dart';
import 'package:closetta/core/theme/theme_color_cache.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Phase 5.25.1：テーマカラーの SharedPreferences キャッシュ。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const cache = ThemeColorCache();

  test('未保存なら closettaPink', () async {
    SharedPreferences.setMockInitialValues({});
    expect(await cache.readLastThemeColor(), AppThemeColor.closettaPink);
  });

  test('closetta_pink を読む', () async {
    SharedPreferences.setMockInitialValues({'last_theme_color': 'closetta_pink'});
    expect(await cache.readLastThemeColor(), AppThemeColor.closettaPink);
  });

  test('mint を読む', () async {
    SharedPreferences.setMockInitialValues({'last_theme_color': 'mint'});
    expect(await cache.readLastThemeColor(), AppThemeColor.mint);
  });

  test('lavender を読む', () async {
    SharedPreferences.setMockInitialValues({'last_theme_color': 'lavender'});
    expect(await cache.readLastThemeColor(), AppThemeColor.lavender);
  });

  test('未知値は closettaPink', () async {
    SharedPreferences.setMockInitialValues({'last_theme_color': 'neon'});
    expect(await cache.readLastThemeColor(), AppThemeColor.closettaPink);
  });

  test('saveLastThemeColor で保存され、読み戻せる', () async {
    SharedPreferences.setMockInitialValues({});
    await cache.saveLastThemeColor(AppThemeColor.mochaBrown);
    expect(await cache.readLastThemeColor(), AppThemeColor.mochaBrown);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('last_theme_color'), 'mocha_brown');
  });

  test('clearLastThemeColor で削除され、既定へ戻る', () async {
    SharedPreferences.setMockInitialValues({'last_theme_color': 'mint'});
    await cache.clearLastThemeColor();
    expect(await cache.readLastThemeColor(), AppThemeColor.closettaPink);
  });
}
