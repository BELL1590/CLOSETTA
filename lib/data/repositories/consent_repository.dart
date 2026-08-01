import 'package:flutter/foundation.dart' show debugPrint;

import '../../config/env.dart';
import '../../config/legal_config.dart';
import '../datasources/mock/mock_data.dart';
import '../datasources/supabase/supabase_client_provider.dart';

/// 同意状態（Phase PROD-5.1）。
class ConsentStatus {
  const ConsentStatus({
    required this.termsAgreed,
    required this.privacyAgreed,
  });

  /// 現行バージョンの規約に同意済みか。
  final bool termsAgreed;

  /// 現行バージョンのプライバシーポリシーに同意済みか。
  final bool privacyAgreed;

  /// 再同意（または初回同意）が必要か。
  bool get needsConsent => !termsAgreed || !privacyAgreed;

  static const ConsentStatus satisfied =
      ConsentStatus(termsAgreed: true, privacyAgreed: true);
  static const ConsentStatus required =
      ConsentStatus(termsAgreed: false, privacyAgreed: false);
}

/// 同意管理（Phase PROD-5 / 5.1）。
///
/// 利用規約・プライバシーポリシーに同意した「バージョンと日時」を Supabase に保存し、
/// 現行バージョンとの一致を判定する。認証方式（メールOTP / Google / Apple）に依らず
/// AuthController の共通 post-auth 処理から利用する。
class ConsentRepository {
  dynamic get _db => SupabaseClientProvider.client;
  String? get _uid => SupabaseClientProvider.currentUserId;

  /// 現在ユーザーの同意状態を取得する。
  ///
  /// 取得に失敗した場合は「同意済み扱い」で返す（通信障害で再同意画面に
  /// 閉じ込めないため・§7 の無限ループ防止）。
  Future<ConsentStatus> fetchStatus() async {
    if (Env.useMock) {
      return ConsentStatus(
        termsAgreed:
            MockData.instance.consentedTermsVersion == LegalConfig.termsVersion,
        privacyAgreed: MockData.instance.consentedPrivacyVersion ==
            LegalConfig.privacyVersion,
      );
    }
    final uid = _uid;
    if (uid == null) return ConsentStatus.satisfied;
    try {
      final rows = await _db
          .from('user_consents')
          .select('document, version')
          .eq('user_id', uid);
      var terms = false;
      var privacy = false;
      for (final r in (rows as List)) {
        final m = Map<String, dynamic>.from(r as Map);
        final doc = m['document'] as String?;
        final version = (m['version'] as String?)?.trim();
        if (doc == 'terms' && version == LegalConfig.termsVersion) terms = true;
        if (doc == 'privacy' && version == LegalConfig.privacyVersion) {
          privacy = true;
        }
      }
      return ConsentStatus(termsAgreed: terms, privacyAgreed: privacy);
    } catch (_) {
      // 取得失敗時は導線を止めない（次回起動で再判定）。
      debugPrint('[consent] fetch failed');
      return ConsentStatus.satisfied;
    }
  }

  /// 現在のバージョンで規約・プライバシーへの同意を記録する（冪等）。
  /// 保存に成功したら true。失敗時は false（呼び出し側で再試行できる）。
  Future<bool> recordCurrentConsent() async {
    if (Env.useMock) {
      MockData.instance.consentedTermsVersion = LegalConfig.termsVersion;
      MockData.instance.consentedPrivacyVersion = LegalConfig.privacyVersion;
      return true;
    }
    final uid = _uid;
    if (uid == null) return false;
    try {
      final now = DateTime.now().toUtc().toIso8601String();
      await _db.from('user_consents').upsert([
        {
          'user_id': uid,
          'document': 'terms',
          'version': LegalConfig.termsVersion,
          'agreed_at': now,
          'updated_at': now,
        },
        {
          'user_id': uid,
          'document': 'privacy',
          'version': LegalConfig.privacyVersion,
          'agreed_at': now,
          'updated_at': now,
        },
      ], onConflict: 'user_id,document');
      return true;
    } catch (_) {
      // 一時的な保存失敗（通信断など）。呼び出し側が再試行できるよう false。
      debugPrint('[consent] record failed');
      return false;
    }
  }
}
