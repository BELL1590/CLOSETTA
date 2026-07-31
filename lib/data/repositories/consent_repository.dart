import 'package:flutter/foundation.dart' show debugPrint;

import '../../config/env.dart';
import '../../config/legal_config.dart';
import '../datasources/mock/mock_data.dart';
import '../datasources/supabase/supabase_client_provider.dart';

/// 同意管理（Phase PROD-5）。
///
/// 利用規約・プライバシーポリシーに同意した「バージョンと日時」を Supabase に保存する。
/// upsert（user_id, document 単位）で、更新版への再同意でも最新に置き換わる。
class ConsentRepository {
  dynamic get _db => SupabaseClientProvider.client;
  String? get _uid => SupabaseClientProvider.currentUserId;

  /// 現在のバージョンで規約・プライバシーへの同意を記録する（冪等）。
  /// 失敗してもログイン導線を止めない（fire-and-forget 前提）。
  Future<void> recordCurrentConsent() async {
    if (Env.useMock) {
      MockData.instance.consentedTermsVersion = LegalConfig.termsVersion;
      MockData.instance.consentedPrivacyVersion = LegalConfig.privacyVersion;
      return;
    }
    final uid = _uid;
    if (uid == null) return;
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
    } catch (e) {
      // 同意記録の失敗は致命ではない（次回起動・設定操作で再記録できる）。
      debugPrint('[consent] record failed');
    }
  }
}
