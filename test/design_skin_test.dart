import 'dart:io';

import 'package:closetta/core/theme/app_design_theme.dart';
import 'package:closetta/core/theme/app_theme.dart';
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

    test('closettaRose はアイボリー背景・くすみピンクの装飾・ダークブラウン文字', () {
      final t = ColorTokens.forTheme(
          AppThemeColor.closettaPink, AppDesignTheme.closettaRose);
      expect(t.background, const Color(0xFFFFFAF6));
      expect(t.cardBackground, const Color(0xFFFFFFFF));
      expect(t.surfaceSoft, const Color(0xFFF9F0EB));
      expect(t.border, const Color(0xFFE9D8D1));
      expect(t.selectedBackground, const Color(0xFFF3D6D4));
      expect(t.textMain, const Color(0xFF3E302C));
      expect(t.textSubtle, const Color(0xFF75645E));
      // 背景はテーマカラー標準の背景と異なる（スキンが上書きする）
      expect(t.background, isNot(ColorTokens.closettaPink.background));
    });

    test('洋裁室・手帳では primary 系はテーマカラーに従う（糸/インクの色替え）', () {
      for (final skin in [
        AppDesignTheme.atelier,
        AppDesignTheme.notebook,
      ]) {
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

    test('CLOSETTA Rose の primary はテーマカラーに追従せず常にローズで固定（UI-4補正）',
        () {
      const rosePrimary = Color(0xFFC97F86);
      for (final color in AppThemeColor.values) {
        final t = ColorTokens.forTheme(color, AppDesignTheme.closettaRose);
        // ミント等どの色を選んでも Rose の primary は一定
        expect(t.primary, rosePrimary, reason: 'Rose/$color primary');
        expect(t.selectedBorder, rosePrimary, reason: 'Rose/$color border');
        // 地色（背景・くすみピンク選択）も一定
        expect(t.background, const Color(0xFFFFFAF6));
        expect(t.selectedBackground, const Color(0xFFF3D6D4));
      }
      // ミントを選んでも mint の teal primary にはならない
      final mintRose =
          ColorTokens.forTheme(AppThemeColor.mint, AppDesignTheme.closettaRose);
      expect(mintRose.primary, isNot(ColorTokens.mint.primary));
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

    testWidgets('シートに選択肢4種が表示される（Rose 含む）', (tester) async {
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();

      await scrollTo(tester, find.text('デザイン'));
      await tester.tap(find.text('デザイン'));
      await tester.pumpAndSettle();

      expect(find.text('デザインを選択'), findsOneWidget);
      expect(find.text('スタンダード'), findsWidgets);
      expect(find.text('洋裁室'), findsOneWidget);
      expect(find.text('クローゼット手帳'), findsOneWidget);
      expect(find.text('CLOSETTA Rose'), findsOneWidget);
      expect(find.text('やわらかなアイボリーと、くすみピンクを基調にしたデザイン'),
          findsOneWidget);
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

    testWidgets('CLOSETTA Rose を選ぶと保存され、他スキンへ戻せる（Phase UI-1）',
        (tester) async {
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();

      await scrollTo(tester, find.text('デザイン'));
      await tester.tap(find.text('デザイン'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('CLOSETTA Rose'));
      await tester.pumpAndSettle();

      expect(MockData.instance.user.designTheme, 'closettaRose');
      // Rose 選択後は Rose 設定画面へ即時切替（Phase UI-7B）。
      // 現在値は「デザインスキン」行に表示される。
      await scrollTo(tester, find.text('デザインスキン'));
      expect(find.text('CLOSETTA Rose'), findsOneWidget);

      // 他スキン（スタンダード）へ戻せる
      await tester.tap(find.text('デザインスキン'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('スタンダード').last);
      await tester.pumpAndSettle();
      expect(MockData.instance.user.designTheme, 'standard');
    });
  });

  group('CLOSETTA Rose の ThemeData（Phase UI-1）', () {
    test('scaffold / card / 入力欄 / CTA / BottomNav が Rose 用になる', () {
      final tokens = ColorTokens.forTheme(
          AppThemeColor.mint, AppDesignTheme.closettaRose);
      final theme =
          AppTheme.fromTokens(tokens, AppDesignTheme.closettaRose);

      expect(theme.scaffoldBackgroundColor, const Color(0xFFFFFAF6));

      final cardShape = theme.cardTheme.shape as RoundedRectangleBorder;
      expect(cardShape.borderRadius,
          BorderRadius.circular(AppDesignTheme.closettaRose.cardRadius));
      expect(cardShape.side.color, const Color(0xFFE9D8D1));

      final inputBorder =
          theme.inputDecorationTheme.border as OutlineInputBorder;
      expect(inputBorder.borderRadius, BorderRadius.circular(16));

      // primary CTA は Rose 固定のローズ（mint を選んでも追従しない・UI-4補正）
      final buttonBg = theme.elevatedButtonTheme.style!.backgroundColor!
          .resolve(const {});
      expect(buttonBg, const Color(0xFFC97F86));
      expect(buttonBg, isNot(ColorTokens.mint.primary));
      final buttonShape = theme.elevatedButtonTheme.style!.shape!
          .resolve(const {}) as RoundedRectangleBorder;
      expect(buttonShape.borderRadius, BorderRadius.circular(24));

      // 文字は十分に濃いダークブラウン
      expect(theme.textTheme.bodyMedium!.color, const Color(0xFF3E302C));

      // BottomNav は Rose の surface（白）＋ muted 未選択色
      expect(theme.bottomNavigationBarTheme.backgroundColor,
          const Color(0xFFFFFFFF));
      expect(theme.bottomNavigationBarTheme.unselectedItemColor,
          const Color(0xFF75645E));
    });

    test('Rose のスキンパラメータ（角丸・弱い影・既存装飾なし）', () {
      const rose = AppDesignTheme.closettaRose;
      expect(rose.cardRadius, 22);
      expect(rose.chipRadius, 12);
      expect(rose.inputRadius, 16);
      expect(rose.ctaRadius, 24);
      expect(rose.hasSoftShadow, true);
      expect(rose.hasHardShadow, false);
      expect(rose.hasStitch, false);
      expect(rose.serifDisplay, false);
      // 既存スキンの CTA 角丸は従来値（inputRadius+2）を維持
      expect(AppDesignTheme.standard.ctaRadius, 16);
      expect(AppDesignTheme.atelier.ctaRadius, 6);
      expect(AppDesignTheme.notebook.ctaRadius, 8);
    });

    test('migration 0020 が closettaRose を DB 制約に追加している', () {
      final sql = File('supabase/migrations/0020_closetta_rose_skin.sql')
          .readAsStringSync();
      expect(sql.contains("'closettaRose'"), true);
      // 既存値の互換を維持
      for (final v in ['standard', 'compact', 'soft', 'atelier', 'notebook']) {
        expect(sql.contains("'$v'"), true, reason: v);
      }
      expect(sql.contains('drop constraint if exists users_design_theme_check'),
          true);
    });
  });
}
