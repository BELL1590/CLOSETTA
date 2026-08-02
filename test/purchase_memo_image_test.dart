import 'package:closetta/data/models/purchase_memo.dart';
import 'package:closetta/features/purchase_memo/screens/purchase_memo_form_screen.dart';
import 'package:closetta/features/purchase_memo/widgets/purchase_memo_card.dart';
import 'package:closetta/features/purchase_memo/widgets/purchase_memo_checklist.dart';
import 'package:closetta/features/purchase_memo/widgets/purchase_memo_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase 5.21：購入予定メモの画像・買う前チェックUI。
Widget _wrap(Widget child) => ProviderScope(
      child: MaterialApp(home: Scaffold(body: child)),
    );

void main() {
  testWidgets('一覧カードはサムネイル領域（PurchaseMemoImage）を持つ', (tester) async {
    const memo = PurchaseMemo(
        id: 'm', userId: 'u', itemName: '黒のローファー', expectedPrice: 8000);
    await tester.pumpWidget(_wrap(PurchaseMemoCard(
      memo: memo,
      onTap: () {},
      onStatusChange: (_) {},
      onDelete: () {},
    )));
    await tester.pumpAndSettle();

    expect(find.byType(PurchaseMemoImage), findsOneWidget);
    expect(find.text('黒のローファー'), findsOneWidget);
    // 画像なしはプレースホルダー（買い物袋アイコン）
    expect(find.byIcon(Icons.shopping_bag_outlined), findsOneWidget);
    // 買う前チェック進捗
    expect(find.textContaining('チェック 0/5'), findsOneWidget);
  });

  testWidgets('買う前チェックをタップすると進捗と判定が変わる', (tester) async {
    Map<String, bool> values = {};
    await tester.pumpWidget(_wrap(StatefulBuilder(
      builder: (context, setState) => PurchaseMemoChecklist(
        values: values,
        onChanged: (v) => setState(() => values = v),
      ),
    )));
    await tester.pumpAndSettle();

    expect(find.text('チェック 0/5'), findsOneWidget);
    expect(find.text('今回は見送りでもいいかも'), findsOneWidget);

    // 4項目チェック → 良い買い物かも
    for (final item in PrePurchaseCheck.items.take(4)) {
      await tester.tap(find.text(item.$2));
      await tester.pumpAndSettle();
    }
    expect(find.text('チェック 4/5'), findsOneWidget);
    expect(find.text('良い買い物かも'), findsOneWidget);
  });

  testWidgets('新規フォームに画像追加（写真/カメラ）の導線がある', (tester) async {
    await tester.pumpWidget(_wrap(const PurchaseMemoFormScreen()));
    await tester.pumpAndSettle();

    expect(find.text('写真を追加（任意）'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.add_a_photo_outlined));
    await tester.pumpAndSettle();

    expect(find.text('写真から選ぶ'), findsOneWidget);
    expect(find.text('カメラで撮る'), findsOneWidget);
    // 新規（既存画像なし）では削除は出ない
    expect(find.text('画像を削除'), findsNothing);
  });
}
