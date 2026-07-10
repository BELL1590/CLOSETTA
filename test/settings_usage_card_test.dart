import 'package:closetta/core/providers.dart';
import 'package:closetta/data/models/usage_limits.dart';
import 'package:closetta/data/models/usage_summary.dart';
import 'package:closetta/features/settings/widgets/usage_summary_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

UsageSummary _summary({
  int itemCount = 10,
  int storageBytes = 40 * 1024 * 1024,
  bool premium = false,
  int purchaseMemoCount = 2,
}) {
  final l = premium ? UsageLimits.premium : UsageLimits.free;
  return UsageSummary(
    itemCount: itemCount,
    imageCount: itemCount,
    storageBytes: storageBytes,
    maxItems: l.maxItems,
    maxStorageBytes: l.maxStorageBytes,
    isPremium: premium,
    plan: premium ? 'premium' : 'free',
    purchaseMemoCount: purchaseMemoCount,
    maxPurchaseMemos: l.maxPurchaseMemos,
  );
}

Widget _app(List<Override> overrides) => ProviderScope(
      overrides: overrides,
      child: const MaterialApp(
        home: Scaffold(body: UsageSummaryCard()),
      ),
    );

void main() {
  testWidgets('Free の使用状況（件数・容量・無料プラン・準備中）が表示される',
      (tester) async {
    await tester.pumpWidget(_app([
      usageSummaryProvider.overrideWith((ref) async => _summary()),
    ]));
    await tester.pumpAndSettle();

    expect(find.text('使用状況'), findsOneWidget);
    // Hotfix: アイテム登録枠を主表示（「画像入力補助 n / 30回」は廃止）
    expect(find.text('アイテム登録数'), findsOneWidget);
    expect(find.text('10 / 30点'), findsOneWidget);
    expect(find.text('AI入力補助は登録枠内で利用できます'), findsOneWidget);
    expect(find.textContaining('画像入力補助'), findsNothing);
    expect(find.textContaining('/ 30回'), findsNothing);
    // Phase 5.21：購入予定メモ数（Free 20件）
    expect(find.text('購入予定メモ'), findsOneWidget);
    expect(find.text('2 / 20 件'), findsOneWidget);
    // 画像容量は表示しない
    expect(find.text('画像容量'), findsNothing);
    expect(find.textContaining('MB'), findsNothing);
    expect(find.textContaining('GB'), findsNothing);
    expect(find.text('無料プラン'), findsOneWidget);
    expect(find.text('プレミアム機能は準備中です'), findsOneWidget);
  });

  testWidgets('Premium の上限表示（1000件 / メモ200件・プレミアム）', (tester) async {
    await tester.pumpWidget(_app([
      usageSummaryProvider.overrideWith((ref) async =>
          _summary(itemCount: 180, premium: true, purchaseMemoCount: 5)),
    ]));
    await tester.pumpAndSettle();

    expect(find.text('180 / 1000点'), findsOneWidget);
    expect(find.text('5 / 200 件'), findsOneWidget);
    expect(find.text('プレミアム'), findsOneWidget);
    expect(find.text('プレミアム機能は準備中です'), findsNothing);
  });

  testWidgets('80%以上で注意文が出る', (tester) async {
    await tester.pumpWidget(_app([
      usageSummaryProvider.overrideWith((ref) async => _summary(itemCount: 25)),
    ]));
    await tester.pumpAndSettle();
    expect(find.text('無料プランの登録上限に近づいています'), findsOneWidget);
  });

  testWidgets('100%以上で制限文が出る', (tester) async {
    await tester.pumpWidget(_app([
      usageSummaryProvider.overrideWith((ref) async => _summary(itemCount: 30)),
    ]));
    await tester.pumpAndSettle();
    expect(find.text('無料プランの登録上限に達しています。新しい登録はできません'),
        findsOneWidget);
  });

  testWidgets('取得失敗時の文言が出る', (tester) async {
    await tester.pumpWidget(_app([
      usageSummaryProvider.overrideWith((ref) async => throw Exception('x')),
    ]));
    await tester.pumpAndSettle();
    expect(find.text('使用状況を取得できませんでした'), findsOneWidget);
  });
}
