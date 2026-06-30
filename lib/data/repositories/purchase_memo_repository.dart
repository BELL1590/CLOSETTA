import 'dart:developer' as developer;
import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/env.dart';
import '../../shared/services/image_compression_service.dart';
import '../../shared/services/memo_image_storage_service.dart';
import '../../shared/services/wardrobe_image_storage_service.dart';
import '../datasources/mock/mock_data.dart';
import '../datasources/supabase/supabase_client_provider.dart';
import '../models/purchase_memo.dart';

/// purchase_memos を扱うリポジトリ
class PurchaseMemoRepository {
  SupabaseClient get _db => SupabaseClientProvider.client;
  String get _uid => SupabaseClientProvider.currentUserId!;

  static const _compression = ImageImageCompressionService();
  MemoImageStorageService get _imageStorage =>
      MemoImageStorageService(_db, _compression);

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

  Future<PurchaseMemo?> fetchMemo(String id) async {
    if (Env.useMock) return MockData.instance.memoById(id);
    final row =
        await _db.from('purchase_memos').select().eq('id', id).maybeSingle();
    if (row == null) return null;
    return PurchaseMemo.fromMap(Map<String, dynamic>.from(row));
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

  /// 全件数（全ステータス対象・件数制限の判定に使う・Phase 5.21）。
  Future<int> countMemos() async {
    if (Env.useMock) return MockData.instance.memos.length;
    final rows = await _db
        .from('purchase_memos')
        .select('id')
        .eq('user_id', _uid);
    return (rows as List).length;
  }

  Future<String> createMemo(PurchaseMemo memo) async {
    if (Env.useMock) {
      return MockData.instance.addMemo(memo);
    }
    final map = memo.toInsertMap()..['user_id'] = _uid;
    if (memo.id.isNotEmpty) map['id'] = memo.id;
    final inserted =
        await _db.from('purchase_memos').insert(map).select('id').single();
    return inserted['id'] as String;
  }

  Future<void> updateMemo(String id, PurchaseMemo memo) async {
    if (Env.useMock) {
      MockData.instance.replaceMemo(id, memo);
      return;
    }
    await _db.from('purchase_memos').update(memo.toInsertMap()).eq('id', id);
  }

  Future<void> updateStatus(String id, String status) async {
    if (Env.useMock) {
      MockData.instance.updateMemoStatus(id, status);
      return;
    }
    await _db.from('purchase_memos').update({'status': status}).eq('id', id);
  }

  /// メモ削除。DB削除を優先し、Storage画像も削除する（失敗してもログのみ）。
  Future<void> deleteMemo(String id) async {
    if (Env.useMock) {
      MockData.instance.removeMemo(id);
      return;
    }
    final memo = await fetchMemo(id);
    await _db.from('purchase_memos').delete().eq('id', id);
    try {
      await _imageStorage.deleteMemoImages(
        imageStoragePath:
            memo?.imageStoragePath ?? _imageStorage.originalPath(_uid, id),
        thumbnailStoragePath: memo?.thumbnailStoragePath ??
            _imageStorage.thumbnailPath(_uid, id),
      );
    } catch (e, st) {
      developer.log('メモ画像のStorage削除に失敗しました: memoId=$id',
          name: 'PurchaseMemoRepository', error: e, stackTrace: st);
    }
  }

  /// 複数メモの一括削除（Phase 5.22）。DB削除を優先し、Storage画像も一括削除する。
  /// Storage削除に失敗してもユーザー操作は完了扱い（ログのみ）。削除件数を返す。
  Future<int> bulkDeleteMemos(List<String> ids) async {
    final clean =
        ids.where((e) => e.isNotEmpty).toSet().toList(growable: false);
    if (clean.isEmpty) return 0;
    if (Env.useMock) {
      for (final id in clean) {
        MockData.instance.removeMemo(id);
      }
      return clean.length;
    }

    // 1) 画像 path を取得（無ければ固定パスにフォールバック）
    final rows = await _db
        .from('purchase_memos')
        .select('id, image_storage_path, thumbnail_storage_path')
        .inFilter('id', clean);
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
    await _db.from('purchase_memos').delete().inFilter('id', clean);

    // 3) Storage一括削除（失敗してもログのみ・一部失敗で全体を止めない）
    try {
      await _imageStorage.deleteObjects(paths);
    } catch (e, st) {
      developer.log('メモ画像の一括Storage削除に失敗しました: ${clean.length}件',
          name: 'PurchaseMemoRepository', error: e, stackTrace: st);
    }
    return clean.length;
  }

  /// 画像だけ削除：DBの画像カラムを null/false にし、Storage画像も削除する。
  Future<void> removeMemoImage(String id) async {
    if (Env.useMock) {
      MockData.instance.clearMemoImage(id);
      return;
    }
    final memo = await fetchMemo(id);
    await _db
        .from('purchase_memos')
        .update(PurchaseMemo.clearedImageColumns)
        .eq('id', id);
    try {
      await _imageStorage.deleteMemoImages(
        imageStoragePath:
            memo?.imageStoragePath ?? _imageStorage.originalPath(_uid, id),
        thumbnailStoragePath: memo?.thumbnailStoragePath ??
            _imageStorage.thumbnailPath(_uid, id),
      );
    } catch (e, st) {
      developer.log('メモ画像削除時のStorage削除に失敗しました: memoId=$id',
          name: 'PurchaseMemoRepository', error: e, stackTrace: st);
    }
  }

  /// 画像を圧縮し purchase-memo-images/{user}/{memo}/... へアップロードする。
  Future<SavedWardrobeImage> uploadImage(String memoId, File file) {
    return _imageStorage.uploadMemoImage(
      userId: _uid,
      memoId: memoId,
      file: file,
    );
  }

  /// 表示用 signed URL を生成（private bucket）。失敗時は null。
  Future<String?> signedImageUrl(String storagePath) async {
    if (Env.useMock) return null;
    try {
      return await _imageStorage.createSignedUrl(storagePath);
    } catch (e) {
      developer.log('メモ画像 signed URL生成に失敗: $storagePath ($e)',
          name: 'PurchaseMemoRepository');
      return null;
    }
  }
}
