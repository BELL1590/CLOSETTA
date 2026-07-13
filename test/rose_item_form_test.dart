import 'package:closetta/data/datasources/mock/mock_data.dart';
import 'package:closetta/data/models/wardrobe_item.dart';
import 'package:closetta/features/item_form/screens/item_form_screen.dart';
import 'package:closetta/features/item_form/widgets/ai_image_tagging_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase UI-4：CLOSETTA Rose 専用アイテム登録・編集フォーム。
void main() {
  tearDown(() {
    MockData.instance.user =
        MockData.instance.user.copyWith(designTheme: 'standard');
  });

  void useRose() {
    MockData.instance.user =
        MockData.instance.user.copyWith(designTheme: 'closettaRose');
  }

  Future<void> pump(WidgetTester tester, {WardrobeItem? item}) async {
    tester.view.physicalSize = const Size(390, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(home: ItemFormScreen(item: item)),
    ));
    await tester.pumpAndSettle();
  }

  group('スキン分岐', () {
    testWidgets('closettaRose なら Rose フォーム（服の写真を追加/アイテムを登録）',
        (tester) async {
      useRose();
      await pump(tester);
      expect(find.text('服の写真を追加'), findsOneWidget);
      expect(find.text('AIで自動入力'), findsOneWidget);
      expect(find.text('アイテムを登録'), findsOneWidget);
      // 既存フォームのラベルは出ない
      expect(find.text('登録する'), findsNothing);
    });

    testWidgets('standard では既存フォームのまま', (tester) async {
      await pump(tester);
      expect(find.text('登録する'), findsOneWidget);
      expect(find.text('服の写真を追加'), findsNothing);
      expect(find.text('AIで自動入力'), findsNothing);
    });
  });

  group('Rose 新規登録フォーム', () {
    testWidgets('セクション・AI CTA・保存ボタンが表示される', (tester) async {
      useRose();
      await pump(tester);
      expect(find.text('アイテムを追加'), findsOneWidget);
      expect(find.text('写真からカテゴリ・色・季節を提案します'), findsOneWidget);
      // AI ボタンは画像未選択なので disabled 表示（既存仕様を再利用）
      expect(find.byType(AiImageTaggingButton), findsOneWidget);
      // ListView は遅延ビルドのため、スクロールしながらセクションを確認
      expect(find.text('基本情報'), findsWidgets);
      expect(find.text('分類'), findsWidgets);
      await tester.drag(find.byType(ListView), const Offset(0, -900));
      await tester.pumpAndSettle();
      expect(find.text('着用条件'), findsWidgets);
      await tester.drag(find.byType(ListView), const Offset(0, -900));
      await tester.pumpAndSettle();
      expect(find.text('購入情報'), findsWidgets);
      expect(find.text('メモ'), findsWidgets);
      // 新規では削除導線を出さない
      expect(find.text('このアイテムを削除'), findsNothing);
    });
  });

  group('Rose 編集フォーム', () {
    const item = WardrobeItem(
      id: 'rose-e1',
      userId: 'mock-user',
      itemName: 'ローズシャツ',
      mainCategory: 'トップス',
      subCategory: 'シャツ',
      brand: 'RoseBrand',
    );

    testWidgets('既存値が初期表示され、変更を保存/削除導線が出る', (tester) async {
      useRose();
      await pump(tester, item: item);
      expect(find.text('アイテムを編集'), findsOneWidget);
      expect(find.text('ローズシャツ'), findsOneWidget);
      expect(find.text('RoseBrand'), findsOneWidget);
      expect(find.text('変更を保存'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('このアイテムを削除'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('このアイテムを削除'), findsOneWidget);
    });

    testWidgets('削除確認 → キャンセルで削除されない / 削除するで mock から消える',
        (tester) async {
      useRose();
      // mock に実在するアイテムを編集対象にする
      final target = MockData.instance.items.first;
      await pump(tester, item: target);

      await tester.scrollUntilVisible(
        find.text('このアイテムを削除'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('このアイテムを削除'));
      await tester.pumpAndSettle();
      expect(find.text('このアイテムを削除しますか？'), findsOneWidget);
      expect(find.text('この操作は取り消せません。'), findsOneWidget);

      // キャンセル → 削除されない
      await tester.tap(find.text('キャンセル'));
      await tester.pumpAndSettle();
      expect(
          MockData.instance.items.any((i) => i.id == target.id), true);

      // 実行 → mock から消える
      await tester.scrollUntilVisible(
        find.text('このアイテムを削除'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('このアイテムを削除'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('削除する'));
      await tester.pumpAndSettle();
      expect(
          MockData.instance.items.any((i) => i.id == target.id), false);
    });
  });

  group('レスポンシブ', () {
    testWidgets('320px 幅・textScale 1.3 で overflow しない', (tester) async {
      tester.view.physicalSize = const Size(320, 2000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      useRose();
      await tester.pumpWidget(const ProviderScope(
        child: MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(1.3)),
            child: ItemFormScreen(),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
