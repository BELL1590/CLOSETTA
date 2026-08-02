import 'dart:developer' as developer;
import 'dart:io';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/env.dart';
import '../../core/constants/category_constants.dart';
import '../../shared/services/image_compression_service.dart';
import '../../shared/services/wardrobe_image_storage_service.dart';
import '../datasources/mock/mock_data.dart';
import '../datasources/supabase/supabase_client_provider.dart';
import '../models/wardrobe_item.dart';
import '../models/wear_log.dart';

/// 一括削除の結果（UI表示・ログ用）。
class BulkDeleteResult {
  final int requestedCount;
  final int deletedCount;
  final bool storageCleanupHadError;
  const BulkDeleteResult({
    required this.requestedCount,
    required this.deletedCount,
    required this.storageCleanupHadError,
  });
}

/// wardrobe_items の CRUD・画像アップロード・着用統計付与
class WardrobeRepository {
  SupabaseClient get _db => SupabaseClientProvider.client;
  String get _uid => SupabaseClientProvider.currentUserId!;

  // 圧縮は純Dart。Storageサービスは非mock時のみ _db を参照して遅延生成。
  static const _compression = ImageImageCompressionService();
  WardrobeImageStorageService get _imageStorage =>
      WardrobeImageStorageService(_db, _compression);

  Future<List<WardrobeItem>> fetchItems({String? mainCategory}) async {
    if (Env.useMock) {
      final all = MockData.instance.items;
      return mainCategory == null
          ? all
          : all.where((i) => i.mainCategory == mainCategory).toList();
    }

    var query = _db
        .from('wardrobe_items')
        .select()
        .eq('user_id', _uid)
        .eq('is_archived', false);
    if (mainCategory != null) query = query.eq('main_category', mainCategory);
    final rows = await query.order('created_at', ascending: false);

    final stats = await _db
        .from('item_wear_stats')
        .select('wardrobe_item_id, wear_count, last_worn_date');
    final statMap = {
      for (final s in stats as List) s['wardrobe_item_id'] as String: s,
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
    if (Env.useMock) return MockData.instance.itemById(id);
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
    if (Env.useMock) return MockData.instance.items.length;
    final rows = await _db
        .from('wardrobe_items')
        .select('id')
        .eq('user_id', _uid)
        .eq('is_archived', false);
    return (rows as List).length;
  }

  /// 画像を圧縮し wardrobe-images/{user_id}/{itemId}/original.jpg(+thumb) へ
  /// アップロードして、保存すべき画像メタ情報を返す。
  Future<SavedWardrobeImage> uploadImage(String itemId, File file) {
    return _imageStorage.uploadWardrobeImage(
      userId: _uid,
      itemId: itemId,
      file: file,
    );
  }

  /// 表示用 signed URL を生成（private bucket）。失敗時は null（クラッシュさせない）。
  Future<String?> signedImageUrl(String storagePath) async {
    if (Env.useMock) return null;
    try {
      return await _imageStorage.createSignedUrl(storagePath);
    } catch (e) {
      // storage path は user_id を含むためログへ出さない（UI-9 §25）。
      developer.log('signed URL生成に失敗 type=${e.runtimeType}',
          name: 'WardrobeRepository');
      return null;
    }
  }

  /// 新規作成。id が指定されていればそれを使う（画像パスと一致させるため）。
  Future<String> createItem(WardrobeItem item) async {
    if (Env.useMock) {
      MockData.instance.addItem(item);
      return 'mock-${DateTime.now().millisecondsSinceEpoch}';
    }
    final map = item.toInsertMap()..['user_id'] = _uid;
    if (item.id.isNotEmpty) map['id'] = item.id;
    final inserted =
        await _db.from('wardrobe_items').insert(map).select('id').single();
    return inserted['id'] as String;
  }

  Future<void> updateItem(String id, WardrobeItem item) async {
    if (Env.useMock) {
      MockData.instance.replaceItem(id, item);
      return;
    }
    await _db.from('wardrobe_items').update(item.toInsertMap()).eq('id', id);
  }

  Future<void> archiveItem(String id) async {
    if (Env.useMock) return;
    await _db.from('wardrobe_items').update({'is_archived': true}).eq('id', id);
  }

  /// アイテム削除。DB削除を優先し、Storage画像（original/thumb）も削除する。
  /// Storage削除に失敗してもユーザー操作は完了扱い（ログのみ・§5）。
  Future<void> deleteItem(String id) async {
    if (Env.useMock) {
      MockData.instance.removeItem(id);
      return;
    }
    // 保存済みパスを取得（固定パスにもフォールバックできるよう両方カバー）
    final item = await fetchItem(id);
    await _db.from('wardrobe_items').delete().eq('id', id);
    try {
      await _imageStorage.deleteWardrobeImages(
        imageStoragePath:
            item?.imageStoragePath ?? _imageStorage.originalPath(_uid, id),
        thumbnailStoragePath:
            item?.thumbnailStoragePath ?? _imageStorage.thumbnailPath(_uid, id),
      );
    } catch (e, st) {
      developer.log('Storage画像の削除に失敗しました: itemId=$id',
          name: 'WardrobeRepository', error: e, stackTrace: st);
    }
  }

  /// 複数アイテムの一括削除。DB削除を優先し、Storage画像も一括削除する。
  /// Storage削除に失敗してもユーザー操作は完了扱い（result に記録・§5/§10）。
  Future<BulkDeleteResult> bulkDeleteItems(List<String> itemIds) async {
    final ids =
        itemIds.where((e) => e.isNotEmpty).toSet().toList(growable: false);
    if (ids.isEmpty) {
      return const BulkDeleteResult(
          requestedCount: 0, deletedCount: 0, storageCleanupHadError: false);
    }
    if (Env.useMock) {
      for (final id in ids) {
        MockData.instance.removeItem(id);
      }
      return BulkDeleteResult(
          requestedCount: ids.length,
          deletedCount: ids.length,
          storageCleanupHadError: false);
    }

    // 1) 削除対象の storage path を取得（無ければ固定パスにフォールバック）
    final rows = await _db
        .from('wardrobe_items')
        .select('id, image_storage_path, thumbnail_storage_path')
        .inFilter('id', ids);
    final paths = <String?>[];
    for (final r in rows as List) {
      final m = Map<String, dynamic>.from(r as Map);
      final id = m['id'] as String;
      paths.add((m['image_storage_path'] as String?) ??
          _imageStorage.originalPath(_uid, id));
      paths.add((m['thumbnail_storage_path'] as String?) ??
          _imageStorage.thumbnailPath(_uid, id));
    }

    // 2) DB一括削除（失敗時は throw → UIでエラー表示）
    await _db.from('wardrobe_items').delete().inFilter('id', ids);

    // 3) Storage一括削除（失敗してもログのみ）
    var storageErr = false;
    try {
      await _imageStorage.deleteObjects(paths);
    } catch (e, st) {
      storageErr = true;
      developer.log('一括Storage削除に失敗しました: ${ids.length}件',
          name: 'WardrobeRepository', error: e, stackTrace: st);
    }

    return BulkDeleteResult(
      requestedCount: ids.length,
      deletedCount: ids.length,
      storageCleanupHadError: storageErr,
    );
  }

  /// 画像だけ削除：DBの画像カラムを null/false にし、Storage画像も削除する。
  /// Storage削除失敗はログのみ（DB更新が成功すれば一覧/詳細は placeholder になる）。
  Future<void> removeItemImage(String id) async {
    if (Env.useMock) {
      MockData.instance.clearItemImage(id);
      return;
    }
    final item = await fetchItem(id);
    await _db
        .from('wardrobe_items')
        .update(WardrobeItem.clearedImageColumns)
        .eq('id', id);
    try {
      await _imageStorage.deleteWardrobeImages(
        imageStoragePath:
            item?.imageStoragePath ?? _imageStorage.originalPath(_uid, id),
        thumbnailStoragePath:
            item?.thumbnailStoragePath ?? _imageStorage.thumbnailPath(_uid, id),
      );
    } catch (e, st) {
      developer.log('画像削除時のStorage削除に失敗しました: itemId=$id',
          name: 'WardrobeRepository', error: e, stackTrace: st);
    }
  }

  /// 小物系カテゴリ（靴/バッグ/小物/雨具/防寒具）の点数
  Future<int> countAccessories() async {
    final items = await fetchItems();
    return items
        .where((i) =>
            CategoryConstants.accessoryCategories.contains(i.mainCategory))
        .length;
  }

  /// 着ていない服（未着用 or 最終着用30日以上前）
  Future<List<WardrobeItem>> getUnderusedItems({int days = 30}) async {
    final items = await fetchItems();
    final threshold = DateTime.now().subtract(Duration(days: days));
    return items.where((i) {
      if (i.wearCount == 0) return true;
      final last = i.lastWornDate;
      return last != null && last.isBefore(threshold);
    }).toList();
  }

  // ---- 着用記録（wear_logs / wear_log_items）----
  // 着用回数・最終着用日は item_wear_stats ビューで自動集計される。

  Future<void> addWearLog({
    required DateTime wornDate,
    String? outfitId,
    List<String> itemIds = const [],
    Map<String, dynamic>? weatherJson,
    String? memo,
  }) async {
    if (Env.useMock) {
      // モックでは記録タブに反映するのみ（着用回数の集計は固定値）
      MockData.instance.addWearLog(WearLog(
        id: '',
        userId: '',
        outfitId: outfitId,
        wornDate: wornDate,
        memo: memo,
        itemIds: itemIds,
      ));
      return;
    }
    final log = await _db
        .from('wear_logs')
        .insert({
          'user_id': _uid,
          'outfit_id': outfitId,
          'worn_date': wornDate.toIso8601String().split('T').first,
          'weather_json': weatherJson,
          'memo': memo,
        })
        .select('id')
        .single();
    final logId = log['id'] as String;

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
        for (final id in ids) {'wear_log_id': logId, 'wardrobe_item_id': id},
      ]);
    }
  }

  /// 着用記録の一覧（新しい順・記録タブ用・UI-1 §6）。
  /// 着用アイテムの id も併せて取得し、サムネイル表示に使う。
  Future<List<WearLog>> fetchWearLogs({int limit = 30}) async {
    if (Env.useMock) return MockData.instance.wearLogs;
    final rows = await _db
        .from('wear_logs')
        .select('id, user_id, worn_date, memo, outfit_id, '
            'wear_log_items(wardrobe_item_id)')
        .eq('user_id', _uid)
        .order('worn_date', ascending: false)
        .limit(limit);
    return (rows as List)
        .map((e) => WearLog.fromMap(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<List<Map<String, dynamic>>> recentWearLogs({int limit = 5}) async {
    if (Env.useMock) return const [];
    final rows = await _db
        .from('wear_logs')
        .select('id, worn_date, memo, outfit_id')
        .eq('user_id', _uid)
        .order('worn_date', ascending: false)
        .limit(limit);
    return (rows as List).map((e) => Map<String, dynamic>.from(e)).toList();
  }
}
