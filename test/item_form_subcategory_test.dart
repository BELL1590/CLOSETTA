import 'package:closetta/data/models/wardrobe_item.dart';
import 'package:closetta/features/item_form/screens/item_form_screen.dart';
import 'package:closetta/features/item_form/widgets/category_selector.dart';
import 'package:closetta/features/item_form/widgets/subcategory_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase 5.19：サブカテゴリ選択式化（自由記述ではない）。
Widget _app(Widget home) => ProviderScope(
      child: MaterialApp(home: home),
    );

/// フォームは ListView。対象が画面外だと未構築のため、見えるまでスクロールする。
Future<void> _scrollTo(WidgetTester tester, Finder target) async {
  await tester.scrollUntilVisible(
    target,
    150,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('サブカテゴリは選択式（SubcategorySelector）になっている', (tester) async {
    await tester.pumpWidget(_app(const ItemFormScreen()));
    await tester.pumpAndSettle();

    await _scrollTo(tester, find.byType(SubcategorySelector));
    expect(find.byType(SubcategorySelector), findsOneWidget);
    // 初期は未設定
    expect(find.text('未設定'), findsWidgets);
  });

  testWidgets('カテゴリに応じたサブカテゴリ候補が表示される', (tester) async {
    await tester.pumpWidget(_app(const ItemFormScreen()));
    await tester.pumpAndSettle();

    await _scrollTo(tester, find.byType(SubcategorySelector));
    // 既定カテゴリ（トップス）のサブカテゴリを開く
    await tester.tap(find.byType(SubcategorySelector));
    await tester.pumpAndSettle();

    expect(find.text('Tシャツ'), findsWidgets);
    expect(find.text('ニット'), findsWidgets);
  });

  testWidgets('大カテゴリを変えるとサブカテゴリ候補が切り替わる', (tester) async {
    await tester.pumpWidget(_app(const ItemFormScreen()));
    await tester.pumpAndSettle();

    // 大カテゴリを「靴」に変更
    await _scrollTo(tester, find.byType(CategorySelector));
    await tester.tap(find.byType(CategorySelector));
    await tester.pumpAndSettle();
    await tester.tap(find.text('靴').last);
    await tester.pumpAndSettle();

    // 靴のサブカテゴリ候補が出る
    await _scrollTo(tester, find.byType(SubcategorySelector));
    await tester.tap(find.byType(SubcategorySelector));
    await tester.pumpAndSettle();
    expect(find.text('スニーカー'), findsWidgets);
    // トップス用の候補は出ない
    expect(find.text('Tシャツ'), findsNothing);
  });

  testWidgets('既存の未知サブカテゴリ値でもクラッシュせず表示される', (tester) async {
    const item = WardrobeItem(
      id: 'x1',
      userId: 'u',
      itemName: '謎アイテム',
      mainCategory: 'トップス',
      subCategory: '半袖T', // マスタにない値
    );
    await tester.pumpWidget(_app(const ItemFormScreen(item: item)));
    await tester.pumpAndSettle();

    await _scrollTo(tester, find.byType(SubcategorySelector));
    expect(tester.takeException(), isNull);
    expect(find.byType(SubcategorySelector), findsOneWidget);
    // 未知値は「○○（その他）」として残す
    expect(find.textContaining('半袖T'), findsWidgets);
  });

  testWidgets('サブカテゴリ未設定（null）の編集でもクラッシュしない', (tester) async {
    const item = WardrobeItem(
      id: 'x2',
      userId: 'u',
      itemName: 'サブなし',
      mainCategory: 'トップス',
    );
    await tester.pumpWidget(_app(const ItemFormScreen(item: item)));
    await tester.pumpAndSettle();

    await _scrollTo(tester, find.byType(SubcategorySelector));
    expect(tester.takeException(), isNull);
    expect(find.text('未設定'), findsWidgets);
  });
}
