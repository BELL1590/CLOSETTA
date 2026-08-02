import 'package:closetta/config/legal_config.dart';
import 'package:closetta/config/legal_env.dart';
import 'package:closetta/core/providers.dart';
import 'package:closetta/data/datasources/mock/mock_data.dart';
import 'package:closetta/data/models/user_profile.dart';
import 'package:closetta/data/repositories/auth_repository.dart';
import 'package:closetta/data/repositories/consent_repository.dart';
import 'package:closetta/domain/services/auth_controller.dart';
import 'package:closetta/features/legal/legal_content.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthState;

/// Phase PROD-5.1：認証方式に依らない同意ゲート・環境変数の検証。
class _StubAuthRepository extends AuthRepository {
  String? userId;
  _StubAuthRepository({this.userId});

  @override
  bool get isLoggedIn => userId != null;

  @override
  String? get currentUserId => userId;

  @override
  Stream<AuthState> authStateChanges() => const Stream.empty();

  @override
  Future<void> signOut() async {
    userId = null;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final originalUser = MockData.instance.user;
  setUp(() {
    MockData.instance.user =
        const UserProfile(id: 'u1', onboardingCompleted: true);
    MockData.instance.consentedTermsVersion = null;
    MockData.instance.consentedPrivacyVersion = null;
  });
  tearDown(() {
    MockData.instance.user = originalUser;
    MockData.instance.consentedTermsVersion = null;
    MockData.instance.consentedPrivacyVersion = null;
  });

  ProviderContainer containerFor(_StubAuthRepository repo) {
    final c = ProviderContainer(overrides: [
      authRepositoryProvider.overrideWithValue(repo),
    ]);
    addTearDown(c.dispose);
    return c;
  }

  group('同意ゲート（認証方式に依らない共通 post-auth）', () {
    test('未同意ユーザーは consentRequired=true（Google/Apple/OTP 共通）', () async {
      final c = containerFor(_StubAuthRepository(userId: 'u1'));
      c.read(authControllerProvider);
      await c.read(authControllerProvider.notifier).resolve();

      final state = c.read(authControllerProvider);
      expect(state, isA<Authenticated>());
      expect((state as Authenticated).consentRequired, isTrue);
    });

    test('同意済み（現行バージョン）なら consentRequired=false', () async {
      MockData.instance.consentedTermsVersion = LegalConfig.termsVersion;
      MockData.instance.consentedPrivacyVersion = LegalConfig.privacyVersion;
      final c = containerFor(_StubAuthRepository(userId: 'u1'));
      c.read(authControllerProvider);
      await c.read(authControllerProvider.notifier).resolve();

      expect((c.read(authControllerProvider) as Authenticated).consentRequired,
          isFalse);
    });

    test('旧バージョンの同意しか無い既存ユーザーは再同意が必要', () async {
      MockData.instance.consentedTermsVersion = '2000-01-01';
      MockData.instance.consentedPrivacyVersion = '2000-01-01';
      final c = containerFor(_StubAuthRepository(userId: 'u1'));
      c.read(authControllerProvider);
      await c.read(authControllerProvider.notifier).resolve();

      expect((c.read(authControllerProvider) as Authenticated).consentRequired,
          isTrue);
    });

    test('submitConsent で保存され、consentRequired が解除される', () async {
      final c = containerFor(_StubAuthRepository(userId: 'u1'));
      c.read(authControllerProvider);
      await c.read(authControllerProvider.notifier).resolve();
      expect((c.read(authControllerProvider) as Authenticated).consentRequired,
          isTrue);

      final ok = await c.read(authControllerProvider.notifier).submitConsent();
      expect(ok, isTrue);
      expect(MockData.instance.consentedTermsVersion, LegalConfig.termsVersion);
      expect((c.read(authControllerProvider) as Authenticated).consentRequired,
          isFalse);
    });
  });

  group('認証方式別（Google / Apple / メールOTP のいずれでも表示）', () {
    // どの方式でも post-auth は AuthController.resolve() に集約されるため、
    // 「認証成功 → resolve」の結果が方式に依らず同一であることを確認する。
    for (final method in ['google', 'apple', 'email_otp']) {
      test('$method の新規ユーザーは同意画面が必要', () async {
        final repo = _StubAuthRepository(userId: 'new-$method');
        final c = containerFor(repo);
        c.read(authControllerProvider);
        await c.read(authControllerProvider.notifier).resolve();
        expect(
            (c.read(authControllerProvider) as Authenticated).consentRequired,
            isTrue,
            reason: method);
      });
    }

    test('セッション復元（既存ユーザー・同意済み）はスキップ', () async {
      MockData.instance.consentedTermsVersion = LegalConfig.termsVersion;
      MockData.instance.consentedPrivacyVersion = LegalConfig.privacyVersion;
      final c = containerFor(_StubAuthRepository(userId: 'restored'));
      c.read(authControllerProvider);
      await c.read(authControllerProvider.notifier).resolve();
      expect((c.read(authControllerProvider) as Authenticated).consentRequired,
          isFalse);
    });
  });

  group('ConsentStatus', () {
    test('片方だけ未同意でも needsConsent', () {
      expect(
          const ConsentStatus(termsAgreed: true, privacyAgreed: false)
              .needsConsent,
          isTrue);
      expect(ConsentStatus.satisfied.needsConsent, isFalse);
    });
  });

  group('法務環境変数の検証（PROD-5.1）', () {
    test('URL は空を許可し、設定時は https のみ有効', () {
      expect(LegalEnv.isValidLegalUrl(''), isTrue);
      expect(LegalEnv.isValidLegalUrl('https://closetta.net/terms'), isTrue);
      expect(LegalEnv.isValidLegalUrl('http://closetta.net/terms'), isFalse);
      expect(LegalEnv.isValidLegalUrl('closetta.net/terms'), isFalse);
      expect(LegalEnv.isValidLegalUrl('javascript:alert(1)'), isFalse);
    });

    test('CONTACT_EMAIL は空・形式不正・架空ドメインを許可しない', () {
      expect(LegalEnv.isValidContactEmail('support@closetta.net'), isTrue);
      expect(LegalEnv.isValidContactEmail(''), isFalse);
      expect(LegalEnv.isValidContactEmail('not-an-email'), isFalse);
      expect(LegalEnv.isValidContactEmail('a@example.com'), isFalse);
      // 実在しない旧既定ドメインもプレースホルダ扱い
      expect(LegalEnv.isValidContactEmail('support@closetta.app'), isFalse);
    });

    test('連絡先・URL 設定にリリース不備がない（連絡先は実アドレス）', () {
      expect(LegalConfig.contactEmail, 'support@closetta.net');
      final issues = LegalConfig.releaseConfigIssues();
      for (final key in [
        'CONTACT_EMAIL',
        'LEGAL_TERMS_URL',
        'LEGAL_PRIVACY_URL',
        'LEGAL_TOKUSHOHO_URL',
        'CONTACT_FORM_URL',
        'LEGAL_TERMS_VERSION',
        'LEGAL_PRIVACY_VERSION',
      ]) {
        expect(issues.any((e) => e.contains(key)), isFalse, reason: key);
      }
    });

    test('公開URLなし＋未入力プレースホルダーはリリース不備として検知する（UI-7 §19）', () {
      // 特商法の下書きには「（正式名称を記載）」等が残っており、
      // 公開URLも未設定のため、リリース設定として不備を報告する。
      expect(LegalDoc.tokushoho.externalUrl, isEmpty);
      expect(LegalDoc.tokushoho.hasPlaceholder, isTrue);
      expect(
        LegalConfig.releaseConfigIssues()
            .any((e) => e.contains('特定商取引法に基づく表記')),
        isTrue,
      );
    });
  });
}
