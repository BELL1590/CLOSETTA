import 'dart:async';

import 'package:closetta/app.dart';
import 'package:closetta/core/providers.dart';
import 'package:closetta/core/theme/closetta_brand.dart';
import 'package:closetta/data/models/credit_balance.dart';
import 'package:closetta/data/models/wardrobe_item.dart';
import 'package:closetta/features/home/widgets/ad_banner_placeholder.dart';
import 'package:closetta/features/home/widgets/ai_credit_chip.dart';
import 'package:closetta/features/home/widgets/home_header.dart';
import 'package:closetta/features/home/widgets/my_closet_section.dart';
import 'package:closetta/features/home/widgets/today_suggestion_card.dart';
import 'package:closetta/shared/widgets/closetta_components.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_auth_repository.dart';

/// Phase UI-1 §5・§11：固定デザインのホーム画面。
Future<void> _pumpHome(WidgetTester tester,
    {List<Override> overrides = const []}) async {
  final container = ProviderContainer(overrides: [
    authRepositoryProvider
        .overrideWithValue(FakeAuthRepository(loggedIn: true)),
    ...overrides,
  ]);
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(container: container, child: const ClosettaApp()),
  );
  await tester.pump(const Duration(milliseconds: 200));
  await tester.pumpAndSettle(const Duration(milliseconds: 200));
}

/// ホームは縦に長いので、下部（マイクローゼット）まで送ってから検証する。
Future<void> _scrollToBottom(WidgetTester tester) async {
  await tester.drag(find.byType(ListView).first, const Offset(0, -600));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('主要要素が表示される（ヘッダー/今日のコーデ/マイクローゼット/広告枠）', (tester) async {
    await _pumpHome(tester);

    // ヘッダー（AppBar ではなく背景と地続き）
    expect(find.byType(HomeHeader), findsOneWidget);
    expect(find.byType(AppBar), findsNothing);
    expect(find.byType(ClosettaWeatherChip), findsOneWidget);
    // 今日のコーデ（AI提案チップ・保存/別の提案）
    expect(find.byType(TodaySuggestionCard), findsOneWidget);
    expect(find.text('今日のコーデ'), findsOneWidget);
    expect(find.text('AI提案'), findsOneWidget);
    expect(find.text('別の提案'), findsOneWidget);
    // AIクレジットチップ（1つだけ）
    expect(find.byType(AiCreditChip), findsOneWidget);
    expect(find.text('AI 5回'), findsOneWidget);
    // バナー広告枠（スクロールしない固定位置）
    expect(find.byType(AdBannerPlaceholder), findsOneWidget);
    // マイクローゼット（下部までスクロールして確認）
    await _scrollToBottom(tester);
    expect(find.byType(MyClosetSection), findsOneWidget);
    expect(find.text('マイクローゼット'), findsOneWidget);
    expect(find.text('すべて見る'), findsOneWidget);
  });

  testWidgets('固定ブランド配色が適用されている（背景・テーマ）', (tester) async {
    await _pumpHome(tester);

    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.themeMode, ThemeMode.light);
    expect(app.theme?.scaffoldBackgroundColor, ClosettaBrand.background);
    expect(app.theme?.colorScheme.primary, ClosettaBrand.primary);
    expect(app.darkTheme, isNull);
  });

  testWidgets('AI提案が無くてもクラッシュせず、提案ボタンが出る', (tester) async {
    await _pumpHome(tester);

    // 未生成なので保存ボタンではなく生成ボタンが出る
    expect(find.text('コーデを提案してもらう'), findsOneWidget);
    expect(find.text('この提案を保存'), findsNothing);
    // 空枠のサムネイルは3つ
    expect(find.byType(ClosettaItemThumbnail), findsNWidgets(3));
    expect(tester.takeException(), isNull);
  });

  testWidgets('マイクローゼットにカテゴリ別件数が出る', (tester) async {
    await _pumpHome(tester);
    await _scrollToBottom(tester);

    // モックは10件（トップス1/ボトムス1/アウター2/靴2/バッグ1/雨具1/防寒具1/小物1）
    expect(find.text('すべて 10'), findsOneWidget);
    expect(find.text('アウター 2'), findsOneWidget);
    expect(find.text('靴 2'), findsOneWidget);
  });

  testWidgets('アイテム0件では空状態と登録導線が出る', (tester) async {
    await _pumpHome(tester, overrides: [
      allItemsProvider.overrideWith((ref) async => const <WardrobeItem>[]),
    ]);
    await _scrollToBottom(tester);

    expect(find.text('まだアイテムがありません'), findsOneWidget);
    expect(find.text('アイテムを登録する'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('常時表示の吹き出し・コーチマークを置かない（§7）', (tester) async {
    await _pumpHome(tester);

    expect(
        find.byType(Tooltip).evaluate().where((e) {
          final t = e.widget as Tooltip;
          return t.triggerMode == TooltipTriggerMode.manual;
        }),
        isEmpty);
    expect(find.textContaining('ここをタップ'), findsNothing);
    expect(find.textContaining('まずは'), findsNothing);
  });

  testWidgets('AIクレジット loading 時も常に表示（AI --回）', (tester) async {
    await _pumpHome(tester, overrides: [
      creditBalanceProvider
          .overrideWith((ref) => Completer<CreditBalance>().future),
    ]);

    expect(find.byType(AiCreditChip), findsOneWidget);
    expect(find.text('AI --回'), findsOneWidget);
    // 他要素は壊れない
    expect(find.byType(TodaySuggestionCard), findsOneWidget);
    expect(find.byType(AdBannerPlaceholder), findsOneWidget);
  });

  testWidgets('AIクレジット error 時も常に表示（AI --回・throwしない）', (tester) async {
    await _pumpHome(tester, overrides: [
      creditBalanceProvider.overrideWith((ref) async => throw Exception('x')),
    ]);

    expect(find.byType(AiCreditChip), findsOneWidget);
    expect(find.text('AI --回'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('天気取得失敗でもホームは崩れず、天気チップは案内を出す', (tester) async {
    await _pumpHome(tester, overrides: [
      todayWeatherProvider.overrideWith((ref) async => throw Exception('x')),
    ]);

    expect(find.text('天気を設定する'), findsOneWidget);
    expect(find.byType(TodaySuggestionCard), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('ヘッダーの文言生成', () {
    test('日付・あいさつ・名前フォールバック', () {
      expect(HomeHeader.dateLabel(DateTime(2026, 8, 2)), '8月2日（日）');
      expect(HomeHeader.greeting(DateTime(2026, 8, 2, 8)), 'おはようございます');
      expect(HomeHeader.greeting(DateTime(2026, 8, 2, 13)), 'こんにちは');
      expect(HomeHeader.greeting(DateTime(2026, 8, 2, 20)), 'こんばんは');
      expect(HomeHeader.greeting(DateTime(2026, 8, 2, 2)), 'こんばんは');
      // 名前が未設定・空白のみでも崩さない
      expect(HomeHeader.displayNameOf(null), 'あなた');
      expect(HomeHeader.displayNameOf('   '), 'あなた');
      expect(HomeHeader.displayNameOf('ベル'), 'ベル');
    });

    test('天気が無いときは設定への案内文になる', () {
      expect(HomeHeader.weatherLabel(null), '天気を設定する');
    });
  });
}
