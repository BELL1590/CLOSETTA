import 'dart:io';

import 'package:closetta/config/legal_config.dart';
import 'package:closetta/core/constants/app_constants.dart';
import 'package:closetta/core/router/route_names.dart';
import 'package:closetta/features/legal/ai_data_usage_content.dart';
import 'package:closetta/features/legal/legal_content.dart';
import 'package:closetta/features/legal/screens/ai_data_usage_screen.dart';
import 'package:closetta/features/legal/screens/contact_screen.dart';
import 'package:closetta/features/legal/screens/legal_document_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

/// Phase UI-7 §38 / §40：法務文書・AIデータ利用ページ・お問い合わせ。

Future<void> _pumpDoc(WidgetTester tester, LegalDoc doc,
    {Size size = const Size(390, 1600), double textScale = 1.0}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(MaterialApp(home: LegalDocumentScreen(doc: doc)));
  await tester.pumpAndSettle();
}

/// AIデータ利用ページを GoRouter 配下で開く（関連リンクの遷移を検証するため）。
Future<GoRouter> _pumpAiPage(WidgetTester tester,
    {Size size = const Size(390, 3800)}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final router = GoRouter(
    initialLocation: RouteNames.aiDataUsage,
    routes: [
      GoRoute(
        path: RouteNames.aiDataUsage,
        builder: (_, __) => const AiDataUsageScreen(),
      ),
      GoRoute(
        path: RouteNames.legal,
        builder: (_, state) => LegalDocumentScreen(
            doc: (state.extra as LegalDoc?) ?? LegalDoc.terms),
      ),
      GoRoute(
        path: RouteNames.contact,
        builder: (_, __) => const ContactScreen(),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
      ProviderScope(child: MaterialApp.router(routerConfig: router)));
  await tester.pumpAndSettle();
  return router;
}

void main() {
  group('法務文書画面（§38）', () {
    testWidgets('固定ブランドヘッダーで、AppBar を使わない', (tester) async {
      await _pumpDoc(tester, LegalDoc.terms);
      expect(find.byType(AppBar), findsNothing);
      expect(find.text('利用規約'), findsOneWidget);
      expect(find.byTooltip('戻る'), findsOneWidget);
    });

    testWidgets('公開URLなしはアプリ内本文を SelectableText で表示する', (tester) async {
      // 既定（.env 未設定）は外部URLなし。
      expect(LegalDoc.terms.externalUrl, isEmpty);
      await _pumpDoc(tester, LegalDoc.terms);
      expect(find.byType(SelectableText), findsOneWidget);
      expect(find.textContaining('第1条'), findsOneWidget);
      expect(find.byKey(LegalDocumentScreen.openExternalKey), findsNothing);
    });

    testWidgets('未入力プレースホルダーが残る文書は下書きである旨を明示する', (tester) async {
      await _pumpDoc(tester, LegalDoc.tokushoho);
      expect(find.text(LegalContent.draftNotice), findsOneWidget);
      expect(find.textContaining('販売事業者'), findsOneWidget);
    });

    testWidgets('プレースホルダーのない文書には下書き注記を出さない', (tester) async {
      expect(LegalDoc.privacy.hasPlaceholder, isFalse);
      await _pumpDoc(tester, LegalDoc.privacy);
      expect(find.text(LegalContent.draftNotice), findsNothing);
      expect(find.textContaining('取得する情報'), findsOneWidget);
    });

    testWidgets('長文・フォント1.5倍でも例外が出ない', (tester) async {
      for (final doc in LegalDoc.values) {
        await _pumpDoc(tester, doc,
            size: const Size(320, 4200), textScale: 1.5);
        expect(tester.takeException(), isNull, reason: doc.title);
      }
    });

    test('公開URLありのときは下書き本文の代わりに要約を出す', () {
      for (final doc in LegalDoc.values) {
        expect(doc.externalSummary.trim(), isNotEmpty, reason: doc.title);
        // 要約に未入力プレースホルダーを含めない
        expect(LegalContent.hasPlaceholder(doc.externalSummary), isFalse,
            reason: doc.title);
      }
      final src = File('lib/features/legal/screens/legal_document_screen.dart')
          .readAsStringSync();
      // 外部URLありの分岐では draftBody を表示しない
      expect(src.contains('_externalBody'), isTrue);
      expect(
        src.split('_externalBody')[2].split('_inAppBody').first.contains(
              'draftBody',
            ),
        isFalse,
      );
    });

    test('外部URLは https のみ許可し、例外全文を出さない', () {
      final src = File('lib/features/legal/screens/legal_document_screen.dart')
          .readAsStringSync();
      expect(src.contains("isScheme('https')"), isTrue);
      expect(src.contains('LaunchMode.externalApplication'), isTrue);
      expect(src.contains('\$e'), isFalse);
      expect(src.contains('webview_flutter'), isFalse);
      expect(src.contains('WebViewWidget'), isFalse);
    });
  });

  group('AI機能とデータ利用について（§38）', () {
    testWidgets('ページ名が「AI機能とデータ利用について」で、同意UIがない', (tester) async {
      await _pumpAiPage(tester);
      expect(find.text('AI機能とデータ利用について'), findsWidgets);
      // 情報提供ページ：同意チェック・スイッチ・同意ボタンを置かない
      expect(find.byType(Switch), findsNothing);
      expect(find.byType(Checkbox), findsNothing);
      expect(find.byType(CheckboxListTile), findsNothing);
      expect(find.textContaining('同意します'), findsNothing);
      expect(find.textContaining('AI学習同意'), findsNothing);
    });

    testWidgets('主要な見出しが並ぶ', (tester) async {
      await _pumpAiPage(tester);
      for (final s in AiDataUsageContent.sections) {
        expect(find.text(s.heading), findsOneWidget, reason: s.heading);
      }
    });

    testWidgets('利用規約・プライバシー・お問い合わせへのリンクがある', (tester) async {
      await _pumpAiPage(tester);
      expect(find.text('関連文書・お問い合わせ'), findsOneWidget);

      await tester.tap(find.text('プライバシーポリシー'));
      await tester.pumpAndSettle();
      expect(find.textContaining('取得する情報'), findsOneWidget);
    });

    testWidgets('お問い合わせへ遷移できる', (tester) async {
      await _pumpAiPage(tester);
      await tester.tap(find.text('お問い合わせ'));
      await tester.pumpAndSettle();
      expect(find.byType(ContactScreen), findsOneWidget);
    });

    test('本文は1ファイルへ集約し、UIへ長文を埋め込まない', () {
      expect(AiDataUsageContent.sections.length, greaterThanOrEqualTo(5));
      final ui = File('lib/features/legal/screens/ai_data_usage_screen.dart')
          .readAsStringSync();
      // 画面側の日本語リテラルは見出し・ラベル程度に留める（長文は content 側）。
      final longLiterals = RegExp(r"'[^'\n]{80,}'").allMatches(ui);
      expect(longLiterals, isEmpty);
    });

    test('断定を避けた表現になっている（未確認の学習可否を書かない）', () {
      final body = [
        AiDataUsageContent.summary,
        ...AiDataUsageContent.sections.map((s) => s.body),
      ].join('\n');
      expect(body.contains('絶対に学習されません'), isFalse);
      expect(body.contains('画像は学習されます'), isFalse);
      // 実装から確認できる事実は書いてよい
      expect(body.contains('EXIF'), isTrue);
      expect(AiDataUsageContent.summary.contains('APIキーはアプリに含めていません'), isTrue);
    });
  });

  group('お問い合わせ（§40）', () {
    Future<void> pump(WidgetTester tester,
        {Size size = const Size(390, 1800), double textScale = 1.0}) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      // ContactScreen は FAQ 連携で ConsumerStatefulWidget になったため
      // ProviderScope が必要。
      await tester.pumpWidget(
        const ProviderScope(child: MaterialApp(home: ContactScreen())),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('案内・メールボタン・送信先が表示される', (tester) async {
      await pump(tester);
      expect(find.text('お問い合わせ'), findsOneWidget);
      // OPS-3 でアプリ内問い合わせを足したため案内文言を更新した。
      expect(find.text('解決しない場合は、アプリ内から、またはメールでご連絡ください。'), findsOneWidget);
      expect(find.byKey(ContactScreen.mailButtonKey), findsOneWidget);
      expect(find.text('送信先'), findsOneWidget);
      expect(find.text(LegalConfig.contactEmail), findsOneWidget);
      expect(find.byKey(ContactScreen.copyEmailKey), findsOneWidget);
    });

    testWidgets('フォームURL未設定ならフォームボタンを出さない', (tester) async {
      expect(LegalConfig.contactFormUrl, isEmpty);
      await pump(tester);
      expect(find.byKey(ContactScreen.formButtonKey), findsNothing);
    });

    testWidgets('送信時に含まれる情報はアプリ名・バージョン・OSのみ', (tester) async {
      await pump(tester);
      expect(find.text('送信時に含まれる情報'), findsOneWidget);
      expect(
          find.textContaining(
              'アプリ: ${AppConstants.appName} v${AppConstants.appVersion}'),
          findsOneWidget);
    });

    testWidgets('320px・フォント1.5倍でも例外が出ない', (tester) async {
      await pump(tester, size: const Size(320, 2200), textScale: 1.5);
      expect(tester.takeException(), isNull);
    });

    test('mailto 本文に user ID・メール・Token・端末識別子を含めない', () {
      final body = ContactScreen.mailBody('iOS');
      expect(body.contains('CLOSETTA'), isTrue);
      expect(body.contains('v${AppConstants.appVersion}'), isTrue);
      expect(body.contains('iOS'), isTrue);
      for (final banned in [
        'user_id',
        'userId',
        'token',
        'Token',
        'jwt',
        'device',
        '@',
      ]) {
        expect(body.contains(banned), isFalse, reason: banned);
      }
    });

    test('無効なメールでは mailto を実行しない・WebViewを使わない', () {
      final src = File('lib/features/legal/screens/contact_screen.dart')
          .readAsStringSync();
      expect(src.contains('isValidContactEmail'), isTrue);
      expect(src.contains("isScheme('https')"), isTrue);
      expect(src.contains('webview_flutter'), isFalse);
      expect(src.contains('WebViewWidget'), isFalse);
      // 例外全文を画面へ出さない
      expect(src.contains('\$e)'), isFalse);
    });
  });
}
