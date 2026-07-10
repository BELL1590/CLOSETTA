import 'dart:async';

import 'package:closetta/app.dart';
import 'package:closetta/core/providers.dart';
import 'package:closetta/data/models/credit_balance.dart';
import 'package:closetta/data/models/weather_context.dart';
import 'package:closetta/features/ai_outfit/screens/ai_outfit_screen.dart';
import 'package:closetta/features/home/widgets/ad_banner_placeholder.dart';
import 'package:closetta/features/home/widgets/ai_credit_chip.dart';
import 'package:closetta/features/home/widgets/closet_summary_card.dart';
import 'package:closetta/features/home/widgets/today_outfit_card.dart';
import 'package:closetta/features/home/widgets/weather_card.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_auth_repository.dart';

/// Phase 5.18：Home UI整理・下部バナー広告枠。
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

void main() {
  testWidgets('主要要素が表示される（天気/CTA1つ/サマリー/QA4/広告枠）',
      (tester) async {
    await _pumpHome(tester);

    // 天気カード
    expect(find.byType(WeatherCard), findsOneWidget);
    // メインCTAは1つだけ
    expect(find.byType(TodayOutfitCard), findsOneWidget);
    expect(find.text('今日のコーデを作る'), findsOneWidget);
    // サマリーカード3つ
    expect(find.byType(ClosetSummaryCard), findsOneWidget);
    expect(find.text('登録アイテム'), findsOneWidget);
    expect(find.text('小物'), findsOneWidget);
    expect(find.text('未着用'), findsOneWidget);
    // クイックアクション3つ（共有カードは Phase 5.36 で文脈的導線へ移行）
    expect(find.text('服を追加'), findsOneWidget);
    expect(find.text('小物を追加'), findsOneWidget);
    expect(find.text('着用記録'), findsOneWidget);
    expect(find.text('共有カード'), findsNothing);
    // バナー広告枠
    expect(find.byType(AdBannerPlaceholder), findsOneWidget);
    expect(find.text('広告スペース'), findsOneWidget);
    // 右上のAIクレジットチップ（1つだけ）
    expect(find.byType(AiCreditChip), findsOneWidget);
    expect(find.text('AI 5回'), findsOneWidget);
    expect(find.textContaining('回'), findsOneWidget); // クレジット表示は1箇所
  });

  testWidgets('「今日のコーデを作る」タップで AiOutfitScreen に遷移し生成前UIが出る',
      (tester) async {
    await _pumpHome(tester);

    await tester.tap(find.text('今日のコーデを作る'));
    await tester.pumpAndSettle();

    // /ai-outfit へ遷移し、生成前UI（シーン選択・提案ボタン）が表示される
    expect(find.byType(AiOutfitScreen), findsOneWidget);
    expect(find.text('今日のAIコーデ'), findsOneWidget);
    expect(find.text('シーン'), findsOneWidget);
    expect(find.text('コーデを提案してもらう'), findsOneWidget);
    // 生成前なので結果は出ていない
    expect(find.text('もう1案'), findsNothing);
  });

  testWidgets('AI未実装文言・重複CTA・Premium誘導が表示されない', (tester) async {
    await _pumpHome(tester);

    expect(find.text('今日の天気に合わせてコーデを作れます'), findsNothing);
    expect(find.text('AIコーデを作る'), findsNothing);
    expect(find.textContaining('AIが提案'), findsNothing);
    expect(find.textContaining('Premiumで広告なし'), findsNothing);
    expect(find.textContaining('AIクレジット'), findsNothing);
    // CTA は重複しない
    expect(find.text('今日のコーデを作る'), findsOneWidget);
  });

  testWidgets('AIクレジット loading 時も常に表示（AI --回）', (tester) async {
    await _pumpHome(tester, overrides: [
      creditBalanceProvider
          .overrideWith((ref) => Completer<CreditBalance>().future),
    ]);

    expect(find.byType(AiCreditChip), findsOneWidget);
    expect(find.text('AI --回'), findsOneWidget);
    // 他要素は壊れない
    expect(find.byType(WeatherCard), findsOneWidget);
    expect(find.byType(AdBannerPlaceholder), findsOneWidget);
    expect(find.text('今日のコーデを作る'), findsOneWidget);
  });

  testWidgets('AIクレジット error 時も常に表示（AI --回・throwしない）',
      (tester) async {
    await _pumpHome(tester, overrides: [
      creditBalanceProvider.overrideWith((ref) async => throw Exception('x')),
    ]);

    expect(find.byType(AiCreditChip), findsOneWidget);
    expect(find.text('AI --回'), findsOneWidget);
    expect(tester.takeException(), isNull);
    expect(find.byType(WeatherCard), findsOneWidget);
  });

  testWidgets('天気取得失敗時もエラー表示カードが出る（WeatherCardは出ない）',
      (tester) async {
    await _pumpHome(tester, overrides: [
      todayWeatherProvider.overrideWith((ref) async => throw Exception('x')),
    ]);

    expect(find.byType(WeatherUnavailableCard), findsOneWidget);
    expect(find.textContaining('天気情報を取得できませんでした'), findsOneWidget);
    expect(find.byType(WeatherCard), findsNothing);
    // 他の主要要素は引き続き表示される
    expect(find.byType(TodayOutfitCard), findsOneWidget);
    expect(find.byType(AdBannerPlaceholder), findsOneWidget);
  });

  testWidgets('天気取得中はローディングカード（天気情報を取得中です）が出る',
      (tester) async {
    final container = ProviderContainer(overrides: [
      authRepositoryProvider
          .overrideWithValue(FakeAuthRepository(loggedIn: true)),
      // 完了しない Future でローディング状態を維持
      todayWeatherProvider
          .overrideWith((ref) => Completer<WeatherContext?>().future),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
          container: container, child: const ClosettaApp()),
    );
    // ルーター redirect（auth→home）を進める。loadingは settle しないため離散pump。
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('天気情報を取得中です'), findsOneWidget);
    expect(find.byType(WeatherCard), findsNothing);
  });
}
