import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/models/release_policy.dart';
import '../../../data/repositories/release_policy_repository.dart';

final releasePolicyRepositoryProvider =
    Provider((_) => ReleasePolicyRepository());

/// 更新ポリシー（Remote → 端末キャッシュ）。
///
/// 取得できなくても例外を投げない。Snapshot が無ければ案内を出さない
/// （**古い Cache で利用者を永久に締め出さない**）。
final releasePolicyProvider = FutureProvider<ReleasePolicyState>((ref) async {
  return ref.watch(releasePolicyRepositoryProvider).load();
});

/// インストール済みアプリの Version Name / Build Number。
///
/// 表示にも使うが、**更新判定の正本はこちら**（`AppConstants.appVersion`
/// ではない）。
final installedAppInfoProvider = FutureProvider<InstalledAppInfo>((ref) async {
  return ref.watch(releasePolicyRepositoryProvider).readInstalledInfo();
});

/// 現在の更新案内。取得に失敗したときは `UpdatePromptKind.none`。
final updateDecisionProvider = FutureProvider<UpdateDecision>((ref) async {
  final state = await ref.watch(releasePolicyProvider.future);
  return state.decision;
});

/// 「新機能」を初回起動時に 1 回だけ案内するかどうか。
///
/// Remote 取得に失敗しても起動を妨げない（`false` を返すだけ）。
final shouldShowWhatsNewProvider = FutureProvider<PublicRelease?>((ref) async {
  final repository = ref.watch(releasePolicyRepositoryProvider);
  final state = await ref.watch(releasePolicyProvider.future);

  final latest = state.latestRelease;
  if (latest == null) return null;

  // インストール済みの Build がまだ最新に達していないなら「新機能」ではない。
  final installedBuild = state.installed.buildNumber;
  if (installedBuild == null || installedBuild < latest.buildNumber) {
    return null;
  }

  final lastSeen = await repository.readLastSeenReleaseBuild();
  if (lastSeen != null && lastSeen >= latest.buildNumber) return null;
  return latest;
});
