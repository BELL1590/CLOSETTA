import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/env.dart';
import '../../core/errors/app_error.dart';
import '../../core/utils/auth_error_log.dart';
import '../../features/item_form/models/ai_image_tagging_candidate.dart';
import '../datasources/mock/mock_data.dart';
import '../datasources/supabase/supabase_client_provider.dart';

/// AI画像タグ付けの実行モード（Hotfix）。
/// - create: 新規登録。現在の登録アイテム数で上限判定する。
/// - edit: 既存アイテムの再解析。本人所有なら上限判定をスキップ（Edge で所有確認）。
enum AiImageTaggingMode { create, edit }

/// AI画像タグ付け（Phase 5.32 / Hotfix・登録補助AI）。
/// - AIクレジットは消費しない（上限は「現在の登録アイテム数」で判定＝削除で回復）
/// - 編集（本人所有）は上限をスキップ（mode=edit + itemId を送る）
/// - 画像は縮小済み JPEG bytes を base64 で送る（1MB以下）
/// - APIキー・base64画像はログに出さない
class AiImageTaggingRepository {
  /// decode 後 1MB（Edge 側と同じ上限。超過分は送らない）。
  static const int maxImageBytes = 1024 * 1024;

  Future<AiImageTaggingCandidate> analyzeImage({
    required String requestId,
    required Uint8List imageBytes,
    required String mimeType,
    AiImageTaggingMode mode = AiImageTaggingMode.create,
    String? itemId,
  }) async {
    // edit は既存アイテムの再解析。itemId は必須（Edge で本人所有を確認）。
    final isEdit = mode == AiImageTaggingMode.edit;
    if (Env.useMock) return _mockAnalyze(isEdit: isEdit, itemId: itemId);

    if (imageBytes.length > maxImageBytes) {
      throw const ImageTooLargeError();
    }
    try {
      debugPrint('[image-tagging] invoke ai-image-tagging '
          'requestId=$requestId mode=${mode.name} itemId=${itemId ?? '-'} '
          'bytes=${imageBytes.length} mime=$mimeType');
      final fnSw = Stopwatch()..start();
      final res = await SupabaseClientProvider.client.functions
          .invoke('ai-image-tagging', body: {
        'requestId': requestId,
        'imageBase64': base64Encode(imageBytes),
        'mimeType': mimeType,
        'mode': isEdit ? 'edit' : 'create',
        'itemId': isEdit ? itemId : null,
        'context': {'source': 'wardrobe_item_form'},
      });
      fnSw.stop();
      debugPrint('[perf][image-tagging] requestId=$requestId '
          'function_ms=${fnSw.elapsedMilliseconds}');
      final map = (res.data is Map)
          ? Map<String, dynamic>.from(res.data as Map)
          : const <String, dynamic>{};
      if (map['success'] != true) {
        throw mapTaggingError(map['code']?.toString(), map, null);
      }
      // 実機確認用ログ（Phase 5.35.1）。個人情報・画像・キーは出さない。
      // subCategory は null を明示（null の場合 subCategory=null と分かる）。
      final candMap = (map['candidate'] as Map?) ?? const {};
      final trendTagsLen = (candMap['trendTags'] is List)
          ? (candMap['trendTags'] as List).length
          : 0;
      debugPrint('[image-tagging] 応答 category=${candMap['category']} '
          'subCategory=${candMap['subCategory']} '
          'trendTags=$trendTagsLen '
          'used=${(map['usage'] as Map?)?['used']}');
      return AiImageTaggingCandidate.fromMap(map);
    } on FunctionException catch (e, st) {
      logAuthError('[image-tagging] invoke failed:', e, st);
      final map = (e.details is Map)
          ? Map<String, dynamic>.from(e.details as Map)
          : const <String, dynamic>{};
      throw mapTaggingError(map['code']?.toString(), map, e.status);
    } catch (e, st) {
      if (e is AppError) rethrow;
      logAuthError('[image-tagging] invoke failed:', e, st);
      rethrow;
    }
  }

  /// ai-image-tagging のエラーコード/HTTPステータスを専用例外へ変換。
  ///
  /// Phase OPS-6:
  /// - `AI_TEMPORARILY_UNAVAILABLE` / 503 は **登録上限と区別する**。
  ///   `LimitReachedError` を継承しないので Paywall へ誘導されない。
  /// - AI 系の文言はサーバー応答をそのまま使わず、固定文言へ寄せる。
  @visibleForTesting
  static Object mapTaggingError(
      String? code, Map<String, dynamic> map, int? status) {
    final message = (map['message'] ?? map['error'])?.toString();
    // AI 停止中（Kill Switch / Runtime Config 取得失敗）。画像は送信していない。
    if (code == 'AI_TEMPORARILY_UNAVAILABLE' || status == 503) {
      return const AiTemporarilyUnavailableError();
    }
    if (code == 'IMAGE_TAGGING_ITEM_NOT_OWNED' || status == 403) {
      return ImageTaggingItemNotOwnedError(message ?? 'このアイテムを編集できません。');
    }
    if (code == 'IMAGE_TAGGING_ITEM_LIMIT_REACHED' ||
        code == 'IMAGE_TAGGING_LIMIT_REACHED' ||
        status == 402) {
      return ImageTaggingLimitReachedError(
          message ?? '登録できるアイテム数の上限に達しています。不要なアイテムを削除すると再度使えます。');
    }
    if (code == 'IMAGE_TOO_LARGE' || status == 413) {
      return ImageTooLargeError(message ?? '画像が大きすぎます（1MB以下にしてください）');
    }
    if (code == 'UNSUPPORTED_IMAGE_TYPE' || status == 415) {
      return UnsupportedImageTypeError(
          message ?? '対応していない画像形式です（jpeg/png/webp）');
    }
    if (code == 'AI_TIMEOUT' || status == 504) {
      return const AiTimeoutError();
    }
    if (code == 'AI_PROVIDER_ERROR' || status == 502) {
      // message はサーバーの固定文言。reason はログ専用で UI へ出さない。
      return AiProviderError(
        AiUserMessages.providerError,
        map['reason']?.toString(),
      );
    }
    if (code == 'AI_INVALID_RESPONSE' || status == 422) {
      return AiInvalidResponseError(message ?? '画像の解析に失敗しました');
    }
    return AppError(message ?? '画像の解析に失敗しました（${status ?? ''}）');
  }

  // ---- モック（Env.useMock 時） ----
  AiImageTaggingCandidate _mockAnalyze({bool isEdit = false, String? itemId}) {
    final m = MockData.instance;
    final limit = m.user.isPremium ? 1000 : 30;
    // 上限判定は「現在の登録アイテム数」（Hotfix）。累計回数では判定しない。
    final currentItems = m.taggingItemCountOverride ?? m.items.length;
    if (isEdit) {
      // 編集は本人所有の既存アイテム再解析。itemId 必須・所有確認（他人/未存在は拒否）。
      final owned =
          itemId != null && m.items.any((i) => i.id == itemId && !i.isArchived);
      if (!owned) {
        throw const ImageTaggingItemNotOwnedError();
      }
      // 上限判定はスキップ（枠が満杯でも再解析できる）。
    } else if (currentItems >= limit) {
      throw const ImageTaggingLimitReachedError();
    }
    m.imageTaggingUsed++; // 記録用（監査/費用ログ相当・上限判定には使わない）
    return AiImageTaggingCandidate(
      name: '白いブラウス',
      category: 'トップス',
      subCategory: 'ブラウス',
      colors: const ['白'],
      seasons: const ['春', '夏'],
      scenes: const ['通勤', '休日'],
      memo: '軽い印象のトップスとして使いやすそうです',
      trendTags: const ['シアー素材'], // mock（Phase 5.34B・seed の active 相当）
      // used は「このアイテム登録後の枠使用数」を表す（Edge と同じ意味）。
      used: currentItems + 1,
      limit: limit,
    );
  }
}
