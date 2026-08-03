import 'package:flutter_test/flutter_test.dart';

import 'support/cross_platform.dart';

/// Hotfix: AI画像入力補助の上限を「現在の登録アイテム数」連動にした退行防止。
/// Edge Function のソース検査で仕様を固定する。
///
/// 改行を含むパターンを比較するため、読み込み時に LF へ正規化する。
void main() {
  final fn = readSourceSync('supabase/functions/ai-image-tagging/index.ts');

  group('ai-image-tagging: アイテム数連動の上限判定', () {
    test('上限判定は wardrobe_items の現在件数（is_archived=false）で行う', () {
      expect(fn.contains('.from("wardrobe_items")'), true);
      expect(fn.contains('.eq("is_archived", false)'), true);
    });

    test('上限判定に feature_usage_logs の count を使わない', () {
      // feature_usage_logs は残るが「count 判定」には使わない。
      // count 用 select は wardrobe_items 側のみ。
      expect(
        fn.contains('.from("feature_usage_logs")\n'
            '    .select("*", { count: "exact", head: true })'),
        false,
      );
    });

    test('アイテム数上限のエラーコードを返す', () {
      expect(fn.contains('IMAGE_TAGGING_ITEM_LIMIT_REACHED'), true);
    });

    test('feature_usage_logs への記録（credit_cost=0）は維持する', () {
      expect(fn.contains('.from("feature_usage_logs").insert('), true);
      expect(fn.contains('credit_cost: 0'), true);
      expect(fn.contains('feature_name: FEATURE'), true);
    });

    test('AIクレジット消費/返却は呼ばない（従来どおり非消費）', () {
      expect(fn.contains('consume_ai_credit'), false);
      expect(fn.contains('refund_ai_credit'), false);
    });
  });

  group('ai-image-tagging: 編集時は上限スキップ（本人所有確認）', () {
    test('mode を parse し、未指定は create（後方互換）', () {
      expect(fn.contains('body.mode === "edit" ? "edit" : "create"'), true);
    });

    test('edit は本人所有確認（user_id 一致・is_archived=false）を行う', () {
      expect(fn.contains('if (mode === "edit")'), true);
      // 所有確認クエリ（id + user_id + is_archived）
      expect(fn.contains('.eq("id", itemId)'), true);
      expect(fn.contains('.eq("user_id", userId)'), true);
      expect(fn.contains('editAllowed = true'), true);
    });

    test('itemId なし / 未所有は 403 で拒否', () {
      expect(fn.contains('IMAGE_TAGGING_ITEM_NOT_OWNED'), true);
      expect(fn.contains('}, 403)'), true);
    });

    test('上限判定は create のみ（editAllowed ならスキップ）', () {
      expect(fn.contains('if (!editAllowed && used >= limit)'), true);
    });

    test('mode はログに出す（itemId は可・秘密情報は出さない）', () {
      expect(fn.contains('mode=\${mode}'), true);
      // JWT / service_role / base64 はログに出さない
      final logLines = fn
          .split('\n')
          .where(
              (l) => l.contains('console.log') || l.contains('console.error'))
          .join('\n');
      for (final secret in ['jwt', 'serviceKey', 'imageBase64', 'apiKey']) {
        expect(logLines.contains(secret), false, reason: secret);
      }
    });
  });
}
