import 'package:closetta/data/models/wardrobe_item.dart';
import 'package:closetta/features/item_form/screens/item_form_screen.dart';
import 'package:closetta/shared/widgets/wardrobe_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase 5.11：画像入力の選択シート（写真/カメラ/削除/キャンセル）。
Widget _app(Widget home) => ProviderScope(
      child: MaterialApp(home: home),
    );

void main() {
  testWidgets('新規登録：画像追加で「写真から選ぶ」「カメラで撮る」が出る（削除なし）', (tester) async {
    await tester.pumpWidget(_app(const ItemFormScreen()));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.add_a_photo_outlined));
    await tester.pumpAndSettle();

    expect(find.text('写真から選ぶ'), findsOneWidget);
    expect(find.text('カメラで撮る'), findsOneWidget);
    expect(find.text('画像を削除'), findsNothing);
  });

  testWidgets('既存画像ありの編集：「画像を削除」も出る', (tester) async {
    const item = WardrobeItem(
      id: 'e1',
      userId: 'u',
      itemName: '白シャツ',
      mainCategory: 'トップス',
      imageStoragePath: 'u/e1/original.jpg',
    );
    await tester.pumpWidget(_app(const ItemFormScreen(item: item)));
    await tester.pumpAndSettle();

    // 編集時は既存画像（WardrobeImage）が表示される。「写真を変更」で選択シートを開く。
    expect(find.byType(WardrobeImage), findsWidgets);
    await tester.scrollUntilVisible(find.text('写真を変更'), 120,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('写真を変更'));
    await tester.pumpAndSettle();

    expect(find.text('写真から選ぶ'), findsOneWidget);
    expect(find.text('カメラで撮る'), findsOneWidget);
    expect(find.text('画像を削除'), findsOneWidget);
  });

  testWidgets('キャンセルでシートが閉じ、クラッシュしない', (tester) async {
    await tester.pumpWidget(_app(const ItemFormScreen()));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.add_a_photo_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.text('キャンセル'));
    await tester.pumpAndSettle();

    expect(find.text('写真から選ぶ'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
