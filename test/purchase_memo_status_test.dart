import 'package:closetta/features/purchase_memo/screens/purchase_memo_screen.dart';
import 'package:closetta/features/purchase_memo/widgets/purchase_memo_card.dart';
import 'package:closetta/features/purchase_memo/widgets/purchase_memo_status_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase 5.21：購入予定メモのステータスUIを1行固定セグメント化。
Widget _app() => const ProviderScope(
      child: MaterialApp(home: PurchaseMemoScreen()),
    );

void main() {
  testWidgets('ステータスは1行固定セグメントで、TabBar/Wrap/Dropdown/GridViewではない',
      (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    expect(find.byType(PurchaseMemoStatusSelector), findsOneWidget);
    // 横スクロールタブ・2段折り返し・Dropdown・2列固定にしない
    expect(find.byType(TabBar), findsNothing);
    expect(find.byType(Wrap), findsNothing);
    expect(find.byType(DropdownButtonFormField), findsNothing);
    expect(find.byType(GridView), findsNothing);

    // 短縮ラベルが1行で見える
    expect(find.text('検討'), findsOneWidget);
    expect(find.text('保留'), findsOneWidget);
    expect(find.text('買う'), findsOneWidget);
    expect(find.text('済'), findsOneWidget);
    expect(find.text('見送り'), findsOneWidget);
  });

  testWidgets('ステータスを切り替えると一覧が絞り込まれる', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    // 既定（検討）には mock の購入予定メモが表示される
    expect(find.byType(PurchaseMemoCard), findsOneWidget);
    expect(find.textContaining('白スニーカー'), findsOneWidget);

    // 「見送り」に切り替えると該当なし
    await tester.tap(find.text('見送り'));
    await tester.pumpAndSettle();

    expect(find.byType(PurchaseMemoCard), findsNothing);
    expect(find.text('このステータスのメモはありません'), findsOneWidget);
  });
}
