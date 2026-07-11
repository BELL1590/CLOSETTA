# Hotfix: AI入力補助の subCategory 保存保証

## 原因

保存経路（フォームstate→insert/update→DB→fromMap→再読込）は全て正常だった。
真因は **Edge プロンプトが `"subCategory":string|null` の自由記述**だったこと。
AI が taxonomy 外の値（例「ニットセーター」）を返し、Flutter 側 `_applyCandidate` の
taxonomy 検証で**無言で null 化**され、name も subCategory も空のまま保存されていた。

## 調査結果（正常確認済みの経路）

- Edge レスポンス: `candidate.subCategory` を返却（40字制限）
- `AiImageTaggingCandidate.fromMap`: subCategory 保持
- フォーム: 編集初期値 `_subCategory = it.subCategory` / 手動 category 変更時は
  無効 subCategory のみクリア
- 保存: `_save` → `toInsertMap()['sub_category']`（create/update とも同じ Map）
- モデル: `fromMap` が `sub_category` を読む / `copyWithImage`・`clearImageFields` 維持
- 再読込: 保存後 `invalidateWardrobe` で一覧/詳細 provider を invalidate 済み

## 修正内容

### Edge（ai-image-tagging）
- `SUB_CATEGORIES`（Flutter の wardrobe_taxonomy.dart と同一の DB 保存値）を追加
- プロンプトで「categoryに対応する一覧から必ず選ぶ（該当なしは null）」と指示
- `normalizeSubCategory`: 一覧外は部分一致で救済（ニットセーター→ニット）、
  無理なら `[ai-image-tagging] subCategory rejected ...` を出して null

### Flutter
- `AiImageTaggingCandidate.fromMap`: 空文字/空白の name・subCategory・memo を null に正規化
- `subCategoryFor(category)` を追加（taxonomy 検証の最終防御・テスト可能な純関数）
- `_applyCandidate`: 検証は helper 経由に変更し、拒否時
  `[image-tagging] subCategory rejected category=... subCategory=...`、
  反映後 `[item-form] apply-ai category=... subCategory=...` を debug 出力
- `_save`: 保存直前に `[item-form] save mode=create/edit itemId=... category=... subCategory=...`

## 既存データ

sub_category が空の既存アイテムは自動では埋めない（一括再解析はしない）。
編集画面で AI 入力補助 → 反映 → 保存すれば subCategory が保存される。

## 維持

- DB migration なし / taxonomy 追加なし / 共有カード表示ロジック変更なし
- AI 利用上限（アイテム数連動・edit スキップ）・クレジット非消費は不変
