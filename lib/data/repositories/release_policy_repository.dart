import 'package:flutter/foundation.dart';

import '../datasources/release/installed_app_info_datasource.dart';
import '../datasources/release/release_policy_local_datasource.dart';
import '../datasources/release/release_policy_remote_datasource.dart';
import '../models/release_policy.dart';

/// Snapshot の取得元（判定の鮮度に使う）。
enum ReleaseSnapshotSource {
  /// 今回の通信で取得できた。
  remote,

  /// 端末キャッシュ。
  cache,

  /// どちらも無い。
  none,
}

/// 更新ポリシーの取得結果（Snapshot + 鮮度 + 判定）。
@immutable
class ReleasePolicyState {
  const ReleasePolicyState({
    required this.installed,
    required this.decision,
    required this.source,
    this.snapshot,
    this.cacheAge,
    this.dismissedKeys = const <String>{},
  });

  final InstalledAppInfo installed;
  final UpdateDecision decision;
  final ReleaseSnapshotSource source;
  final ReleaseSnapshot? snapshot;
  final Duration? cacheAge;
  final Set<String> dismissedKeys;

  /// 現在のプラットフォーム向けの最新公開 Release。
  PublicRelease? get latestRelease => snapshot?.latestFor(installed.platform);

  /// 「新機能」画面で見せる直近の Release（現在プラットフォーム分だけ）。
  List<PublicRelease> get recentReleases {
    final platform = installed.platform;
    final all = snapshot?.recentReleases ?? const <PublicRelease>[];
    if (platform == null) return all;
    return all.where((r) => r.platform == platform).toList();
  }
}

/// 更新ポリシーの取得と判定（Phase OPS-7 §11 / §12）。
///
/// 守ること:
/// - **Build Number（整数）で判定する。Version 文字列の辞書順比較はしない**
/// - **Platform が一致しない Policy は適用しない**
/// - **Build Number を取得できないときは強制更新しない**
/// - **古い Cache で利用者を永久に締め出さない**
///   - Cache 6 時間以内 : required を継続してよい
///   - Cache 6 時間超   : recommended へ降格
///   - Cache 24 時間超  : Policy 無しとして Fail-open
/// - **不正な Snapshot は保存しない**
class ReleasePolicyRepository {
  ReleasePolicyRepository({
    InstalledAppInfoDataSource? installedInfo,
    ReleasePolicyRemoteDataSource? remote,
    ReleasePolicyLocalDataSource? local,
  })  : _installedInfo = installedInfo ?? const InstalledAppInfoDataSource(),
        _remote = remote ?? const ReleasePolicyRemoteDataSource(),
        _local = local ?? const ReleasePolicyLocalDataSource();

  final InstalledAppInfoDataSource _installedInfo;
  final ReleasePolicyRemoteDataSource _remote;
  final ReleasePolicyLocalDataSource _local;

  /// required を継続してよい Cache の鮮度。
  static const Duration requiredCacheLimit = Duration(hours: 6);

  /// これを超えた Cache は Policy 無しとして扱う（Fail-open）。
  static const Duration failOpenCacheLimit = Duration(hours: 24);

  Future<InstalledAppInfo> readInstalledInfo() => _installedInfo.read();

  /// 最新の更新ポリシーを取得して判定する。
  ///
  /// 通信に失敗してもキャッシュで続行し、**例外を投げない**。
  Future<ReleasePolicyState> load() async {
    final installed = await _installedInfo.read();
    final dismissed = await _local.readDismissed();

    final meta = await _local.readCacheMeta();
    final result = await _remote.fetchSnapshot(
      platform: installed.platform,
      currentSnapshotVersion: meta.version,
      checksum: meta.checksum,
    );

    ReleaseSnapshot? snapshot;
    var source = ReleaseSnapshotSource.none;
    Duration? cacheAge;

    switch (result) {
      case ReleasePolicyUpdated(
          payload: final payload,
          snapshotVersion: final version,
          checksum: final checksum,
        ):
        final parsed = ReleaseSnapshot.tryParse(payload);
        if (parsed == null) {
          // **不正な Snapshot は保存しない。** 既存キャッシュで続行する。
          debugPrint('[release] invalid snapshot rejected');
          snapshot = await _local.readCached();
          source = snapshot == null
              ? ReleaseSnapshotSource.none
              : ReleaseSnapshotSource.cache;
          cacheAge = _ageOf(meta.savedAt);
        } else {
          await _local.writeCache(
            payload: payload,
            snapshotVersion: version,
            checksum: checksum,
          );
          snapshot = parsed;
          source = ReleaseSnapshotSource.remote;
          cacheAge = Duration.zero;
        }

      case ReleasePolicyNotModified():
        // 内容は同じなので取得時刻だけ更新する（＝鮮度は remote 扱い）。
        await _local.touchFetchedAt();
        snapshot = await _local.readCached();
        source = snapshot == null
            ? ReleaseSnapshotSource.none
            : ReleaseSnapshotSource.remote;
        cacheAge = Duration.zero;

      case ReleasePolicyUnavailable():
        snapshot = await _local.readCached();
        source = snapshot == null
            ? ReleaseSnapshotSource.none
            : ReleaseSnapshotSource.cache;
        cacheAge = _ageOf(meta.savedAt);
    }

    final decision = decide(
      installed: installed,
      snapshot: snapshot,
      source: source,
      cacheAge: cacheAge,
      dismissedKeys: dismissed,
    );

    return ReleasePolicyState(
      installed: installed,
      decision: decision,
      source: source,
      snapshot: snapshot,
      cacheAge: cacheAge,
      dismissedKeys: dismissed,
    );
  }

  /// recommended バナーを閉じる（Policy Version 単位）。
  Future<void> dismiss(UpdatePolicy policy) =>
      _local.saveDismissed(policy.dismissKey);

  Future<int?> readLastSeenReleaseBuild() => _local.readLastSeenReleaseBuild();

  Future<void> markReleaseSeen(int buildNumber) =>
      _local.saveLastSeenReleaseBuild(buildNumber);

  // ----------------------------------------------------------
  // 判定（純粋関数・テスト対象）
  // ----------------------------------------------------------

  /// 更新案内の種類を決める。
  ///
  /// **この関数は Version 文字列を比較しない。** Build Number だけを見る。
  @visibleForTesting
  static UpdateDecision decide({
    required InstalledAppInfo installed,
    required ReleaseSnapshot? snapshot,
    required ReleaseSnapshotSource source,
    required Duration? cacheAge,
    required Set<String> dismissedKeys,
    DateTime? now,
  }) {
    final at = (now ?? DateTime.now()).toUtc();

    // Snapshot が無ければ案内しない（Fail-open）。
    if (snapshot == null) {
      return const UpdateDecision.none(reason: 'no_snapshot');
    }
    // Platform が判定できないときは何も適用しない。
    final platform = installed.platform;
    if (platform == null) {
      return const UpdateDecision.none(reason: 'unknown_platform');
    }
    // **Build Number が取れないときは強制更新しない。**
    if (!installed.isUsable) {
      return const UpdateDecision.none(reason: 'unknown_build_number');
    }
    final currentBuild = installed.buildNumber!;

    final policy = snapshot.policyFor(platform);
    if (policy == null) {
      return const UpdateDecision.none(reason: 'no_policy');
    }
    // **Platform 不一致は拒否**（Snapshot が壊れていた場合の保険）。
    if (policy.platform != platform) {
      return const UpdateDecision.none(reason: 'platform_mismatch');
    }
    // 期限切れの Policy は適用しない。
    if (policy.expiresAt != null && !policy.expiresAt!.isAfter(at)) {
      return const UpdateDecision.none(reason: 'expired');
    }

    // **Cache が古すぎるときは Policy 無しとして Fail-open。**
    final staleness = _stalenessOf(source: source, cacheAge: cacheAge);
    if (staleness == _CacheStaleness.failOpen) {
      return const UpdateDecision.none(reason: 'cache_fail_open');
    }

    // ---- required ----
    if (policy.mode == UpdatePolicyMode.required) {
      // 必須条件が揃っていない Policy は required として扱わない。
      if (!policy.isRequiredWellFormed) {
        return _recommendedOrNone(
          policy: policy,
          currentBuild: currentBuild,
          dismissedKeys: dismissedKeys,
          reason: 'required_malformed',
        );
      }
      final effective = policy.effectiveAt!;
      final grace = policy.graceUntil!;
      final minimum = policy.minimumBuildNumber!;

      // 既に条件を満たしていれば案内しない。
      if (currentBuild >= minimum) {
        return const UpdateDecision.none(reason: 'up_to_date');
      }
      // effective_at / grace_until が来るまでは recommended に留める。
      if (at.isBefore(effective) || at.isBefore(grace)) {
        return UpdateDecision(
          kind: UpdatePromptKind.recommended,
          policy: policy,
          reason: 'before_grace',
        );
      }
      // **Cache が 6 時間を超えたら recommended へ降格。**
      if (staleness == _CacheStaleness.degraded) {
        return UpdateDecision(
          kind: UpdatePromptKind.recommended,
          policy: policy,
          downgradedFromRequired: true,
          reason: 'cache_degraded',
        );
      }
      return UpdateDecision(
        kind: UpdatePromptKind.required,
        policy: policy,
        reason: 'required',
      );
    }

    // ---- recommended / none ----
    return _recommendedOrNone(
      policy: policy,
      currentBuild: currentBuild,
      dismissedKeys: dismissedKeys,
      reason: 'recommended',
    );
  }

  static UpdateDecision _recommendedOrNone({
    required UpdatePolicy policy,
    required int currentBuild,
    required Set<String> dismissedKeys,
    required String reason,
  }) {
    if (policy.mode == UpdatePolicyMode.none) {
      return const UpdateDecision.none(reason: 'mode_none');
    }
    // recommended は推奨 Build、required（不備あり）は minimum を基準にする。
    final target = policy.recommendedBuildNumber ?? policy.minimumBuildNumber;
    if (target == null || currentBuild >= target) {
      return const UpdateDecision.none(reason: 'up_to_date');
    }
    // **Policy Version 単位で閉じられる。**
    if (dismissedKeys.contains(policy.dismissKey)) {
      return const UpdateDecision.none(reason: 'dismissed');
    }
    return UpdateDecision(
      kind: UpdatePromptKind.recommended,
      policy: policy,
      reason: reason,
    );
  }

  static Duration? _ageOf(DateTime? savedAt) =>
      savedAt == null ? null : DateTime.now().difference(savedAt);

  static _CacheStaleness _stalenessOf({
    required ReleaseSnapshotSource source,
    required Duration? cacheAge,
  }) {
    if (source == ReleaseSnapshotSource.remote) return _CacheStaleness.fresh;
    if (source == ReleaseSnapshotSource.none) return _CacheStaleness.failOpen;
    // 保存時刻が分からない Cache は安全側（降格）に倒す。
    if (cacheAge == null) return _CacheStaleness.degraded;
    if (cacheAge >= failOpenCacheLimit) return _CacheStaleness.failOpen;
    if (cacheAge >= requiredCacheLimit) return _CacheStaleness.degraded;
    return _CacheStaleness.fresh;
  }
}

enum _CacheStaleness {
  /// required を適用してよい。
  fresh,

  /// required を recommended へ降格する。
  degraded,

  /// Policy 無しとして扱う（永久ロックを防ぐ）。
  failOpen,
}
