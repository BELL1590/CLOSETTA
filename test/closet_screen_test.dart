import 'package:closetta/core/providers.dart';
import 'package:closetta/data/models/wardrobe_item.dart';
import 'package:closetta/features/closet/screens/closet_screen.dart';
import 'package:closetta/features/closet/widgets/closet_filter_bar.dart';
import 'package:closetta/features/closet/widgets/closet_search_bar.dart';
import 'package:closetta/features/closet/widgets/wardrobe_item_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase 5.19/5.20：クローゼット検索・フィルター（プルダウン）・空状態。
/// データ層は mock（10件）。
Widget _app() => const ProviderScope(
      child: MaterialApp(home: ClosetScreen()),
    );

void main() {
  testWidgets('検索バーとフィルター（カテゴリ/シーズン/並び替え）がプルダウンで表示される',
      (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    expect(find.byType(ClosetSearchBar), findsOneWidget);
    // Dropdown のラベル
    expect(find.text('カテゴリ'), findsOneWidget);
    expect(find.text('シーズン'), findsOneWidget);
    expect(find.text('並び替え'), findsOneWidget);
    // 初期の並び替え値
    expect(find.text('新しい順'), findsOneWidget);
    // カテゴリ「すべて」のときサブカテゴリは非表示
    expect(find.text('サブカテゴリ'), findsNothing);
  });

  testWidgets('カテゴリを選ぶとサブカテゴリのプルダウンが現れる', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(ClosetFilterBar.categoryKey));
    await tester.pumpAndSettle();
    await tester.tap(find.text('トップス').last);
    await tester.pumpAndSettle();

    expect(find.text('サブカテゴリ'), findsOneWidget);
    // 絞り込み結果（トップスは m1 白ブラウス のみ）
    expect(find.widgetWithText(WardrobeItemCard, '白ブラウス'), findsOneWidget);
    expect(find.widgetWithText(WardrobeItemCard, '黒パンツ'), findsNothing);
  });

  testWidgets('並び替えプルダウンで名前順に変更できる', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(ClosetFilterBar.sortKey));
    await tester.pumpAndSettle();
    await tester.tap(find.text('名前順').last);
    await tester.pumpAndSettle();

    expect(find.text('名前順'), findsOneWidget);
    expect(find.text('10件中 10件を表示'), findsOneWidget); // 並び替えも有効条件
  });

  testWidgets('アイテム名で検索すると絞り込まれ、件数が表示される', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '黒パンツ');
    await tester.pumpAndSettle();

    expect(find.widgetWithText(WardrobeItemCard, '黒パンツ'), findsOneWidget);
    expect(find.widgetWithText(WardrobeItemCard, '白ブラウス'), findsNothing);
    expect(find.text('10件中 1件を表示'), findsOneWidget);
    expect(find.text('条件をクリア'), findsOneWidget);
  });

  testWidgets('検索結果0件で専用の空状態が出る（登録0件とは別）', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'zzz該当なしzzz');
    await tester.pumpAndSettle();

    expect(find.text('条件に合うアイテムが見つかりません'), findsOneWidget);
    expect(find.text('条件を変えて検索してみてください'), findsOneWidget);
    expect(find.text('まだアイテムが登録されていません'), findsNothing);
  });

  testWidgets('条件をクリアで全件・初期状態に戻る', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '黒パンツ');
    await tester.pumpAndSettle();
    expect(find.widgetWithText(WardrobeItemCard, '白ブラウス'), findsNothing);

    await tester.tap(find.text('条件をクリア'));
    await tester.pumpAndSettle();

    expect(find.widgetWithText(WardrobeItemCard, '白ブラウス'), findsOneWidget);
    expect(find.widgetWithText(WardrobeItemCard, '黒パンツ'), findsOneWidget);
    // 条件なしなのでクリアボタンは消え、並び替えは新しい順に戻る
    expect(find.text('条件をクリア'), findsNothing);
    expect(find.text('新しい順'), findsOneWidget);
  });

  testWidgets('登録0件のときは登録を促す空状態が出る', (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        allItemsProvider.overrideWith((ref) async => <WardrobeItem>[]),
      ],
      child: const MaterialApp(home: ClosetScreen()),
    ));
    await tester.pumpAndSettle();

    expect(find.text('まだアイテムが登録されていません'), findsOneWidget);
    expect(find.text('条件に合うアイテムが見つかりません'), findsNothing);
  });

  testWidgets('検索条件を変更すると選択状態が解除される', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await tester.longPress(find.byType(WardrobeItemCard).first);
    await tester.pumpAndSettle();
    expect(find.text('1件選択中'), findsOneWidget);

    // 検索条件を変える → 選択は解除され通常モードへ
    await tester.enterText(find.byType(TextField), '黒');
    await tester.pumpAndSettle();

    expect(find.textContaining('件選択中'), findsNothing);
    expect(find.text('選択'), findsOneWidget);
  });
}
