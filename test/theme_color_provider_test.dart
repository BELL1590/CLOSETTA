import 'dart:async';

import 'package:closetta/core/providers.dart';
import 'package:closetta/core/theme/app_theme_color.dart';
import 'package:closetta/core/theme/color_tokens.dart';
import 'package:closetta/data/models/user_profile.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase 5.24.1：themeColorProvider / colorTokensProvider。
void main() {
  test('既定（mock user）は closettaPink', () async {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    await c.read(currentProfileProvider.future);

    expect(c.read(themeColorProvider), AppThemeColor.closettaPink);
    expect(c.read(colorTokensProvider), same(ColorTokens.closettaPink));
  });

  test('currentProfile の themeColor=mint を反映', () async {
    final c = ProviderContainer(overrides: [
      currentProfileProvider.overrideWith(
          (ref) async => const UserProfile(id: 'u', themeColor: 'mint')),
    ]);
    addTearDown(c.dispose);
    await c.read(currentProfileProvider.future);

    expect(c.read(themeColorProvider), AppThemeColor.mint);
    expect(c.read(colorTokensProvider), same(ColorTokens.mint));
    expect(c.read(colorTokensProvider).primary,
        isNot(ColorTokens.closettaPink.primary));
  });

  test('テーマカラーで background が変わる', () async {
    final pink = ProviderContainer();
    addTearDown(pink.dispose);
    await pink.read(currentProfileProvider.future);

    final mintC = ProviderContainer(overrides: [
      currentProfileProvider.overrideWith(
          (ref) async => const UserProfile(id: 'u', themeColor: 'mint')),
    ]);
    addTearDown(mintC.dispose);
    await mintC.read(currentProfileProvider.future);

    expect(pink.read(colorTokensProvider).background,
        isNot(mintC.read(colorTokensProvider).background));
  });

  test('プロフィール未取得時はキャッシュ色を使う', () async {
    final c = ProviderContainer(overrides: [
      currentProfileProvider
          .overrideWith((ref) => Completer<UserProfile?>().future),
      cachedThemeColorProvider.overrideWith((ref) => AppThemeColor.lavender),
    ]);
    addTearDown(c.dispose);
    // future は完了させない（取得前の状態）。
    expect(c.read(themeColorProvider), AppThemeColor.lavender);
  });

  test('プロフィール取得後は users.theme_color を優先（キャッシュより上）', () async {
    final c = ProviderContainer(overrides: [
      currentProfileProvider
          .overrideWith((ref) async => const UserProfile(id: 'u', themeColor: 'mint')),
      cachedThemeColorProvider.overrideWith((ref) => AppThemeColor.lavender),
    ]);
    addTearDown(c.dispose);
    await c.read(currentProfileProvider.future);
    expect(c.read(themeColorProvider), AppThemeColor.mint);
  });

  test('未知値は closettaPink の background になる', () async {
    final c = ProviderContainer(overrides: [
      currentProfileProvider.overrideWith(
          (ref) async => const UserProfile(id: 'u', themeColor: 'neon')),
    ]);
    addTearDown(c.dispose);
    await c.read(currentProfileProvider.future);

    expect(c.read(themeColorProvider), AppThemeColor.closettaPink);
    expect(c.read(colorTokensProvider).background,
        ColorTokens.closettaPink.background);
  });
}
