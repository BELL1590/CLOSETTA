import 'package:closetta/core/theme/app_design_theme.dart';
import 'package:closetta/core/theme/app_theme_color.dart';
import 'package:closetta/core/theme/color_tokens.dart';
import 'package:closetta/data/datasources/mock/mock_data.dart';
import 'package:closetta/features/settings/screens/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase 5.29：デザインスキン（洋裁室 / クローゼット手帳）。
/// - ColorTokens.forTheme：スキンが地の色を差し替え、primary はテーマカラーに従う
/// - Settings：デザイン選択シートから保存できる
void main() {
  group('ColorTokens.forTheme', () {
    test('standard はテーマカラーのトークンそのまま', () {
      expect(
        ColorTokens.forTheme(AppThemeColor.mint, AppDesignTheme.standard),
        same(ColorTokens.mint),
      );
    });

    test('atelier は生成りの背景・ステッチ色の枠', () {
      final t =
          ColorTokens.forTheme(AppThemeColor.closettaPink, AppDesignTheme.atelier);
      expect(t.background, const Color(0xFFF7F4EC));
      expect(t.border, const Color(0xFFC9BFAF));
      expect(t.textMain, const Color(0xFF3A322A));
      // 背景はテーマカラー標準の背景と異なる（スキンが上書きする）
      expect(t.background, isNot(ColorTokens.closettaPink.background));
    });

    test('notebook は紙の背景・インク枠・蛍光マーカーの選択色', () {
      final t =
          ColorTokens.forTheme(AppThemeColor.lavender, AppDesignTheme.notebook);
      expect(t.background, const Color(0xFFFCFBF4));
      expect(t.border, const Color(0xFF33302B));
      expect(t.selectedBorder, const Color(0xFF33302B));
      expect(t.selectedBackground, const Color(0xFFF6E7A0));
      expect(t.textMain, const Color(0xFF33302B));
    });

    test('スキンでも primary 系はテーマカラーに従う（糸/インクの色替え）', () {
      for (final skin in [AppDesignTheme.atelier, AppDesignTheme.notebook]) {
        for (final color in AppThemeColor.values) {
          final t = ColorTokens.forTheme(color, skin);
          final base = ColorTokens.forColor(color);
          expect(t.primary, base.primary, reason: '$skin/$color primary');
          expect(t.primaryDark, base.primaryDark,
              reason: '$skin/$color primaryDark');
          expect(t.accent, base.accent, reason: '$skin/$color accent');
        }
      }
    });
  });

  group('Settings デザイン選択（Phase 5.29）', () {
    tearDown(() {
      MockData.instance.user =
          MockData.instance.user.copyWith(designTheme: 'standard');
    });

    Widget app() => const ProviderScope(
          child: MaterialApp(home: SettingsScreen()),
        );

    Future<void> scrollTo(WidgetTester tester, Finder target) async {
      await tester.scrollUntilVisible(
        target,
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
    }

    testWidgets('シートに選択肢3種が表示される', (tester) async {
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();

      await scrollTo(tester, find.text('デザイン'));
      await tester.tap(find.text('デザイン'));
      await tester.pumpAndSettle();

      expect(find.text('デザインを選択'), findsOneWidget);
      expect(find.text('スタンダード'), findsWidgets);
      expect(find.text('洋裁室'), findsOneWidget);
      expect(find.text('クローゼット手帳'), findsOneWidget);
      // 旧レイアウトテーマは出さない
      expect(find.text('コンパクト'), findsNothing);
      expect(find.text('ふんわり'), findsNothing);
    });

    testWidgets('洋裁室を選ぶと保存され、表示が更新される', (tester) async {
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();

      await scrollTo(tester, find.text('デザイン'));
      await tester.tap(find.text('デザイン'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('洋裁室'));
      await tester.pumpAndSettle();

      expect(find.text('デザインを変更しました'), findsOneWidget);
      expect(MockData.instance.user.designTheme, 'atelier');
      await scrollTo(tester, find.text('デザイン'));
      expect(find.text('現在：洋裁室'), findsOneWidget);
    });

    testWidgets('クローゼット手帳を選ぶと保存される', (tester) async {
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();

      await scrollTo(tester, find.text('デザイン'));
      await tester.tap(find.text('デザイン'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('クローゼット手帳'));
      await tester.pumpAndSettle();

      expect(MockData.instance.user.designTheme, 'notebook');
      await scrollTo(tester, find.text('デザイン'));
      expect(find.text('現在：クローゼット手帳'), findsOneWidget);
    });
  });
}
