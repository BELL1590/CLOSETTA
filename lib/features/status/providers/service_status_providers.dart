import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/models/service_status.dart';
import '../../../data/repositories/service_status_repository.dart';

final serviceStatusRepositoryProvider =
    Provider((_) => const ServiceStatusRepository());

/// サービス状況（Remote → 端末キャッシュ）。
///
/// 取得できなくても例外を投げない。`snapshot == null` のときは
/// 「状況を取得できません」と表示し、**「正常」とは断定しない**。
final serviceStatusProvider = FutureProvider<ServiceStatusResult>((ref) async {
  return ref.watch(serviceStatusRepositoryProvider).load();
});

/// 表示すべきアプリ内バナー（閉じた記録を考慮する）。
///
/// Remote 取得に失敗した場合は null になり、Home は通常どおり表示される。
final serviceBannerProvider = FutureProvider<ServiceIncident?>((ref) async {
  final result = await ref.watch(serviceStatusProvider.future);
  return ref
      .watch(serviceStatusRepositoryProvider)
      .resolveBanner(result.snapshot);
});

/// Foreground 復帰時の再取得間隔（実装指示書 §13）。
const Duration serviceStatusRefreshInterval =
    ServiceStatusRepository.refreshInterval;

/// 前回取得から一定時間が経っていれば再取得する。
bool shouldRefreshServiceStatus(DateTime? lastFetchedAt, {DateTime? now}) =>
    ServiceStatusRepository.shouldRefresh(lastFetchedAt, now: now);
