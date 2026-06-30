import 'package:closetta/core/providers.dart';
import 'package:closetta/data/models/wardrobe_item.dart';
import 'package:closetta/features/closet/screens/closet_screen.dart';
import 'package:closetta/features/closet/widgets/closet_search_bar.dart';
import 'package:closetta/features/closet/widgets/closet_sort_button.dart';
import 'package:closetta/features/closet/widgets/wardrobe_item_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase 5.19：クローゼット検索・フィルター・空状態。データ層は mock（10件）。
Widget _app() => const ProviderScope(
      child: MaterialApp(home: ClosetScreen()),
    );

void main() {
  testWidgets('検索バー・並び替え・カテゴリチップが表示される', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    expect(find.byType(ClosetSearchBar), findsOneWidget);
    expect(find.byType(ClosetSortButton), findsOneWidget);
    expect(find.text('新しい順'), findsOneWidget); // 初期の並び替え
    // カテゴリと「すべて」チップ
    expect(find.text('トップス'), findsWidgets);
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

  testWidgets('条件をクリアで全件に戻る', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '黒パンツ');
    await tester.pumpAndSettle();
    expect(find.widgetWithText(WardrobeItemCard, '白ブラウス'), findsNothing);

    await tester.tap(find.text('条件をクリア'));
    await tester.pumpAndSettle();

    expect(find.widgetWithText(WardrobeItemCard, '白ブラウス'), findsOneWidget);
    expect(find.widgetWithText(WardrobeItemCard, '黒パンツ'), findsOneWidget);
    // 条件なしなのでクリアボタンは消える
    expect(find.text('条件をクリア'), findsNothing);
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
