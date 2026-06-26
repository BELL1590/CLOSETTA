import 'dart:io';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../datasources/supabase/supabase_client.dart';
import '../models/wardrobe_item.dart';

/// wardrobe_items の CRUD・画像アップロード・着用統計付与
class WardrobeRepository {
  SupabaseClient get _db => SupabaseService.client;

  /// 着用統計を結合したアイテム一覧を取得
  Future<List<WardrobeItem>> fetchItems({String? mainCategory}) async {
    final uid = SupabaseService.currentUser!.id;
    var query = _db
        .from('wardrobe_items')
        .select()
        .eq('user_id', uid)
        .eq('is_archived', false);
    if (mainCategory != null) {
      query = query.eq('main_category', mainCategory);
    }
    final rows = await query.order('created_at', ascending: false);

    // 着用統計を別取得して結合
    final stats = await _db
        .from('item_wear_stats')
        .select('wardrobe_item_id, wear_count, last_worn_date');
    final statMap = {
      for (final s in stats as List)
        s['wardrobe_item_id'] as String: s,
    };

    return (rows as List).map((r) {
      final m = Map<String, dynamic>.from(r as Map);
      final st = statMap[m['id']];
      if (st != null) {
        m['wear_count'] = st['wear_count'];
        m['last_worn_date'] = st['last_worn_date'];
      }
      return WardrobeItem.fromMap(m);
    }).toList();
  }

  Future<WardrobeItem?> fetchItem(String id) async {
    final row =
        await _db.from('wardrobe_items').select().eq('id', id).maybeSingle();
    if (row == null) return null;
    final stat = await _db
        .from('item_wear_stats')
        .select('wear_count, last_worn_date')
        .eq('wardrobe_item_id', id)
        .maybeSingle();
    final m = Map<String, dynamic>.from(row);
    if (stat != null) {
      m['wear_count'] = stat['wear_count'];
      m['last_worn_date'] = stat['last_worn_date'];
    }
    return WardrobeItem.fromMap(m);
  }

  Future<int> countItems() async {
    final uid = SupabaseService.currentUser!.id;
    final rows = await _db
        .from('wardrobe_items')
        .select('id')
        .eq('user_id', uid)
        .eq('is_archived', false);
    return (rows as List).length;
  }

  /// 画像を wardrobe-images/{user_id}/{itemId}.jpg にアップロードしURL取得
  Future<String> uploadImage(String itemId, File file) async {
    final uid = SupabaseService.currentUser!.id;
    final path = '$uid/$itemId.jpg';
    await _db.storage.from('wardrobe-images').upload(
          path,
          file,
          fileOptions: const FileOptions(upsert: true, contentType: 'image/jpeg'),
        );
    // 非公開バケットのため署名URLを返す（長期）
    return _db.storage
        .from('wardrobe-images')
        .createSignedUrl(path, 60 * 60 * 24 * 365);
  }

  Future<String> createItem(WardrobeItem item) async {
    final uid = SupabaseService.currentUser!.id;
    final map = item.toInsertMap()..['user_id'] = uid;
    final inserted =
        await _db.from('wardrobe_items').insert(map).select('id').single();
    return inserted['id'] as String;
  }

  Future<void> updateItem(String id, WardrobeItem item) async {
    await _db.from('wardrobe_items').update(item.toInsertMap()).eq('id', id);
  }

  Future<void> updateImageUrl(String id, String imageUrl) async {
    await _db.from('wardrobe_items').update({'image_url': imageUrl}).eq('id', id);
  }

  Future<void> archiveItem(String id) async {
    await _db.from('wardrobe_items').update({'is_archived': true}).eq('id', id);
  }
}
