import 'dart:io';

import 'package:closetta/config/legal_config.dart';
import 'package:closetta/core/providers.dart';
import 'package:closetta/data/datasources/mock/mock_data.dart';
import 'package:closetta/features/legal/legal_content.dart';
import 'package:closetta/features/legal/screens/contact_screen.dart';
import 'package:closetta/features/legal/screens/legal_document_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase PROD-5：法務画面・お問い合わせ・同意保存。
void main() {
  group('LegalDoc', () {
    test('各ドキュメントのタイトルと下書き本文がある', () {
      expect(LegalDoc.terms.title, '利用規約');
      expect(LegalDoc.privacy.title, 'プライバシーポリシー');
      expect(LegalDoc.tokushoho.title, '特定商取引法に基づく表記');
      for (final d in LegalDoc.values) {
        expect(d.draftBody.trim().isNotEmpty, isTrue, reason: d.title);
      }
    });

    test('externalUrl は未設定なら空（アプリ内下書きにフォールバック）', () {
      // .env / dart-define 未設定の既定は空。
      expect(LegalDoc.terms.externalUrl, isEmpty);
    });
  });

  group('LegalDocumentScreen', () {
    Future<void> pump(WidgetTester tester, LegalDoc doc) async {
      await tester.pumpWidget(
        MaterialApp(home: LegalDocumentScreen(doc: doc)),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('利用規約の本文が表示される', (tester) async {
      await pump(tester, LegalDoc.terms);
      expect(find.text('利用規約'), findsWidgets); // AppBar タイトル
      expect(find.textContaining('第1条'), findsOneWidget);
    });

    testWidgets('特商法の本文が表示される', (tester) async {
      await pump(tester, LegalDoc.tokushoho);
      expect(find.textContaining('販売事業者'), findsOneWidget);
    });
  });

  group('ContactScreen', () {
    testWidgets('メール導線が表示される', (tester) async {
      // ContactScreen は FAQ 連携で ConsumerStatefulWidget になったため
      // ProviderScope が必要。
      await tester.pumpWidget(
        const ProviderScope(child: MaterialApp(home: ContactScreen())),
      );
      await tester.pumpAndSettle();
      expect(find.text('メールで問い合わせる'), findsOneWidget);
      expect(find.textContaining(LegalConfig.contactEmail), findsOneWidget);
    });
  });

  group('同意保存（ConsentRepository・mock）', () {
    tearDown(() {
      MockData.instance.consentedTermsVersion = null;
      MockData.instance.consentedPrivacyVersion = null;
    });

    test('recordCurrentConsent で現在バージョンが保存される', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await container.read(consentRepositoryProvider).recordCurrentConsent();
      expect(MockData.instance.consentedTermsVersion, LegalConfig.termsVersion);
      expect(MockData.instance.consentedPrivacyVersion,
          LegalConfig.privacyVersion);
    });
  });

  group('migration 0027（user_consents）', () {
    final sql =
        File('supabase/migrations/0027_user_consents.sql').readAsStringSync();
    test('本人のみ RLS・バージョンと日時・upsert 用 unique', () {
      expect(sql.contains('user_consents'), isTrue);
      expect(sql.contains('version text not null'), isTrue);
      expect(sql.contains('agreed_at'), isTrue);
      expect(sql.contains('unique (user_id, document)'), isTrue);
      expect(sql.contains('enable row level security'), isTrue);
      expect(sql.contains('auth.uid() = user_id'), isTrue);
    });
  });
}
