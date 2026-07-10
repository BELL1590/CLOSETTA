# Share Card Current Map

Phase 5.36 着手時点の共有カード関連実装の調査結果。

## Found files

- path: `lib/features/share_card/screens/share_card_screen.dart`
  role: 共有カード画面（テンプレ選択→プレビュー→AI投稿文生成→画像保存→共有）
  used_by: Home クイックアクション / AIコーデ画面「共有」/ コーデ詳細「共有」（`RouteNames.shareCard`）
  status: placeholder（グラデーション固定テンプレ＋AI生成テキスト。実アイテム画像・カテゴリ・trend_tags を使っていない）

- path: `lib/features/share_card/widgets/share_card_preview.dart`
  role: 共有カードのプレビュー Widget（グラデーション背景＋タイトル＋テキスト＋ハッシュタグ）
  used_by: `ShareCardScreen`
  status: placeholder（実データ非使用）

- path: `lib/domain/services/share_card_render_service.dart`
  role: Widget→PNG 化（screenshot）＋ OS 共有（share_plus `Share.shareXFiles`）
  used_by: `ShareCardScreen`
  status: used（再利用可能な実装。PNG生成・共有の実処理はここにある）

- path: `lib/data/models/share_card.dart`
  role: `ShareCardText`（AI投稿文）/ `ShareCard`（share_cards 行）モデル
  used_by: `ShareCardRepository`
  status: used（データ層）

- path: `lib/data/repositories/share_card_repository.dart`
  role: `share-card-text` Edge 呼び出し（AI投稿文生成）/ share_cards 保存
  used_by: `ShareCardScreen`
  status: mock/AI（`generateText` は AI 投稿文生成。今回の MVP では共有時に AI を呼ばない方針）

## Actual app entry points（着手前）

- item detail: no（アイテム詳細に共有導線なし）
- wear log: no（着用記録画面に共有導線なし）
- ai outfit: yes（`RouteNames.shareCard` へ push。プレースホルダー画面）
- home: yes（クイックアクション「共有カード」→ プレースホルダー画面。source なし）
- outfit detail: yes（`RouteNames.shareCard` へ push。プレースホルダー画面）

## Decision

- keep:
  - `ShareCardRenderService`（PNG生成＋share_plus 共有の実処理）— 新フローで再利用
  - `ShareCardRepository.createShareCard`（共有履歴の保存・任意）
- replace:
  - AIコーデ画面「共有」/ コーデ詳細「共有」→ 実データの共有カード（新 BottomSheet フロー）へ差し替え
  - Home クイックアクション「共有カード」→ 文脈のない generic 導線のため撤去（共有はアイテム/コーデ/着用記録から文脈的に行う）
- delete/deprecate:
  - `ShareCardScreen`（プレースホルダー画面）— 削除
  - `ShareCardPreview`（プレースホルダー Widget）— 削除
  - `RouteNames.shareCard` / ルーター定義 — 削除
  - `ShareCardRepository.generateText` の UI からの利用 — 停止（共有時 AI 呼び出しをしない）

## 差し替え後の実装（Phase 5.36）

- 新モデル: `lib/data/models/share_card_payload.dart`（`ShareCardType` / `ShareCardPayload`）
- 新カード: `lib/features/share_card/widgets/share_card_content.dart`（実データ・1:1・淡色背景・trend_tags 最大3件・CLOSETTA透かし・画像なしでも生成可）
- 新フロー: `lib/features/share_card/share_card_sheet.dart`（プレビュー BottomSheet →「共有する」→ PNG →`Share.shareXFiles`。生成中は disabled、失敗時 SnackBar）
- 実導線:
  - item detail: yes（共有ボタン追加）
  - wear log: yes（AppBar に共有アクション追加。選択アイテム＋日付＋メモから生成）
  - ai outfit: yes（新フローへ差し替え）
  - outfit detail: yes（新フローへ差し替え）
  - home: 撤去
