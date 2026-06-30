import 'package:closetta/features/purchase_memo/screens/purchase_memo_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase 5.20：購入予定メモのステータスUIを横スクロールタブ→Wrap化。
Widget _app() => const ProviderScope(
      child: MaterialApp(home: PurchaseMemoScreen()),
    );

void main() {
  testWidgets('ステータスは Wrap で表示され、横スクロールタブ(TabBar)ではない',
      (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    expect(find.byType(Wrap), findsWidgets);
    expect(find.byType(TabBar), findsNothing);
    // 2列固定/Dropdown化していない
    expect(find.byType(GridView), findsNothing);
    expect(find.byType(DropdownButtonFormField), findsNothing);

    // すべてのステータスが横スライドなしで見える
    expect(find.text('検討中'), findsOneWidget);
    expect(find.text('保留'), findsOneWidget);
    expect(find.text('買う予定'), findsOneWidget);
    expect(find.text('購入済み'), findsOneWidget);
    expect(find.text('見送り'), findsOneWidget);
  });

  testWidgets('ステータスを切り替えると一覧が絞り込まれる', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    // 既定（検討中）には mock の購入予定メモが表示される
    expect(find.textContaining('白スニーカー'), findsOneWidget);

    // 「見送り」に切り替えると該当なし
    await tester.tap(find.text('見送り'));
    await tester.pumpAndSettle();

    expect(find.textContaining('白スニーカー'), findsNothing);
    expect(find.text('このステータスのメモはありません'), findsOneWidget);
  });
}
