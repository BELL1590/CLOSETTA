---
name: flutter-app-dev
description: Flutterスマホアプリ開発で、既存構成を壊さずに画面・状態管理・API連携・テスト・レビューを進めるための開発スキル。Flutter/Dart実装、仕様書作成、バグ修正時に使用する。
---

# Flutter App Development Skill

## このリポジトリ固有の前提（CLOSETTA）

- 状態管理は **Riverpod**（`lib/core/providers.dart` に集約）。ルーティングは **go_router**
  （`lib/core/router/`、認証分岐は `authControllerProvider` の redirect）。
- `SUPABASE_URL` 未設定なら**モックモード**（`Env.useMock` → `MockData`）。UI確認・テストはこれで動く。
- 色は `colorTokensProvider`（テーマカラー5色）、余白等は `designTokensProvider` を参照。
  `AppColors` 直書きを増やさない。
- 制限系は `UsageLimitService`（Free 30点 / メモ20件）。新規のみブロック、編集・削除は許可。
- 非同期コールバックでは **await 前に repository/notifier を退避**し、await 後の
  `ref` / UI 操作は `mounted` を確認する（"Cannot use ref after disposed" 対策）。

### テストの既知の罠

- `Image.file` の描画待ちは widget tester がハングする → 描画アサートは避ける
- ローディング中インジケータがある画面は `pumpAndSettle` でなく**離散 pump**
- 長い ListView は `scrollUntilVisible` + `ensureVisible` で対象を出してから操作
- `MockData` はプロセス内共有 → テストごとに**一意な名前**を使うか tearDown で復元

## 基本方針

- 既存のディレクトリ構成・命名規則・状態管理方式を最初に確認する
- いきなり大規模リファクタリングしない
- 変更は小さな差分に分ける
- 実装前に「何を変えるか」「影響範囲」「確認方法」を整理する
- 仕様書・開発指示書は Markdown 形式で作成する
- UI、状態管理、データ保存、API連携、エラーハンドリングを分けて考える

## 実装前チェック

作業前に以下を確認する。

1. `pubspec.yaml`
2. `lib/` 配下の構成
3. 既存のルーティング方式
4. 状態管理方式
5. 画像・アセット管理
6. Supabase/Firebase/APIなど外部連携の有無
7. 既存画面のUIトーン

## 実装手順

1. 仕様を短く整理する
2. 既存コードから変更対象を特定する
3. 必要なファイルだけ作成・編集する
4. UIとロジックを分離する
5. エラー時・空データ時・通信中の表示を用意する
6. 最後に確認手順を提示する

## レビュー観点

- 既存機能を壊していないか
- ハードコードが増えすぎていないか
- 画像・APIキー・秘密情報を直書きしていないか
- Android/iOS両方で問題が出にくい構成か
- 画面遷移が分かりやすいか
- ユーザーが迷わないUIになっているか

## 出力ルール

コード変更を行う場合は、最後に以下をまとめる。

- 変更したファイル
- 追加した機能
- 動作確認方法
- 次にやるべきこと
