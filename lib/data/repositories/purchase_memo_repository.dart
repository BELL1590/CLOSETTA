import 'package:supabase_flutter/supabase_flutter.dart';
import '../datasources/supabase/supabase_client.dart';
import '../models/purchase_memo.dart';

/// purchase_memos / purchase_check_results を扱うリポジトリ
class PurchaseMemoRepository {
  SupabaseClient get _db => SupabaseService.client;

  Future<List<PurchaseMemo>> fetchMemos() async {
    final uid = SupabaseService.currentUser!.id;
    final rows = await _db
        .from('purchase_memos')
        .select()
        .eq('user_id', uid)
        .order('created_at', ascending: false);
    return (rows as List)
        .map((e) => PurchaseMemo.fromMap(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<int> countThisMonth() async {
    final uid = SupabaseService.currentUser!.id;
    final start = DateTime(DateTime.now().year, DateTime.now().month, 1);
    final rows = await _db
        .from('purchase_memos')
        .select('id')
        .eq('user_id', uid)
        .gte('created_at', start.toIso8601String());
    return (rows as List).length;
  }

  Future<String> createMemo(PurchaseMemo memo) async {
    final uid = SupabaseService.currentUser!.id;
    final map = memo.toInsertMap()..['user_id'] = uid;
    final inserted =
        await _db.from('purchase_memos').insert(map).select('id').single();
    return inserted['id'] as String;
  }

  Future<void> updateStatus(String id, String status) async {
    await _db.from('purchase_memos').update({'status': status}).eq('id', id);
  }

  Future<Map<String, dynamic>?> latestCheckResult(String memoId) async {
    final row = await _db
        .from('purchase_check_results')
        .select()
        .eq('purchase_memo_id', memoId)
        .order('created_at', ascending: false)
        .limit(1)
        .maybeSingle();
    return row == null ? null : Map<String, dynamic>.from(row);
  }
}
