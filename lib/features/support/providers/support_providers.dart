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
