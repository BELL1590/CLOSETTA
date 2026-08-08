import 'package:flutter_test/flutter_test.dart';

import 'package:closetta/config/store_links.dart';
import 'package:closetta/data/datasources/release/installed_app_info_datasource.dart';
import 'package:closetta/data/models/release_policy.dart';
import 'package:closetta/data/repositories/release_policy_repository.dart';

import 'support/cross_platform.dart';

/// Phase OPS-7（リリース管理・更新ポリシー）のガードレール。
///
/// - Installed Version / Build を DataSource 経由で取得する
/// - **Build Number（整数）で判定し、文字列の辞書順比較をしない**
/// - Platform 不一致を拒否する
/// - Build Number 不明なら強制更新しない
/// - Cache 6 時間超で降格、24 時間超で Fail-open
/// - 必須更新中も FAQ / 問い合わせ / 法務 / サービス状況を開ける
/// - Store URL を Remote から受け取らない
///
/// **実行しない**（Phase OPS-7 の指示によりテストは追加のみ）。
void main() {
  const now = null;

  UpdatePolicy requiredPolicy({
    AppPlatform platform = AppPlatform.android,
    int minimumBuild = 10,
    DateTime? effectiveAt,
    DateTime? graceUntil,
    DateTime? expiresAt,
    int version = 1,
  }) {
    final base = DateTime.utc(2026, 1, 1);
    return UpdatePolicy(
      policyId: 'UPD-20260101-AAAAAA',
      platform: platform,
      mode: UpdatePolicyMode.required,
      title: '更新のお願い',
      message: '最新版へ更新してください。',
      policyVersion: version,
      minimumBuildNumber: minimumBuild,
      effectiveAt: effectiveAt ?? base,
      graceUntil: graceUntil ?? base,
      expiresAt: expiresAt,
    );
  }

  ReleaseSnapshot snapshotWith(UpdatePolicy policy) => ReleaseSnapshot(
        schemaVersion: 1,
        snapshotVersion: 5,
        generatedAt: DateTime.utc(2026, 1, 1),
        policies: {policy.platform: policy},
        latestReleases: const {},
        recentReleases: const [],
      );

  const installedAndroid = InstalledAppInfo(
    versionName: '1.0.0',
    buildNumber: 5,
    platform: AppPlatform.android,
  );

  group('Build Number の取得', () {
    test('数字だけの文字列を整数にする', () {
      expect(InstalledAppInfoDataSource.parseBuildNumber('12'), 12);
      expect(InstalledAppInfoDataSource.parseBuildNumber(' 7 '), 7);
      expect(InstalledAppInfoDataSource.parseBuildNumber('007'), 7);
    });

    test('整数にできない値は null（＝判定に使わない）', () {
      for (final raw in const [null, '', '  ', '1.0.0', '1-2', 'abc', '0']) {
        expect(InstalledAppInfoDataSource.parseBuildNumber(raw), isNull,
            reason: '「$raw」は Build Number として使わない');
      }
    });

    test('Build Number が無い InstalledAppInfo は使えない扱い', () {
      const info = InstalledAppInfo(
        versionName: '1.0.0',
        buildNumber: null,
        platform: AppPlatform.android,
      );
      expect(info.isUsable, isFalse);
    });
  });

  group('判定: 文字列比較をしない', () {
    test('1.9.0 (build 9) より 1.10.0 (build 10) が新しいと判定できる', () {
      // 文字列の辞書順では "1.10.0" < "1.9.0" になるが、
      // Build Number で比べるので正しく「更新済み」と判定される。
      const installed = InstalledAppInfo(
        versionName: '1.10.0',
        buildNumber: 10,
        platform: AppPlatform.android,
      );
      final decision = ReleasePolicyRepository.decide(
        installed: installed,
        snapshot: snapshotWith(requiredPolicy(minimumBuild: 10)),
        source: ReleaseSnapshotSource.remote,
        cacheAge: Duration.zero,
        dismissedKeys: const {},
        now: DateTime.utc(2026, 6, 1),
      );
      expect(decision.kind, UpdatePromptKind.none);
      expect(decision.reason, 'up_to_date');
    });

    test('判定コードに文字列比較（compareTo / split）が無い', () {
      final source = readSourceSync(
          'lib/data/repositories/release_policy_repository.dart');
      for (final ng in const [
        'versionName.compareTo',
        "versionName.split('.')",
        'compareVersions',
      ]) {
        expect(source.contains(ng), isFalse, reason: '更新判定に $ng を使わない');
      }
      expect(source.contains('Build Number だけを見る'), isTrue);
    });
  });

  group('判定: 適用しない条件', () {
    test('Snapshot が無ければ案内しない（Fail-open）', () {
      final decision = ReleasePolicyRepository.decide(
        installed: installedAndroid,
        snapshot: null,
        source: ReleaseSnapshotSource.none,
        cacheAge: null,
        dismissedKeys: const {},
        now: now,
      );
      expect(decision.kind, UpdatePromptKind.none);
      expect(decision.blocksApp, isFalse);
    });

    test('Platform が判定できないときは適用しない', () {
      const installed = InstalledAppInfo(
        versionName: '1.0.0',
        buildNumber: 1,
        platform: null,
      );
      final decision = ReleasePolicyRepository.decide(
        installed: installed,
        snapshot: snapshotWith(requiredPolicy()),
        source: ReleaseSnapshotSource.remote,
        cacheAge: Duration.zero,
        dismissedKeys: const {},
        now: DateTime.utc(2026, 6, 1),
      );
      expect(decision.kind, UpdatePromptKind.none);
      expect(decision.reason, 'unknown_platform');
    });

    test('Platform 不一致の Policy を適用しない', () {
      const installedIos = InstalledAppInfo(
        versionName: '1.0.0',
        buildNumber: 5,
        platform: AppPlatform.ios,
      );
      final decision = ReleasePolicyRepository.decide(
        installed: installedIos,
        // Android 向けの Policy しか無い Snapshot。
        snapshot: snapshotWith(requiredPolicy(platform: AppPlatform.android)),
        source: ReleaseSnapshotSource.remote,
        cacheAge: Duration.zero,
        dismissedKeys: const {},
        now: DateTime.utc(2026, 6, 1),
      );
      expect(decision.kind, UpdatePromptKind.none);
      expect(decision.blocksApp, isFalse);
    });

    test('Build Number 不明なら強制更新しない', () {
      const installed = InstalledAppInfo(
        versionName: '1.0.0',
        buildNumber: null,
        platform: AppPlatform.android,
      );
      final decision = ReleasePolicyRepository.decide(
        installed: installed,
        snapshot: snapshotWith(requiredPolicy()),
        source: ReleaseSnapshotSource.remote,
        cacheAge: Duration.zero,
        dismissedKeys: const {},
        now: DateTime.utc(2026, 6, 1),
      );
      expect(decision.kind, UpdatePromptKind.none);
      expect(decision.reason, 'unknown_build_number');
    });

    test('期限切れの Policy を適用しない', () {
      final decision = ReleasePolicyRepository.decide(
        installed: installedAndroid,
        snapshot: snapshotWith(
          requiredPolicy(expiresAt: DateTime.utc(2026, 2, 1)),
        ),
        source: ReleaseSnapshotSource.remote,
        cacheAge: Duration.zero,
        dismissedKeys: const {},
        now: DateTime.utc(2026, 6, 1),
      );
      expect(decision.kind, UpdatePromptKind.none);
      expect(decision.reason, 'expired');
    });
  });

  group('判定: required と Grace', () {
    test('条件を満たせば required になる', () {
      final decision = ReleasePolicyRepository.decide(
        installed: installedAndroid,
        snapshot: snapshotWith(requiredPolicy()),
        source: ReleaseSnapshotSource.remote,
        cacheAge: Duration.zero,
        dismissedKeys: const {},
        now: DateTime.utc(2026, 6, 1),
      );
      expect(decision.kind, UpdatePromptKind.required);
      expect(decision.blocksApp, isTrue);
    });

    test('Grace 前は recommended に留まる', () {
      final decision = ReleasePolicyRepository.decide(
        installed: installedAndroid,
        snapshot: snapshotWith(
          requiredPolicy(
            effectiveAt: DateTime.utc(2026, 6, 1),
            graceUntil: DateTime.utc(2026, 6, 5),
          ),
        ),
        source: ReleaseSnapshotSource.remote,
        cacheAge: Duration.zero,
        dismissedKeys: const {},
        now: DateTime.utc(2026, 6, 2),
      );
      expect(decision.kind, UpdatePromptKind.recommended);
      expect(decision.blocksApp, isFalse);
      expect(decision.reason, 'before_grace');
    });

    test('必須条件が欠けた Policy は required にしない', () {
      const malformed = UpdatePolicy(
        policyId: 'UPD-20260101-BBBBBB',
        platform: AppPlatform.android,
        mode: UpdatePolicyMode.required,
        title: '更新',
        message: '更新してください。',
        policyVersion: 1,
        // minimumBuildNumber も effectiveAt も graceUntil も無い。
      );
      expect(malformed.isRequiredWellFormed, isFalse);
      final decision = ReleasePolicyRepository.decide(
        installed: installedAndroid,
        snapshot: snapshotWith(malformed),
        source: ReleaseSnapshotSource.remote,
        cacheAge: Duration.zero,
        dismissedKeys: const {},
        now: DateTime.utc(2026, 6, 1),
      );
      expect(decision.blocksApp, isFalse);
    });
  });

  group('判定: Cache の鮮度（永久ロックしない）', () {
    test('Cache 6 時間以内なら required を継続する', () {
      final decision = ReleasePolicyRepository.decide(
        installed: installedAndroid,
        snapshot: snapshotWith(requiredPolicy()),
        source: ReleaseSnapshotSource.cache,
        cacheAge: const Duration(hours: 3),
        dismissedKeys: const {},
        now: DateTime.utc(2026, 6, 1),
      );
      expect(decision.kind, UpdatePromptKind.required);
    });

    test('Cache 6 時間超で recommended へ降格する', () {
      final decision = ReleasePolicyRepository.decide(
        installed: installedAndroid,
        snapshot: snapshotWith(requiredPolicy()),
        source: ReleaseSnapshotSource.cache,
        cacheAge: const Duration(hours: 7),
        dismissedKeys: const {},
        now: DateTime.utc(2026, 6, 1),
      );
      expect(decision.kind, UpdatePromptKind.recommended);
      expect(decision.downgradedFromRequired, isTrue);
      expect(decision.blocksApp, isFalse);
    });

    test('Cache 24 時間超で Policy 無しとして Fail-open する', () {
      final decision = ReleasePolicyRepository.decide(
        installed: installedAndroid,
        snapshot: snapshotWith(requiredPolicy()),
        source: ReleaseSnapshotSource.cache,
        cacheAge: const Duration(hours: 25),
        dismissedKeys: const {},
        now: DateTime.utc(2026, 6, 1),
      );
      expect(decision.kind, UpdatePromptKind.none);
      expect(decision.reason, 'cache_fail_open');
      expect(decision.blocksApp, isFalse);
    });

    test('保存時刻が不明な Cache は安全側（降格）に倒す', () {
      final decision = ReleasePolicyRepository.decide(
        installed: installedAndroid,
        snapshot: snapshotWith(requiredPolicy()),
        source: ReleaseSnapshotSource.cache,
        cacheAge: null,
        dismissedKeys: const {},
        now: DateTime.utc(2026, 6, 1),
      );
      expect(decision.blocksApp, isFalse);
    });

    test('閾値が指示書どおり（6 時間 / 24 時間）', () {
      expect(
          ReleasePolicyRepository.requiredCacheLimit, const Duration(hours: 6));
      expect(ReleasePolicyRepository.failOpenCacheLimit,
          const Duration(hours: 24));
    });
  });

  group('判定: recommended と Dismiss', () {
    UpdatePolicy recommended({int version = 1}) => UpdatePolicy(
          policyId: 'UPD-20260101-CCCCCC',
          platform: AppPlatform.android,
          mode: UpdatePolicyMode.recommended,
          title: '新しいバージョン',
          message: '更新すると使いやすくなります。',
          policyVersion: version,
          recommendedBuildNumber: 10,
        );

    test('推奨 Build 未満なら recommended になる', () {
      final decision = ReleasePolicyRepository.decide(
        installed: installedAndroid,
        snapshot: snapshotWith(recommended()),
        source: ReleaseSnapshotSource.remote,
        cacheAge: Duration.zero,
        dismissedKeys: const {},
        now: now,
      );
      expect(decision.kind, UpdatePromptKind.recommended);
    });

    test('閉じた Policy Version は出さない', () {
      final policy = recommended();
      final decision = ReleasePolicyRepository.decide(
        installed: installedAndroid,
        snapshot: snapshotWith(policy),
        source: ReleaseSnapshotSource.remote,
        cacheAge: Duration.zero,
        dismissedKeys: {policy.dismissKey},
        now: now,
      );
      expect(decision.kind, UpdatePromptKind.none);
      expect(decision.reason, 'dismissed');
    });

    test('Policy Version が上がると再表示する', () {
      final oldPolicy = recommended();
      final newPolicy = recommended(version: 2);
      expect(oldPolicy.dismissKey, isNot(newPolicy.dismissKey));
      final decision = ReleasePolicyRepository.decide(
        installed: installedAndroid,
        snapshot: snapshotWith(newPolicy),
        source: ReleaseSnapshotSource.remote,
        cacheAge: Duration.zero,
        dismissedKeys: {oldPolicy.dismissKey},
        now: now,
      );
      expect(decision.kind, UpdatePromptKind.recommended);
    });
  });

  group('Snapshot の検証', () {
    test('未知の schemaVersion は取り込まない', () {
      final parsed = ReleaseSnapshot.tryParse(const {
        'schemaVersion': 99,
        'snapshotVersion': 1,
        'updatePolicies': {},
      });
      expect(parsed, isNull);
    });

    test('HTML / URL を含む文面は取り込まない', () {
      final withHtml = UpdatePolicy.tryParse('android', const {
        'policyId': 'UPD-20260101-DDDDDD',
        'mode': 'recommended',
        'title': '<b>更新</b>',
        'message': '更新してください。',
      });
      expect(withHtml, isNull);

      final withUrl = UpdatePolicy.tryParse('android', const {
        'policyId': 'UPD-20260101-EEEEEE',
        'mode': 'recommended',
        'title': '更新',
        'message': 'https://example.com から更新してください。',
      });
      expect(withUrl, isNull);
    });

    test('Snapshot に Store URL の項目が無い', () {
      final source = readSourceSync('lib/data/models/release_policy.dart');
      for (final ng in const ['storeUrl', 'store_url', 'downloadUrl']) {
        expect(source.contains(ng), isFalse, reason: 'Snapshot から $ng を受け取らない');
      }
    });
  });

  group('Store URL は固定設定から解決する', () {
    test('Android は applicationId から組み立てる', () {
      final candidates = StoreLinks.candidatesFor(AppPlatform.android);
      expect(candidates, isNotEmpty);
      expect(candidates.first.contains('jp.closetta.app'), isTrue);
      expect(StoreLinks.isConfiguredFor(AppPlatform.android), isTrue);
    });

    test('App Store ID 未採番の間は iOS の導線を出さない', () {
      // 採番されるまでは強制ロックせず、FAQ / 問い合わせを案内する。
      if (StoreLinks.appStoreId.isEmpty) {
        expect(StoreLinks.candidatesFor(AppPlatform.ios), isEmpty);
        expect(StoreLinks.isConfiguredFor(AppPlatform.ios), isFalse);
      } else {
        expect(StoreLinks.candidatesFor(AppPlatform.ios), isNotEmpty);
      }
    });

    test('Platform が不明なら候補を返さない', () {
      expect(StoreLinks.candidatesFor(null), isEmpty);
    });

    test('DataSource が Remote から URL を受け取らない', () {
      final source = readSourceSync(
          'lib/data/datasources/release/release_policy_remote_datasource.dart');
      for (final ng in const ['storeUrl', 'launchUrl', 'WebView']) {
        expect(source.contains(ng), isFalse, reason: 'Remote から $ng を扱わない');
      }
      // User ID / installation ID を送らない。
      expect(source.contains('installationId'), isFalse);
      expect(source.contains('userId'), isFalse);
    });

    test('WebView を使わず OS 側で開く', () {
      for (final path in const [
        'lib/features/release/screens/required_update_screen.dart',
        'lib/features/release/widgets/update_banner.dart',
      ]) {
        // 「WebView は使わない」という注釈で誤検知しないよう実コードだけ見る。
        final source = readCodeSync(path);
        expect(source.contains('LaunchMode.externalApplication'), isTrue);
        expect(source.contains('WebView'), isFalse);
        expect(source.contains('inAppWebView'), isFalse);
      }
    });
  });

  group('必須更新中も開ける導線', () {
    test('Router の allowlist に FAQ / 問い合わせ / 法務 / 状況がある', () {
      final source = readSourceSync('lib/core/router/app_router.dart');
      final start = source.indexOf('const _updateExemptPaths');
      final end = source.indexOf('};', start);
      expect(start, greaterThan(-1), reason: '必須更新の allowlist がある');
      final block = source.substring(start, end);
      for (final route in const [
        'RouteNames.requiredUpdate',
        'RouteNames.serviceStatus',
        'RouteNames.faq',
        'RouteNames.contact',
        'RouteNames.legal',
        'RouteNames.supportTickets',
      ]) {
        expect(block.contains(route), isTrue, reason: '必須更新中も $route を開ける');
      }
    });

    test('更新画面自身を allowlist に含めて無限 Redirect を防ぐ', () {
      final source = readSourceSync('lib/core/router/app_router.dart');
      expect(
        source.contains(
            'if (loc == RouteNames.requiredUpdate) return RouteNames.home;'),
        isTrue,
        reason: '解除後に更新画面へ残らない',
      );
    });

    test('更新判定が未取得なら redirect しない（Fail-open）', () {
      // 行折り返しに依存しないよう空白を潰して見る。
      final source =
          flattenWhitespace(readSourceSync('lib/core/router/app_router.dart'));
      expect(
          source.contains('valueOrNull?.decision.blocksApp ?? false'), isTrue,
          reason: '判定が無いときは false（通常どおり進む）');
    });

    test('必須更新画面がサポート導線を持つ', () {
      final source = readSourceSync(
          'lib/features/release/screens/required_update_screen.dart');
      for (final route in const [
        'RouteNames.serviceStatus',
        'RouteNames.faq',
        'RouteNames.contact',
        'LegalDoc.terms',
        'LegalDoc.privacy',
        'LegalDoc.tokushoho',
      ]) {
        expect(source.contains(route), isTrue, reason: '更新画面から $route を開ける');
      }
      expect(source.contains('アカウントの削除'), isTrue);
    });
  });

  group('Migration 0037: 保存しないもの', () {
    test('証明書 / 鍵 / Profile / Store Credential の列が無い', () {
      final sql =
          readSourceSync('supabase/migrations/0037_ops_release_management.sql');
      for (final ng in const [
        'private_key',
        'certificate',
        'provisioning_profile',
        'store_credential',
        'api_token',
        'store_url',
        'build_log',
      ]) {
        expect(sql.contains(ng), isFalse, reason: '$ng の列を作らない');
      }
    });

    test('自己承認を CHECK で禁止している', () {
      final sql =
          readSourceSync('supabase/migrations/0037_ops_release_management.sql');
      expect(
          sql.contains(
              'check (reviewed_by is null or reviewed_by <> requested_by)'),
          isTrue);
      expect(sql.contains('OPS_RELEASE_SELF_APPROVAL_FORBIDDEN'), isTrue);
      expect(sql.contains('OPS_UPDATE_POLICY_SELF_APPROVAL_FORBIDDEN'), isTrue);
    });

    test('required の必須条件が CHECK にある', () {
      final sql =
          readSourceSync('supabase/migrations/0037_ops_release_management.sql');
      final start = sql.indexOf('app_update_policies_required_requirements');
      final end = sql.indexOf('),', start);
      final block = sql.substring(start, end);
      expect(block.contains('minimum_build_number is not null'), isTrue);
      expect(block.contains('target_release_id is not null'), isTrue);
      expect(block.contains('effective_at is not null'), isTrue);
      expect(block.contains('grace_until is not null'), isTrue);
    });

    test('Store 確認と Grace を検証している', () {
      final sql =
          readSourceSync('supabase/migrations/0037_ops_release_management.sql');
      expect(sql.contains("'store_not_confirmed'"), isTrue);
      expect(sql.contains("'grace_too_short'"), isTrue);
      expect(sql.contains("interval '24 hours'"), isTrue);
    });

    test('Build 重複を unique で防いでいる', () {
      final sql =
          readSourceSync('supabase/migrations/0037_ops_release_management.sql');
      expect(sql.contains('unique (platform, channel, build_number)'), isTrue);
    });

    test('Android の TestFlight / iOS の Closed Test を拒否する', () {
      final sql =
          readSourceSync('supabase/migrations/0037_ops_release_management.sql');
      expect(sql.contains("(platform <> 'android' or channel <> 'testflight')"),
          isTrue);
      expect(sql.contains("(platform <> 'ios' or channel <> 'closed_test')"),
          isTrue);
    });

    test('必須項目の免除が owner 限定', () {
      final sql =
          readSourceSync('supabase/migrations/0037_ops_release_management.sql');
      final start = sql.indexOf(
          'create or replace function public.set_ops_release_checklist_item');
      final end = sql.indexOf(r'$$;', start);
      final block = sql.substring(start, end);
      expect(block.contains("v_role is distinct from 'owner'"), isTrue);
    });

    test('公開 Snapshot に Internal 情報が入らない', () {
      final sql =
          readSourceSync('supabase/migrations/0037_ops_release_management.sql');
      final start = sql.indexOf(
          'create or replace function public.build_public_release_payload');
      final end = sql.indexOf(r'$$;', start);
      final block = sql.substring(start, end);
      for (final ng in const [
        'internal_summary',
        'source_commit_sha',
        'source_branch',
        'build_reference',
        'store_submission_reference_masked',
        'created_by',
        'approved_by',
      ]) {
        expect(block.contains(ng), isFalse, reason: '公開 Snapshot に $ng を含めない');
      }
    });

    test('Checklist に OPS-6 の Health 先行 Deploy 順序がある', () {
      final sql =
          readSourceSync('supabase/migrations/0037_ops_release_management.sql');
      expect(sql.contains('ai_health_function_first'), isTrue);
      expect(sql.contains('ai-provider-health だけを先行 Deploy した'), isTrue);
      expect(sql.contains('ai_model_promoted'), isTrue);
      expect(sql.contains('未検証 Model を新規 Route へ切り替えない'), isTrue);

      // Health 先行 → 昇格 → 実行 Function Deploy の順に並んでいる。
      final healthAt = sql.indexOf('ai_health_function_first');
      final promoteAt = sql.indexOf('ai_model_promoted');
      final deployAt = sql.indexOf('ai_execution_functions_deployed');
      expect(healthAt, lessThan(promoteAt));
      expect(promoteAt, lessThan(deployAt));
    });
  });

  group('公開 Edge Function', () {
    test('Store URL を返さず、端末を識別しない', () {
      final source = readSourceSync(
          'supabase/functions/get-public-release-policy/index.ts');
      for (final ng in const [
        'storeUrl',
        'installationId',
        'userId',
        'appStoreId',
        'play.google.com',
      ]) {
        expect(source.contains(ng), isFalse, reason: '$ng を扱わない');
      }
      expect(source.contains('get_public_release_snapshot'), isTrue);
      expect(source.contains('rateLimited'), isTrue);
      expect(source.contains('MAX_PAYLOAD_BYTES'), isTrue);
    });

    test('ストア API を呼ぶコードが無い', () {
      for (final path in const [
        'supabase/functions/get-public-release-policy/index.ts',
      ]) {
        final source = readSourceSync(path);
        for (final ng in const [
          'appstoreconnect',
          'androidpublisher',
          'codemagic',
        ]) {
          expect(source.toLowerCase().contains(ng), isFalse,
              reason: '$path で $ng を呼ばない');
        }
      }
    });
  });
}
