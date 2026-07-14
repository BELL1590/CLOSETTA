import 'package:closetta/core/providers.dart';
import 'package:closetta/core/theme/app_design_theme.dart';
import 'package:closetta/core/theme/design_theme_cache.dart';
import 'package:closetta/data/models/user_profile.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Phase UI-7A：認証前のスキン決定（ローカルキャッシュ → users.design_theme → standard）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('DesignThemeCache', () {
    test('保存 → 読み出しのラウンドトリップ', () async {
      SharedPreferences.setMockInitialValues({});
      const cache = DesignThemeCache();
      await cache.saveLastDesignTheme(AppDesignTheme.closettaRose);
      expect(await cache.readLastDesignTheme(), AppDesignTheme.closettaRose);
    });

    test('未保存・未知値は standard', () async {
      SharedPreferences.setMockInitialValues({});
      const cache = DesignThemeCache();
      expect(await cache.readLastDesignTheme(), AppDesignTheme.standard);

      SharedPreferences.setMockInitialValues(
          {DesignThemeCache.key: 'weird-skin'});
      expect(await cache.readLastDesignTheme(), AppDesignTheme.standard);
    });
  });

  group('designThemeProvider の優先順位', () {
    test('プロフィール未取得（認証前）はキャッシュのスキンを使う', () async {
      final c = ProviderContainer(overrides: [
        currentProfileProvider.overrideWith((ref) async => null),
      ]);
      addTearDown(c.dispose);
      await c.read(currentProfileProvider.future);

      c.read(cachedDesignThemeProvider.notifier).state =
          AppDesignTheme.closettaRose;
      expect(c.read(designThemeProvider), AppDesignTheme.closettaRose);
    });

    test('プロフィール取得後は users.design_theme が勝つ', () async {
      final c = ProviderContainer(overrides: [
        currentProfileProvider.overrideWith(
            (ref) async => const UserProfile(id: 'u', designTheme: 'standard')),
      ]);
      addTearDown(c.dispose);
      await c.read(currentProfileProvider.future);

      c.read(cachedDesignThemeProvider.notifier).state =
          AppDesignTheme.closettaRose;
      expect(c.read(designThemeProvider), AppDesignTheme.standard);
    });

    test('どちらも無ければ standard（既定を勝手に変えない）', () async {
      final c = ProviderContainer(overrides: [
        currentProfileProvider.overrideWith((ref) async => null),
      ]);
      addTearDown(c.dispose);
      await c.read(currentProfileProvider.future);

      expect(c.read(designThemeProvider), AppDesignTheme.standard);
    });
  });
}
