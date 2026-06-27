import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/env.dart';
import '../datasources/mock/mock_data.dart';
import '../datasources/supabase/supabase_client_provider.dart';
import '../models/purchase_memo.dart';

/// purchase_memos を扱うリポジトリ
class PurchaseMemoRepository {
  SupabaseClient get _db => SupabaseClientProvider.client;
  String get _uid => SupabaseClientProvider.currentUserId!;

  Future<List<PurchaseMemo>> fetchMemos() async {
    if (Env.useMock) return MockData.instance.memos;
    final rows = await _db
        .from('purchase_memos')
        .select()
        .eq('user_id', _uid)
        .order('created_at', ascending: false);
    return (rows as List)
        .map((e) => PurchaseMemo.fromMap(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<int> countThisMonth() async {
    if (Env.useMock) return MockData.instance.memos.length;
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, 1);
    final rows = await _db
        .from('purchase_memos')
        .select('id')
        .eq('user_id', _uid)
        .gte('created_at', start.toIso8601String());
    return (rows as List).length;
  }

  Future<String> createMemo(PurchaseMemo memo) async {
    if (Env.useMock) {
      MockData.instance.addMemo(memo);
      return 'mock';
    }
    final map = memo.toInsertMap()..['user_id'] = _uid;
    final inserted =
        await _db.from('purchase_memos').insert(map).select('id').single();
    return inserted['id'] as String;
  }

  Future<void> updateStatus(String id, String status) async {
    if (Env.useMock) {
      MockData.instance.updateMemoStatus(id, status);
      return;
    }
    await _db.from('purchase_memos').update({'status': status}).eq('id', id);
  }
}
