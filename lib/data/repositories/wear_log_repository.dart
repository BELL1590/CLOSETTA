import 'package:supabase_flutter/supabase_flutter.dart';
import '../datasources/supabase/supabase_client.dart';

/// wear_logs / wear_log_items を扱うリポジトリ
class WearLogRepository {
  SupabaseClient get _db => SupabaseService.client;

  /// 着用記録を保存（コーデ or アイテム単位）。
  /// 着用回数・最終着用日は item_wear_stats ビューで自動集計される。
  Future<void> addWearLog({
    required DateTime wornDate,
    String? outfitId,
    List<String> itemIds = const [],
    Map<String, dynamic>? weatherJson,
    String? memo,
  }) async {
    final uid = SupabaseService.currentUser!.id;
    final log = await _db
        .from('wear_logs')
        .insert({
          'user_id': uid,
          'outfit_id': outfitId,
          'worn_date': wornDate.toIso8601String().split('T').first,
          'weather_json': weatherJson,
          'memo': memo,
        })
        .select('id')
        .single();

    final logId = log['id'] as String;

    // コーデ指定時はコーデ構成アイテムを展開
    var ids = itemIds;
    if (ids.isEmpty && outfitId != null) {
      final oi = await _db
          .from('outfit_items')
          .select('wardrobe_item_id')
          .eq('outfit_id', outfitId);
      ids = (oi as List).map((e) => e['wardrobe_item_id'] as String).toList();
    }

    if (ids.isNotEmpty) {
      await _db.from('wear_log_items').insert([
        for (final id in ids)
          {'wear_log_id': logId, 'wardrobe_item_id': id},
      ]);
    }
  }

  Future<List<Map<String, dynamic>>> recentLogs({int limit = 10}) async {
    final uid = SupabaseService.currentUser!.id;
    final rows = await _db
        .from('wear_logs')
        .select('id, worn_date, memo, outfit_id')
        .eq('user_id', uid)
        .order('worn_date', ascending: false)
        .limit(limit);
    return (rows as List).map((e) => Map<String, dynamic>.from(e)).toList();
  }
}
