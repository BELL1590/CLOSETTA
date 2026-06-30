import 'package:closetta/data/datasources/mock/mock_data.dart';
import 'package:closetta/data/models/purchase_memo.dart';
import 'package:closetta/data/repositories/purchase_memo_repository.dart';
import 'package:closetta/features/purchase_memo/screens/purchase_memo_screen.dart';
import 'package:closetta/features/purchase_memo/widgets/purchase_memo_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase 5.22：購入予定メモの複数選択・一括削除。データ層は mock。
Widget _app() => const ProviderScope(
      child: MaterialApp(home: PurchaseMemoScreen()),
    );

void _addConsidering(String name, {String? image}) {
  MockData.instance.addMemo(PurchaseMemo(
    id: '',
    userId: 'mock-user',
    itemName: name,
    status: 'considering',
    imageStoragePath: image,
  ));
}

void main() {
  testWidgets('長押しで選択モードに入り、タップで選択/解除できる', (tester) async {
    _addConsidering('追加A');
    _addConsidering('追加B');
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await tester.longPress(find.byType(PurchaseMemoCard).first);
    await tester.pumpAndSettle();
    expect(find.text('1件選択中'), findsOneWidget);

    await tester.tap(find.byType(PurchaseMemoCard).at(1));
    await tester.pumpAndSettle();
    expect(find.text('2件選択中'), findsOneWidget);
    // 選択中カードにチェックアイコン
    expect(find.byIcon(Icons.check_circle), findsWidgets);
  });

  testWidgets('キャンセルで選択モードが解除される', (tester) async {
    _addConsidering('追加C');
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await tester.longPress(find.byType(PurchaseMemoCard).first);
    await tester.pumpAndSettle();
    expect(find.textContaining('件選択中'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(find.textContaining('件選択中'), findsNothing);
    expect(find.text('選択'), findsOneWidget);
  });

  testWidgets('repository.bulkDeleteMemos（mock）で件数が減る', (tester) async {
    final repo = PurchaseMemoRepository();
    _addConsidering('一括A', image: 'mock-user/x/original.jpg');
    _addConsidering('一括B');
    final before = MockData.instance.memos.length;
    final ids = MockData.instance.memos.take(2).map((m) => m.id).toList();

    final deleted = await repo.bulkDeleteMemos(ids);
    expect(deleted, 2);
    expect(MockData.instance.memos.length, before - 2);
  });

  // 破棄系（MockData を空にする）は最後に実行
  testWidgets('全選択→一括削除で確認ダイアログが出て、削除後に空状態になる',
      (tester) async {
    _addConsidering('削除対象1');
    _addConsidering('削除対象2');
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    // 選択モードに入って全選択
    await tester.tap(find.text('選択'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('全選択'));
    await tester.pumpAndSettle();

    // 削除ボタン → 確認ダイアログ
    await tester.tap(find.textContaining('削除（'));
    await tester.pumpAndSettle();
    expect(find.textContaining('購入予定メモを削除しますか'), findsOneWidget);

    await tester.tap(find.text('削除する'));
    await tester.pumpAndSettle();

    // すべて削除 → 検討ステータスは空状態、選択モード解除
    expect(find.text('このステータスのメモはありません'), findsOneWidget);
    expect(find.textContaining('件選択中'), findsNothing);
    expect(MockData.instance.memos.where((m) => m.status == 'considering'),
        isEmpty);
  });
}
