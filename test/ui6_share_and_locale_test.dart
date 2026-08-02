import 'dart:io';

import 'package:closetta/app.dart';
import 'package:closetta/core/providers.dart';
import 'package:closetta/core/theme/app_theme.dart';
import 'package:closetta/core/theme/closetta_brand.dart';
import 'package:closetta/data/models/share_card_payload.dart';
import 'package:closetta/data/models/wardrobe_item.dart';
import 'package:closetta/features/home/widgets/utility_section.dart';
import 'package:closetta/features/share_card/share_card_sheet.dart';
import 'package:closetta/features/share_card/widgets/share_card_content.dart';
import 'package:closetta/shared/widgets/app_bottom_navigation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_auth_repository.dart';

/// Phase UI-6 §35：共有カード・日本語ローカライズ・導線。

const _items = <WardrobeItem>[
  WardrobeItem(
      id: 'm1',
      userId: 'u',
      itemName: '白ブラウス',
      mainCategory: 'トップス',
      color: '白'),
  WardrobeItem(id: 'm2', userId: 'u', itemName: '黒パンツ', mainCategory: 'ボトムス'),
  WardrobeItem(id: 'm3', userId: 'u', itemName: '白スニーカー', mainCategory: '靴'),
  WardrobeItem(id: 'm4', userId: 'u', itemName: 'トートバッグ', mainCategory: 'バッグ'),
];

Widget _sheetHost(ShareCardPayload payload) => ProviderScope(
      child: MaterialApp(
        home: Consumer(builder: (context, ref, _) {
          return Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => showShareCardSheet(context, ref, payload),
                child: const Text('open'),
              ),
            ),
          );
        }),
      ),
    );

Widget _contentHost(ShareCardPayload payload, {int imageCount = 0}) =>
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: SizedBox(
            width: 340,
            child: ShareCardContent(
              payload: payload,
              images: List<ImageProvider?>.filled(imageCount, null),
            ),
          ),
        ),
      ),
    );

void main() {
  group('共有プレビューシート（§24・§25）', () {
    testWidgets('固定デザイン1種類でデザイン選択UIがない', (tester) async {
      await tester.pumpWidget(_sheetHost(
          ShareCardPayload.fromOutfit(title: '今日のコーデ', items: _items)));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.text('共有カード'), findsOneWidget);
      expect(find.text('共有する前にプレビューを確認できます'), findsOneWidget);
      expect(find.text('共有する'), findsOneWidget);
      expect(find.text('キャンセル'), findsOneWidget);
      // 「デザインを選んで」という誤解を招く文言を出さない
      expect(find.textContaining('デザインを選んで'), findsNothing);
      expect(find.text('テンプレート'), findsNothing);
      expect(find.text('背景色'), findsNothing);
      expect(find.text('ライト'), findsNothing);
      expect(find.text('ダーク'), findsNothing);
    });

    testWidgets('キャンセルで閉じる', (tester) async {
      await tester
          .pumpWidget(_sheetHost(ShareCardPayload.fromItem(_items.first)));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('キャンセル'));
      await tester.pumpAndSettle();
      expect(find.text('共有カード'), findsNothing);
    });
  });

  group('共有カード出力（§26）', () {
    testWidgets('画像1〜4枚・画像なしで破綻しない', (tester) async {
      for (final count in [0, 1, 2, 3, 4]) {
        await tester.pumpWidget(_contentHost(
          ShareCardPayload.fromOutfit(
              title: 'テストコーデ',
              items: _items.take(count == 0 ? 1 : count).toList()),
          imageCount: count,
        ));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '画像$count枚');
      }
    });

    testWidgets('長いタイトル・メモでもOverflowしない', (tester) async {
      await tester.pumpWidget(_contentHost(
        ShareCardPayload.fromWearLog(
          dateLabel: '2026年8月2日',
          items: _items,
          memo: 'とてもとてもとても長いメモ本文をここに入れて折り返しを確認します。' * 3,
        ),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    test('URL・QR・価格・スコアを出力しない（ソース検査）', () {
      final src =
          File('lib/features/share_card/widgets/share_card_content.dart')
              .readAsStringSync();
      expect(src.contains('QrImage'), isFalse);
      expect(src.contains('https://'), isFalse);
      expect(src.contains('expectedPrice'), isFalse);
      expect(src.contains('score'), isFalse);
    });

    test('出力配色は固定ブランド（端末テーマに依存しない）', () {
      final src =
          File('lib/features/share_card/widgets/share_card_content.dart')
              .readAsStringSync();
      // ブランドの背景・文字・アクセント
      expect(src.contains('Color(0xFFFAF7F5)'), isTrue);
      expect(src.contains('Color(0xFF2D2320)'), isTrue);
      expect(src.contains('Color(0xFFBD6D7D)'), isTrue);
      // Theme.of(context) の動的色をキャプチャへ使わない
      expect(src.contains('Theme.of(context)'), isFalse);
    });

    test('画像fitの既存仕様を維持する', () {
      expect(shareCardImageFitForCategory('靴'), BoxFit.contain);
      expect(shareCardImageFitForCategory('バッグ'), BoxFit.contain);
      expect(shareCardImageFitForCategory('小物'), BoxFit.contain);
      expect(shareCardImageFitForCategory('トップス'), BoxFit.cover);
      expect(
        shareCardImageFit(
            category: '靴', slotSize: ShareCardImageSlotSize.small),
        BoxFit.cover,
      );
    });
  });

  group('日本語ローカライズ（§28）', () {
    testWidgets('MaterialApp に日本語ロケールとdelegateが設定されている', (tester) async {
      final container = ProviderContainer(overrides: [
        authRepositoryProvider
            .overrideWithValue(FakeAuthRepository(loggedIn: true)),
      ]);
      addTearDown(container.dispose);
      await tester.pumpWidget(UncontrolledProviderScope(
          container: container, child: const ClosettaApp()));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle(const Duration(milliseconds: 200));

      final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(app.locale, const Locale('ja', 'JP'));
      expect(app.supportedLocales, contains(const Locale('ja', 'JP')));
      expect(app.localizationsDelegates, isNotNull);
      expect(
        app.localizationsDelegates!
            .any((d) => d == GlobalMaterialLocalizations.delegate),
        isTrue,
      );
    });

    testWidgets('DatePicker のボタンが日本語になる', (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        locale: const Locale('ja', 'JP'),
        supportedLocales: const [Locale('ja', 'JP')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showDatePicker(
                context: context,
                initialDate: DateTime(2026, 8, 2),
                firstDate: DateTime(2020),
                lastDate: DateTime(2026, 8, 2),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.text('キャンセル'), findsOneWidget);
      expect(find.text('OK'), findsOneWidget);
      expect(find.text('Cancel'), findsNothing);
    });

    test('DatePicker は固定ブランド色になる', () {
      final t = AppTheme.light;
      expect(t.datePickerTheme.backgroundColor, ClosettaBrand.surface);
      expect(t.datePickerTheme.headerBackgroundColor, ClosettaBrand.primary);
    });
  });

  group('購入予定メモへの導線（§3）', () {
    testWidgets('ホームの「便利な機能」から到達できる', (tester) async {
      tester.view.physicalSize = const Size(420 * 3, 1600 * 3);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final container = ProviderContainer(overrides: [
        authRepositoryProvider
            .overrideWithValue(FakeAuthRepository(loggedIn: true)),
      ]);
      addTearDown(container.dispose);
      await tester.pumpWidget(UncontrolledProviderScope(
          container: container, child: const ClosettaApp()));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle(const Duration(milliseconds: 200));

      await tester.scrollUntilVisible(
          find.byKey(UtilitySection.purchaseMemoKey), 200,
          scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();

      expect(find.text('便利な機能'), findsOneWidget);
      expect(find.text('購入予定メモ'), findsOneWidget);
      expect(find.text('気になるアイテムを残して、買う前に整理'), findsOneWidget);

      await tester.tap(find.byKey(UtilitySection.purchaseMemoKey));
      await tester.pumpAndSettle();
      expect(find.text('気になるアイテムを、買う前に整理'), findsOneWidget);
    });

    test('下部ナビは4項目のまま', () {
      expect(AppBottomNavigation.tabs.length, 4);
      expect(
        AppBottomNavigation.tabs.map((t) => t.label).toList(),
        ['ホーム', 'クローゼット', '提案', '記録'],
      );
    });
  });
}
