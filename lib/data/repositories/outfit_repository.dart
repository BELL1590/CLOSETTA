import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/env.dart';
import '../datasources/supabase/supabase_client_provider.dart';
import '../models/ai_suggestion.dart';
import '../models/outfit.dart';

/// outfits / outfit_items を扱うリポジトリ
class OutfitRepository {
  SupabaseClient get _db => SupabaseClientProvider.client;
  String get _uid => SupabaseClientProvider.currentUserId!;

  // モックモード用のインメモリ保存
  static final List<Outfit> _mockOutfits = [];

  Future<List<Outfit>> fetchOutfits({bool? aiGenerated}) async {
    if (Env.useMock) {
      return aiGenerated == null
          ? List.unmodifiable(_mockOutfits)
          : _mockOutfits.where((o) => o.aiGenerated == aiGenerated).toList();
    }
    var q =
        _db.from('outfits').select('*, outfit_items(*)').eq('user_id', _uid);
    if (aiGenerated != null) q = q.eq('ai_generated', aiGenerated);
    final rows = await q.order('created_at', ascending: false);
    return (rows as List)
        .map((e) => Outfit.fromMap(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<String> saveAiOutfit(AiOutfitResult result, {String? scene}) async {
    if (Env.useMock) {
      final id = 'mo${DateTime.now().millisecondsSinceEpoch}';
      _mockOutfits.insert(
        0,
        Outfit(
          id: id,
          userId: 'mock-user',
          name: result.outfitTitle,
          scene: scene,
          aiGenerated: true,
          aiComment: result.styleComment,
          score: result.score,
          createdAt: DateTime.now(),
          items: result.items
              .map((i) =>
                  OutfitItem(id: '', wardrobeItemId: i.itemId, role: i.role))
              .toList(),
        ),
      );
      return id;
    }

    final outfit = await _db
        .from('outfits')
        .insert({
          'user_id': _uid,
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

  Future<void> toggleFavorite(String outfitId, bool favorite) async {
    if (Env.useMock) {
      final idx = _mockOutfits.indexWhere((o) => o.id == outfitId);
      if (idx >= 0) {
        final o = _mockOutfits[idx];
        _mockOutfits[idx] = Outfit(
          id: o.id,
          userId: o.userId,
          name: o.name,
          scene: o.scene,
          aiGenerated: o.aiGenerated,
          favorite: favorite,
          aiComment: o.aiComment,
          score: o.score,
          createdAt: o.createdAt,
          items: o.items,
        );
      }
      return;
    }
    await _db.from('outfits').update({'favorite': favorite}).eq('id', outfitId);
  }
}
