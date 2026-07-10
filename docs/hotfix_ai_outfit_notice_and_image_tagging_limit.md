# Hotfix: AIコーデ通知残留 + AI入力補助上限（アイテム数連動）

対象: CLOSETTA / 共有カード実装とは別コミット。

## A. AIコーデ成功通知の残留・重なり

- 原因: 各通知が `duration` 未指定（既定4秒）で、`clearSnackBars()` していなかったため、
  連続生成・画面遷移時に通知がキュー/重なりで残って見えた。生成成功時の通知自体も無かった。
- 修正: `AiOutfitScreen` に `_snack()` ヘルパーを追加。
  - 表示前に `clearSnackBars()`（重なり防止）
  - `SnackBarBehavior.floating` + `Duration`（成功2秒 / エラー4秒 / 保存4秒）で自動消滅
  - 生成成功時に「AIコーデを作成しました」（2秒）を表示
  - 保存成功の SnackBar（着用記録アクション付き）は 4 秒＋`clearSnackBars()`

## B. AI入力補助の上限を「現在の登録アイテム数」連動へ

- 原因: `ai-image-tagging` が `feature_usage_logs` の累計回数で上限判定していたため、
  アイテムを削除しても枠が戻らなかった。
- 修正（Edge `supabase/functions/ai-image-tagging/index.ts`）:
  - 上限判定を `wardrobe_items`（`is_archived = false`）の現在件数に変更（Free 30 / Premium 1000）。
  - エラーコードを `IMAGE_TAGGING_ITEM_LIMIT_REACHED`、文言を
    「登録できるアイテム数の上限に達しています。不要なアイテムを削除すると再度使えます。」に変更。
  - `feature_usage_logs` への記録（`credit_cost=0` / `credit_source` / `feature_name=image_tagging`）は維持。
    監査・費用ログ用として残し、上限判定には使わない。
  - `consume_ai_credit` / `refund_ai_credit` は引き続き呼ばない（AIクレジット非消費）。
- Flutter:
  - `AiImageTaggingRepository.mapTaggingError` が新旧コード両方を `ImageTaggingLimitReachedError` にマップ。
  - `ImageTaggingLimitReachedError` の既定文言・`code` をアイテム数上限に更新。
  - モック（`_mockAnalyze`）は現在アイテム数（`items.length`、テストは `taggingItemCountOverride`）で判定。
  - `colors` の提案・parse・プレビュー表示・反映は従来どおり維持。

## Settings 表示

- 「画像入力補助 n / 30回」を廃止。
- 「アイテム登録数 n / 30点」を主表示にし、補足「AI入力補助は登録枠内で利用できます」を追加。
- `UsageRepository` は表示用の `feature_usage_logs` 累計クエリを廃止（不要な往復を削減）。

## Known Issues

- 新規登録 / 編集の区別（`mode` / `itemId`）は今回未対応。MVPでは全て「新規登録扱い」で
  現在アイテム数により判定する。したがって上限（例: Free 30/30）に達した状態で
  既存アイテムを編集して再解析する場合も上限メッセージになる（手入力での編集は可能）。
  将来対応する場合は request body に `mode: "edit"` / `itemId` を追加し、本人所有の
  `itemId` のときは件数判定をスキップする（本人以外/未存在は拒否）。
