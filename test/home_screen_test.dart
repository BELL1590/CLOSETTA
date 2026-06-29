import 'package:closetta/app.dart';
import 'package:closetta/core/providers.dart';
import 'package:closetta/features/home/widgets/ad_banner_placeholder.dart';
import 'package:closetta/features/home/widgets/closet_summary_card.dart';
import 'package:closetta/features/home/widgets/today_outfit_card.dart';
import 'package:closetta/features/home/widgets/weather_card.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_auth_repository.dart';

/// Phase 5.18：Home UI整理・下部バナー広告枠。
Future<void> _pumpHome(WidgetTester tester) async {
  final container = ProviderContainer(overrides: [
    authRepositoryProvider
        .overrideWithValue(FakeAuthRepository(loggedIn: true)),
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
    // クイックアクション4つ
    expect(find.text('服を追加'), findsOneWidget);
    expect(find.text('小物を追加'), findsOneWidget);
    expect(find.text('着用記録'), findsOneWidget);
    expect(find.text('共有カード'), findsOneWidget);
    // バナー広告枠
    expect(find.byType(AdBannerPlaceholder), findsOneWidget);
    expect(find.text('広告スペース'), findsOneWidget);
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
}
