import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/models/support_ticket.dart';
import '../../../data/repositories/support_ticket_repository.dart';

final supportTicketRepositoryProvider =
    Provider((_) => const SupportTicketRepository());

/// 自分の問い合わせ一覧（認証済みは本人分、未認証は端末に保存した分）。
final myTicketsProvider =
    FutureProvider.autoDispose<List<SupportTicketSummary>>((ref) async {
  return ref.watch(supportTicketRepositoryProvider).listMine();
});

/// 問い合わせスレッド（publicId 単位）。
final ticketThreadProvider = FutureProvider.autoDispose
    .family<SupportTicketThread?, String>((ref, publicId) async {
  return ref.watch(supportTicketRepositoryProvider).fetchThread(publicId);
});

/// 未読件数のサマリ（Phase OPS-3.1）。
///
/// 取得に失敗した場合は null になる。**0 と断定せず Badge を出さない。**
/// autoDispose にしない（設定画面を閉じても件数を保持する）。
final supportUnreadSummaryProvider =
    FutureProvider<SupportUnreadSummary?>((ref) async {
  return ref.watch(supportTicketRepositoryProvider).fetchUnreadSummary();
});

/// 未読件数を再取得する最短間隔（Phase OPS-3.1 §9）。
const Duration supportUnreadRefreshInterval = Duration(seconds: 60);

/// Foreground 復帰時などに、前回取得から一定時間が経っていれば再取得する。
///
/// 呼び出し側が最終取得時刻を保持し、無駄な再取得を避ける。
bool shouldRefreshSupportUnread(DateTime? lastFetchedAt, {DateTime? now}) {
  if (lastFetchedAt == null) return true;
  final current = now ?? DateTime.now();
  return current.difference(lastFetchedAt) >= supportUnreadRefreshInterval;
}
