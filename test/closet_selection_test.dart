import 'package:closetta/data/datasources/mock/mock_data.dart';
import 'package:closetta/features/closet/screens/closet_screen.dart';
import 'package:closetta/features/closet/widgets/wardrobe_item_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase 5.13：複数選択モードと一括削除のUI（§13.3）。
/// データ層は mock（MockData）。
Widget _app() => const ProviderScope(
      child: MaterialApp(home: ClosetScreen()),
    );

void main() {
  testWidgets('通常時は「選択」ボタンが表示され、タップで選択モードに入る',
      (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    expect(find.text('選択'), findsOneWidget);
    await tester.tap(find.text('選択'));
    await tester.pumpAndSettle();

    expect(find.text('0件選択中'), findsOneWidget);
    expect(find.text('全選択'), findsOneWidget);
  });

  testWidgets('長押しで選択モードに入り、そのアイテムが選択される', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await tester.longPress(find.byType(WardrobeItemCard).first);
    await tester.pumpAndSettle();

    expect(find.text('1件選択中'), findsOneWidget);
  });

  testWidgets('選択モードでカードタップが選択/解除になる', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await tester.tap(find.text('選択'));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(WardrobeItemCard).first);
    await tester.pumpAndSettle();
    expect(find.text('1件選択中'), findsOneWidget);

    await tester.tap(find.byType(WardrobeItemCard).first);
    await tester.pumpAndSettle();
    expect(find.text('0件選択中'), findsOneWidget);
  });

  testWidgets('全選択で表示中アイテムが全選択される', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    final total = MockData.instance.items.length;

    await tester.tap(find.text('選択'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('全選択'));
    await tester.pumpAndSettle();

    expect(find.text('$total件選択中'), findsOneWidget);
  });

  testWidgets('キャンセルで通常モードに戻り選択が解除される', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await tester.longPress(find.byType(WardrobeItemCard).first);
    await tester.pumpAndSettle();
    expect(find.text('1件選択中'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();

    expect(find.text('選択'), findsOneWidget);
    expect(find.textContaining('件選択中'), findsNothing);
  });

  testWidgets('0件選択では削除ボタンが disabled', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await tester.tap(find.text('選択'));
    await tester.pumpAndSettle();

    final button =
        tester.widget<ElevatedButton>(find.widgetWithText(ElevatedButton, '削除（0）'));
    expect(button.onPressed, isNull);
  });

  testWidgets('複数選択後の削除で確認ダイアログが出る／キャンセルで削除されない',
      (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await tester.longPress(find.byType(WardrobeItemCard).first);
    await tester.pumpAndSettle();
    expect(find.text('1件選択中'), findsOneWidget);

    await tester.tap(find.widgetWithText(ElevatedButton, '削除（1）'));
    await tester.pumpAndSettle();

    expect(find.text('選択した1件を削除しますか？'), findsOneWidget);

    await tester.tap(find.text('キャンセル'));
    await tester.pumpAndSettle();

    // ダイアログが閉じ、選択モードは継続（削除されていない）
    expect(find.text('選択した1件を削除しますか？'), findsNothing);
    expect(find.text('1件選択中'), findsOneWidget);
  });

  // 破棄系（MockData を変更）は最後に実行
  testWidgets('削除確定で一覧から消え、選択モードが終了する', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    final before = MockData.instance.items.length;

    await tester.longPress(find.byType(WardrobeItemCard).first);
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(ElevatedButton, '削除（1）'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('削除する'));
    await tester.pumpAndSettle();

    // 選択モード終了（通常の「選択」ボタンに戻る）
    expect(find.text('選択'), findsOneWidget);
    expect(MockData.instance.items.length, before - 1);
  });
}
