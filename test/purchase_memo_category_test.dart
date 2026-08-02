import 'package:closetta/data/models/purchase_memo.dart';
import 'package:closetta/features/purchase_memo/screens/purchase_memo_form_screen.dart';
import 'package:closetta/features/purchase_memo/widgets/purchase_memo_card.dart';
import 'package:closetta/features/purchase_memo/widgets/purchase_memo_category_selector.dart';
import 'package:closetta/features/purchase_memo/widgets/purchase_memo_subcategory_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase 5.22：購入予定メモのカテゴリ・サブカテゴリ選択式化。
Widget _app(Widget home) => ProviderScope(child: MaterialApp(home: home));

Future<void> _scrollTo(WidgetTester tester, Finder target) async {
  await tester.scrollUntilVisible(
    target,
    150,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('フォームにカテゴリ選択（Dropdown）が表示され、初期はサブカテゴリ非表示', (tester) async {
    await tester.pumpWidget(_app(const PurchaseMemoFormScreen()));
    await tester.pumpAndSettle();

    await _scrollTo(tester, find.byType(PurchaseMemoCategorySelector));
    expect(find.byType(PurchaseMemoCategorySelector), findsOneWidget);
    // 未設定のときサブカテゴリは非表示
    expect(find.byType(PurchaseMemoSubcategorySelector), findsNothing);
  });

  testWidgets('カテゴリ選択後にサブカテゴリ候補が表示される', (tester) async {
    await tester.pumpWidget(_app(const PurchaseMemoFormScreen()));
    await tester.pumpAndSettle();

    await _scrollTo(tester, find.byType(PurchaseMemoCategorySelector));
    await tester.tap(find.byType(PurchaseMemoCategorySelector));
    await tester.pumpAndSettle();
    await tester.tap(find.text('トップス').last);
    await tester.pumpAndSettle();

    await _scrollTo(tester, find.byType(PurchaseMemoSubcategorySelector));
    expect(find.byType(PurchaseMemoSubcategorySelector), findsOneWidget);

    await tester.tap(find.byType(PurchaseMemoSubcategorySelector));
    await tester.pumpAndSettle();
    expect(find.text('Tシャツ'), findsWidgets);
  });

  testWidgets('カテゴリ変更でサブカテゴリ候補が切り替わる（不一致はリセット）', (tester) async {
    await tester.pumpWidget(_app(const PurchaseMemoFormScreen()));
    await tester.pumpAndSettle();

    // トップスを選ぶ
    await _scrollTo(tester, find.byType(PurchaseMemoCategorySelector));
    await tester.tap(find.byType(PurchaseMemoCategorySelector));
    await tester.pumpAndSettle();
    await tester.tap(find.text('トップス').last);
    await tester.pumpAndSettle();

    // 靴に変更
    await _scrollTo(tester, find.byType(PurchaseMemoCategorySelector));
    await tester.tap(find.byType(PurchaseMemoCategorySelector));
    await tester.pumpAndSettle();
    await tester.tap(find.text('靴').last);
    await tester.pumpAndSettle();

    // 靴のサブカテゴリ候補が出る
    await _scrollTo(tester, find.byType(PurchaseMemoSubcategorySelector));
    await tester.tap(find.byType(PurchaseMemoSubcategorySelector));
    await tester.pumpAndSettle();
    expect(find.text('スニーカー'), findsWidgets);
    expect(find.text('Tシャツ'), findsNothing);
  });

  testWidgets('既存の未知カテゴリ値でもクラッシュしない', (tester) async {
    const memo = PurchaseMemo(
        id: 'x',
        userId: 'u',
        itemName: '謎',
        category: '謎カテゴリ',
        subCategory: '謎サブ');
    await tester.pumpWidget(_app(const PurchaseMemoFormScreen(memo: memo)));
    await tester.pumpAndSettle();

    await _scrollTo(tester, find.byType(PurchaseMemoCategorySelector));
    expect(tester.takeException(), isNull);
    expect(find.textContaining('謎カテゴリ'), findsWidgets);
  });

  testWidgets('一覧カードにカテゴリ / サブカテゴリが表示される', (tester) async {
    const memo = PurchaseMemo(
        id: 'm',
        userId: 'u',
        itemName: '黒のローファー',
        category: '靴',
        subCategory: 'ローファー',
        expectedPrice: 8000);
    await tester.pumpWidget(_app(Scaffold(
      body: PurchaseMemoCard(
        memo: memo,
        onTap: () {},
        onStatusChange: (_) {},
        onDelete: () {},
      ),
    )));
    await tester.pumpAndSettle();

    expect(find.text('靴 / ローファー'), findsOneWidget);
  });
}
