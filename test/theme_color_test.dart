import 'package:closetta/core/theme/app_theme_color.dart';
import 'package:closetta/core/theme/color_tokens.dart';
import 'package:closetta/data/datasources/mock/mock_data.dart';
import 'package:closetta/data/models/user_profile.dart';
import 'package:closetta/data/repositories/user_repository.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase 5.24.1：テーマカラーのモデル・トークン・更新。
void main() {
  group('AppThemeColor.fromValue', () {
    test('5色を変換', () {
      expect(AppThemeColor.fromValue('closetta_pink'),
          AppThemeColor.closettaPink);
      expect(AppThemeColor.fromValue('latte_beige'), AppThemeColor.latteBeige);
      expect(AppThemeColor.fromValue('mocha_brown'), AppThemeColor.mochaBrown);
      expect(AppThemeColor.fromValue('mint'), AppThemeColor.mint);
      expect(AppThemeColor.fromValue('lavender'), AppThemeColor.lavender);
    });
    test('null・未知値は closettaPink', () {
      expect(AppThemeColor.fromValue(null), AppThemeColor.closettaPink);
      expect(AppThemeColor.fromValue('rainbow'), AppThemeColor.closettaPink);
      expect(AppThemeColor.fromValue(''), AppThemeColor.closettaPink);
    });
    test('label / value', () {
      expect(AppThemeColor.closettaPink.label, 'CLOSETTAピンク');
      expect(AppThemeColor.latteBeige.label, 'ラテベージュ');
      expect(AppThemeColor.mochaBrown.label, 'モカブラウン');
      expect(AppThemeColor.mint.label, 'ミント');
      expect(AppThemeColor.lavender.label, 'ラベンダー');
      expect(AppThemeColor.mint.value, 'mint');
    });
  });

  group('ColorTokens.forColor', () {
    final all = [
      for (final c in AppThemeColor.values) ColorTokens.forColor(c),
    ];

    test('closettaPink と mint で primary・background が異なる', () {
      expect(ColorTokens.closettaPink.primary,
          isNot(ColorTokens.mint.primary));
      expect(ColorTokens.closettaPink.background,
          isNot(ColorTokens.mint.background));
    });
    test('closettaPink と lavender で primary が異なる', () {
      expect(ColorTokens.closettaPink.primary,
          isNot(ColorTokens.lavender.primary));
    });
    test('5色すべてで background / cardBackground / border が定義される', () {
      for (final t in all) {
        expect(t.background, isNotNull);
        expect(t.cardBackground, isNotNull);
        expect(t.border, isNotNull);
      }
    });
    test('cardBackground は background 以上の明るさ（読みやすさ）', () {
      for (final t in all) {
        expect(t.cardBackground.computeLuminance(),
            greaterThanOrEqualTo(t.background.computeLuminance()));
      }
    });
    test('forColor が対応する値を返す', () {
      expect(ColorTokens.forColor(AppThemeColor.lavender),
          same(ColorTokens.lavender));
      expect(ColorTokens.forColor(AppThemeColor.mochaBrown),
          same(ColorTokens.mochaBrown));
    });
  });

  group('UserProfile.themeColor', () {
    test('fromMap：未設定は closetta_pink', () {
      expect(UserProfile.fromMap({'id': 'u'}).themeColor, 'closetta_pink');
    });
    test('fromMap：保存値を読む', () {
      expect(
          UserProfile.fromMap({'id': 'u', 'theme_color': 'mint'}).themeColor,
          'mint');
    });
  });

  group('UserRepository.updateThemeColor（mock）', () {
    tearDown(() {
      MockData.instance.user =
          MockData.instance.user.copyWith(themeColor: 'closetta_pink');
    });
    test('mock の user.theme_color を更新する', () async {
      await UserRepository().updateThemeColor(AppThemeColor.mint);
      expect(MockData.instance.user.themeColor, 'mint');
      await UserRepository().updateThemeColor(AppThemeColor.lavender);
      expect(MockData.instance.user.themeColor, 'lavender');
    });
  });
}
