import 'package:supabase_flutter/supabase_flutter.dart';
import '../datasources/supabase/supabase_client.dart';
import '../models/ai_outfit_result.dart';

/// outfits / outfit_items を扱うリポジトリ
class OutfitRepository {
  SupabaseClient get _db => SupabaseService.client;

  /// AI提案コーデを保存
  Future<String> saveAiOutfit(AiOutfitResult result, {String? scene}) async {
    final uid = SupabaseService.currentUser!.id;
    final outfit = await _db
        .from('outfits')
        .insert({
          'user_id': uid,
          'name': result.outfitTitle,
          'scene': scene,
          'ai_generated': true,
          'ai_comment': result.styleComment,
          'score': result.score,
        })
        .select('id')
        .single();

    final outfitId = outfit['id'] as String;
    if (result.items.isNotEmpty) {
      await _db.from('outfit_items').insert([
        for (final it in result.items)
          {
            'outfit_id': outfitId,
            'wardrobe_item_id': it.itemId,
            'role': it.role,
          },
      ]);
    }
    return outfitId;
  }

  Future<List<Map<String, dynamic>>> fetchOutfits({bool? aiGenerated}) async {
    final uid = SupabaseService.currentUser!.id;
    var q = _db.from('outfits').select().eq('user_id', uid);
    if (aiGenerated != null) q = q.eq('ai_generated', aiGenerated);
    final rows = await q.order('created_at', ascending: false);
    return (rows as List).map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<void> toggleFavorite(String outfitId, bool favorite) async {
    await _db.from('outfits').update({'favorite': favorite}).eq('id', outfitId);
  }
}
