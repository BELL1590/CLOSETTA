import 'package:closetta/core/theme/app_design_theme.dart';
import 'package:closetta/core/theme/design_tokens.dart';
import 'package:closetta/data/datasources/mock/mock_data.dart';
import 'package:closetta/data/models/user_profile.dart';
import 'package:closetta/data/repositories/user_repository.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase 5.24：デザインテーマのモデル・トークン・更新。
void main() {
  group('AppDesignTheme.fromValue', () {
    test('standard / compact / soft を変換', () {
      expect(AppDesignTheme.fromValue('standard'), AppDesignTheme.standard);
      expect(AppDesignTheme.fromValue('compact'), AppDesignTheme.compact);
      expect(AppDesignTheme.fromValue('soft'), AppDesignTheme.soft);
    });
    test('atelier / notebook を変換（Phase 5.29）', () {
      expect(AppDesignTheme.fromValue('atelier'), AppDesignTheme.atelier);
      expect(AppDesignTheme.fromValue('notebook'), AppDesignTheme.notebook);
    });
    test('closettaRose を変換（Phase UI-1）', () {
      expect(AppDesignTheme.fromValue('closettaRose'),
          AppDesignTheme.closettaRose);
    });
    test('null・未知値は standard', () {
      expect(AppDesignTheme.fromValue(null), AppDesignTheme.standard);
      expect(AppDesignTheme.fromValue('unknown'), AppDesignTheme.standard);
      expect(AppDesignTheme.fromValue(''), AppDesignTheme.standard);
    });
    test('label / value', () {
      expect(AppDesignTheme.standard.label, 'スタンダード');
      expect(AppDesignTheme.compact.label, 'コンパクト');
      expect(AppDesignTheme.soft.label, 'ふんわり');
      expect(AppDesignTheme.atelier.label, '洋裁室');
      expect(AppDesignTheme.notebook.label, 'クローゼット手帳');
      expect(AppDesignTheme.closettaRose.label, 'CLOSETTA Rose');
      expect(AppDesignTheme.compact.value, 'compact');
      expect(AppDesignTheme.atelier.value, 'atelier');
      expect(AppDesignTheme.notebook.value, 'notebook');
      expect(AppDesignTheme.closettaRose.value, 'closettaRose');
    });
    test('selectable は standard / atelier / notebook / closettaRose', () {
      expect(AppDesignTheme.selectable, [
        AppDesignTheme.standard,
        AppDesignTheme.atelier,
        AppDesignTheme.notebook,
        AppDesignTheme.closettaRose,
      ]);
      // 保存値が他スキンと重複しない
      final values = AppDesignTheme.values.map((e) => e.value).toSet();
      expect(values.length, AppDesignTheme.values.length);
    });
  });

  group('DesignTokens.forTheme', () {
    test('compact は standard より screenPadding が小さい', () {
      expect(DesignTokens.compact.screenPadding,
          lessThan(DesignTokens.standard.screenPadding));
    });
    test('soft は standard より cardRadius が大きい', () {
      expect(DesignTokens.soft.cardRadius,
          greaterThan(DesignTokens.standard.cardRadius));
    });
    test('forTheme が対応する値を返す', () {
      expect(DesignTokens.forTheme(AppDesignTheme.standard),
          same(DesignTokens.standard));
      expect(DesignTokens.forTheme(AppDesignTheme.compact),
          same(DesignTokens.compact));
      expect(DesignTokens.forTheme(AppDesignTheme.soft),
          same(DesignTokens.soft));
    });
    test('スキン（atelier/notebook/closettaRose）は standard の余白を共有する', () {
      expect(DesignTokens.forTheme(AppDesignTheme.atelier),
          same(DesignTokens.standard));
      expect(DesignTokens.forTheme(AppDesignTheme.notebook),
          same(DesignTokens.standard));
      expect(DesignTokens.forTheme(AppDesignTheme.closettaRose),
          same(DesignTokens.standard));
    });
  });

  group('UserProfile.designTheme', () {
    test('fromMap：未設定は standard', () {
      final u = UserProfile.fromMap({'id': 'u'});
      expect(u.designTheme, 'standard');
    });
    test('fromMap：保存値を読む', () {
      final u = UserProfile.fromMap({'id': 'u', 'design_theme': 'compact'});
      expect(u.designTheme, 'compact');
    });
  });

  group('UserRepository.updateDesignTheme（mock）', () {
    tearDown(() {
      MockData.instance.user =
          MockData.instance.user.copyWith(designTheme: 'standard');
    });
    test('mock の user.design_theme を更新する', () async {
      await UserRepository().updateDesignTheme(AppDesignTheme.compact);
      expect(MockData.instance.user.designTheme, 'compact');
      await UserRepository().updateDesignTheme(AppDesignTheme.soft);
      expect(MockData.instance.user.designTheme, 'soft');
    });
  });
}
