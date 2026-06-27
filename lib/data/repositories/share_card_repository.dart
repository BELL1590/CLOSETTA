import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/env.dart';
import '../../core/errors/app_error.dart';
import '../datasources/supabase/supabase_client_provider.dart';
import '../models/share_card.dart';

/// share-card-text Edge Function 経由で投稿文・ハッシュタグを生成
class ShareCardRepository {
  SupabaseClient get _db => SupabaseClientProvider.client;

  Future<ShareCardText> generateText({
    required String cardType,
    String? sourceId,
  }) async {
    if (Env.useMock) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      return const ShareCardText(
        text: '今日は雨の日の通勤コーデ。濡れにくい靴と折りたたみ傘で快適に。',
        hashtags: ['#CLOSETTA', '#クローゼッタ', '#今日のコーデ', '#雨の日コーデ', '#着回し'],
      );
    }
    try {
      final res = await _db.functions.invoke('share-card-text', body: {
        'card_type': cardType,
        'source_id': sourceId,
      });
      final data = res.data;
      final map =
          data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};
      if (map['limit_reached'] == true) {
        throw LimitReachedError((map['error'] ?? '利用上限に達しました').toString());
      }
      return ShareCardText.fromMap(map);
    } on FunctionException catch (e) {
      final map =
          e.details is Map ? Map<String, dynamic>.from(e.details as Map) : {};
      if (e.status == 402 || map['limit_reached'] == true) {
        throw LimitReachedError((map['error'] ?? '利用上限に達しました').toString());
      }
      throw AppError((map['error'] ?? '投稿文の生成に失敗しました').toString());
    }
  }
}
