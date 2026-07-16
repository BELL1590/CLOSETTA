import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// PROD-3：AdMob SSV まわりのセキュリティ・冪等性をソース検査で担保する
/// （deno 実行環境が無いためソースレベルの回帰防止）。
void main() {
  final ssv =
      File('supabase/functions/admob-reward-ssv/index.ts').readAsStringSync();
  final session = File('supabase/functions/create-ad-reward-session/index.ts')
      .readAsStringSync();
  final sql =
      File('supabase/migrations/0023_admob_reward_ssv.sql').readAsStringSync();

  group('admob-reward-ssv（署名検証）', () {
    test('Google 公開鍵 endpoint から取得・キャッシュする', () {
      expect(ssv.contains('gstatic.com/admob/reward/verifier-keys.json'),
          isTrue);
      expect(ssv.contains('KEYS_TTL_MS'), isTrue);
    });

    test('署名対象は &signature= より前の raw query（並び順を壊さない）', () {
      expect(ssv.contains('indexOf("&signature=")'), isTrue);
      expect(ssv.contains('rawQuery.substring(0, sigIndex)'), isTrue);
    });

    test('ECDSA P-256 / SHA-256 で検証・DER→P1363 変換あり', () {
      expect(ssv.contains('"ECDSA"'), isTrue);
      expect(ssv.contains('P-256'), isTrue);
      expect(ssv.contains('SHA-256'), isTrue);
      expect(ssv.contains('derToP1363'), isTrue);
    });

    test('署名不正・unknown key は 401', () {
      expect(ssv.contains('unknown_key'), isTrue);
      expect(ssv.contains('bad_signature'), isTrue);
      expect(ssv.contains('401'), isTrue);
    });

    test('冪等 RPC 経由で付与し、callback の user_id を本人特定に使わない', () {
      expect(ssv.contains('consume_ad_reward_session'), isTrue);
      expect(ssv.contains('custom_data'), isTrue);
      // callback の user_id パラメータは参照しない
      expect(ssv.contains('params.get("user_id")'), isFalse);
    });

    test('callback query 全文・署名をログに出さない', () {
      expect(ssv.contains('console.log(rawQuery'), isFalse);
      expect(ssv.contains('console.info(rawQuery'), isFalse);
      expect(ssv.contains('console.log(signature'), isFalse);
      expect(ssv.contains('JSON.stringify({') && ssv.contains('signature,'),
          isFalse);
    });
  });

  group('create-ad-reward-session', () {
    test('JWT から本人特定・body の user_id を受けない', () {
      expect(session.contains('authClient.auth.getUser()'), isTrue);
      expect(session.contains('body.user_id'), isFalse);
    });

    test('reward type は allowlist・量はサーバー決定・短時間有効・rate limit',
        () {
      expect(session.contains('REWARD_TYPE_ALLOWLIST'), isTrue);
      expect(session.contains('reward_amount: 1'), isTrue);
      expect(session.contains('SESSION_TTL_MS'), isTrue);
      expect(session.contains('DAILY_SESSION_CAP'), isTrue);
    });
  });

  group('migration 0023', () {
    test('SSV transaction は transaction_id primary key（冪等）', () {
      expect(sql.contains('admob_ssv_transactions'), isTrue);
      expect(sql.contains('transaction_id text primary key'), isTrue);
    });

    test('一般ユーザーはセッション/transaction に RLS でアクセス不可', () {
      expect(sql.contains('enable row level security'), isTrue);
      // authenticated 向けポリシーを作らない
      expect(sql.contains('to authenticated'), isFalse);
    });

    test('原子的付与：session消費と既存 grant_reward_credit を同一トランザクションで',
        () {
      expect(sql.contains('for update'), isTrue);
      expect(sql.contains('grant_reward_credit'), isTrue);
      expect(sql.contains('REWARD_DAILY_LIMIT'), isTrue);
      expect(sql.contains('consumed_at'), isTrue);
    });
  });
}
