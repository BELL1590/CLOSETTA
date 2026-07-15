import 'package:closetta/data/datasources/mock/mock_data.dart';
import 'package:closetta/features/wear_log/screens/wear_log_screen.dart';
import 'package:closetta/shared/widgets/wardrobe_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase UI-7E：CLOSETTA Rose 専用 着用記録画面。
/// 保存・集計・事前選択は既存処理を共有し、UI状態を検証する。
void main() {
  tearDown(() {
    MockData.instance.user =
        MockData.instance.user.copyWith(designTheme: 'standard');
  });

  void useRose() {
    MockData.instance.user =
        MockData.instance.user.copyWith(designTheme: 'closettaRose');
  }

  Future<void> pump(
    WidgetTester tester, {
    List<String> initialItemIds = const [],
    Size size = const Size(390, 2400),
    double textScale = 1.0,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
          child: WearLogScreen(initialItemIds: initialItemIds),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  group('スキン分岐', () {
    testWidgets('closettaRose なら Rose 着用記録画面', (tester) async {
      useRose();
      await pump(tester);
      expect(find.text('着用を記録'), findsWidgets); // AppBar＋CTA
      expect(find.text('着たアイテムを選択'), findsOneWidget);
      // 既存 standard の AppBar 見出しは出ない
      expect(find.text('着用記録'), findsNothing);
    });

    testWidgets('standard では既存画面のまま', (tester) async {
      await pump(tester);
      expect(find.text('着用記録'), findsOneWidget);
      expect(find.text('着たアイテムを選択'), findsNothing);
    });
  });

  group('選択・保存CTA', () {
    testWidgets('0件では保存CTAが disabled', (tester) async {
      useRose();
      await pump(tester);
      final cta = tester.widget<ElevatedButton>(find.ancestor(
        of: find.text('着用を記録'),
        matching: find.byType(ElevatedButton),
      ));
      expect(cta.onPressed, isNull);
    });

    testWidgets('アイテム選択でCTA有効化＋選択件数表示', (tester) async {
      useRose();
      await pump(tester);
      // mock の先頭アイテムをタップ（グリッドの最初の画像タイル）
      await tester.tap(find.byType(WardrobeImage).first, warnIfMissed: false);
      await tester.pumpAndSettle();

      expect(find.text('選択中 1件'), findsOneWidget);
      final cta = tester.widget<ElevatedButton>(find.ancestor(
        of: find.text('1点の着用を記録'),
        matching: find.byType(ElevatedButton),
      ));
      expect(cta.onPressed, isNotNull);
    });

    testWidgets('item detail からの事前選択を維持', (tester) async {
      useRose();
      final id = MockData.instance.items.first.id;
      await pump(tester, initialItemIds: [id]);
      expect(find.text('選択中 1件'), findsOneWidget);
      expect(find.text('1点の着用を記録'), findsOneWidget);
    });
  });

  group('レスポンシブ', () {
    testWidgets('320px 幅・textScale 1.3 で overflow しない', (tester) async {
      useRose();
      await pump(tester,
          size: const Size(320, 2600), textScale: 1.3);
      expect(tester.takeException(), isNull);
    });
  });
}
