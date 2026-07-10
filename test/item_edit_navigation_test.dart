import 'package:closetta/app.dart';
import 'package:closetta/core/providers.dart';
import 'package:closetta/core/router/app_router.dart';
import 'package:closetta/core/router/route_names.dart';
import 'package:closetta/data/models/wardrobe_item.dart';
import 'package:closetta/features/item_form/screens/item_form_screen.dart';
import 'package:closetta/shared/widgets/wardrobe_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_auth_repository.dart';

/// Hotfix: アイテム詳細「編集」→ 既存アイテム編集画面になること（新規登録にならない）。
/// 実ルーターを起動し、extra:item が ItemFormScreen(item:) へ渡ることを end-to-end で検証する。
void main() {
  Future<ProviderContainer> boot(WidgetTester tester) async {
    final container = ProviderContainer(overrides: [
      authRepositoryProvider
          .overrideWithValue(FakeAuthRepository(loggedIn: true)),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const ClosettaApp()),
    );
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    return container;
  }

  testWidgets('itemForm へ extra:item を渡すと編集モードになる（新規登録にならない）',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 4000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final container = await boot(tester);

    const item = WardrobeItem(
      id: 'edit-1',
      userId: 'mock-user',
      itemName: 'テスト上着',
      mainCategory: 'アウター',
      subCategory: 'ジャケット',
      color: '紺',
      season: ['春'],
      scene: ['通勤'],
      trendTags: ['シアー素材'],
    );
    // アイテム詳細の編集ボタンと同じ遷移（context.push(itemForm, extra: item)）。
    container.read(routerProvider).push(RouteNames.itemForm, extra: item);
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // 編集モード（新規登録の「アイテムを追加」ではない）。
    expect(find.text('アイテムを編集'), findsOneWidget);
    expect(find.text('アイテムを追加'), findsNothing);
    // ItemFormScreen に既存 item が渡っている。
    final screen =
        tester.widget<ItemFormScreen>(find.byType(ItemFormScreen));
    expect(screen.item, isNotNull);
    expect(screen.item!.id, 'edit-1');
    // 既存の名前が初期表示される。
    expect(find.text('テスト上着'), findsWidgets);
  });

  testWidgets('itemForm へ extra なしなら新規登録モード（item=null）', (tester) async {
    final container = await boot(tester);
    container.read(routerProvider).push(RouteNames.itemForm);
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    expect(find.text('アイテムを追加'), findsOneWidget);
    expect(find.text('アイテムを編集'), findsNothing);
    final screen =
        tester.widget<ItemFormScreen>(find.byType(ItemFormScreen));
    expect(screen.item, isNull);
  });

  testWidgets('編集時、既存の登録画像がプレビューに表示される', (tester) async {
    const item = WardrobeItem(
      id: 'img-1',
      userId: 'mock-user',
      itemName: '青シャツ',
      mainCategory: 'トップス',
      imageStoragePath: 'mock-user/img-1.jpg',
    );
    await tester.pumpWidget(const ProviderScope(
      child: MaterialApp(home: ItemFormScreen(item: item)),
    ));
    await tester.pumpAndSettle();

    // 既存画像は WardrobeImage で解決・表示される（プレースホルダーのままにしない）。
    expect(find.byType(WardrobeImage), findsWidgets);
    // 「写真を追加」プレースホルダー文言は出ない。
    expect(find.text('写真を追加'), findsNothing);
  });

  testWidgets('新規登録では画像プレビューは WardrobeImage を出さない', (tester) async {
    await tester.pumpWidget(const ProviderScope(
      child: MaterialApp(home: ItemFormScreen()),
    ));
    await tester.pumpAndSettle();
    expect(find.byType(WardrobeImage), findsNothing);
    expect(find.text('写真を追加'), findsOneWidget);
  });
}
