# CLOSETTA リリース管理 セキュリティ設計（OPS-7）

作成: Phase OPS-7

> **Ops の Release 状態は、実際のストアの状態ではない。**
> **Store API 連携は未実装。**
> **required は Store 公開確認 + 別管理者承認 + Build Number + Grace が必須。**
> **古い Cache で利用者を永久にロックしない。**
> **Supabase 本番適用・Edge Deploy・実端末更新確認は未実施。**

このファイルに **Secret・証明書・Private Key・Provisioning Profile・
Store Credential・実メールアドレスを書かないこと。**

---

## 1. 守る資産

| # | 資産 | 影響 |
| --- | --- | --- |
| A1 | 署名鍵 / 証明書 / Provisioning Profile | 偽アプリの配布 |
| A2 | App Store Connect / Google Play の認証情報 | 不正な提出・公開・停止 |
| A3 | Codemagic の API Token | 任意ビルドの実行 |
| A4 | 必須更新ポリシー | **全利用者をアプリから締め出せる** |
| A5 | 公開 Release Snapshot | 誤った案内・任意 URL への誘導 |
| A6 | Release 台帳の承認記録 | 未検証ビルドの公開 |
| A7 | 監査ログ | 事後追跡の不能化 |

---

## 2. 脅威と対策

| # | 脅威 | 対策 |
| --- | --- | --- |
| T1 | 証明書・鍵・Profile が DB / Ops に置かれる | **列も入力欄も作らない**。Evidence は短いマスク済み参照だけ |
| T2 | Store Credential / API Token が保存される | 同上。Store API を呼ぶコードが 1 行も無い |
| T3 | Ops から勝手にストアへ提出・公開される | **App Store Connect / Google Play / Codemagic の API を実装しない**。状態は人が記録するだけ |
| T4 | Ops の記録がストアの状態と誤解される | 一覧・詳細・作成画面に固定文言を常時表示。submitted 以降は「手動で記録した値」と明記 |
| T5 | 作成者が自分のリリースを承認する | CHECK 制約 + RPC の両方で拒否（`OPS_RELEASE_SELF_APPROVAL_FORBIDDEN`） |
| T6 | Policy 作成者が自分の必須更新を承認する | 同上（`OPS_UPDATE_POLICY_SELF_APPROVAL_FORBIDDEN`）。有効化時にも `approved_by <> requested_by` を再確認 |
| T7 | 未検証のビルドが公開状態になる | `ready_for_approval` に必須 Checklist 完了を要求。`failed` が 1 件でも不可 |
| T8 | 実施していない確認が passed になる | 画面に固定の注意書き。必須項目の免除は owner 限定 + 理由必須 |
| T9 | ストアに存在しない版で必須更新が出る | required は対象 Release が `store_approved` / `live` かつ **ストア公開確認済み**であることを DB が要求 |
| T10 | 猶予なしで全利用者が締め出される | Grace 必須。24 時間未満は固定理由 + **owner 承認**のみ |
| T11 | 誤った Build 指定で新しい版まで締め出す | `minimum_build_number > target.build_number` を拒否 |
| T12 | バージョン文字列の比較で誤判定する | **判定は Build Number（整数）のみ**。`"1.10.0" < "1.9.0"` のような事故を構造的に排除 |
| T13 | Build Number が取れない端末が締め出される | 取得できないときは `null` にして **強制更新しない** |
| T14 | Platform 不一致の Policy が適用される | Snapshot は Platform 別。アプリ側でも `policy.platform != platform` を拒否 |
| T15 | 古い Cache で永久にロックされる | Cache 6 時間超で **recommended へ降格**、24 時間超で **Policy 無し（Fail-open）** |
| T16 | 壊れた Snapshot が保存される | `schemaVersion` を検証し、未知の版は保存も適用もしない |
| T17 | 必須更新中にサポートへ到達できない | 更新画面から サービス状況 / FAQ / 問い合わせ / 法務 を開ける。Router の allowlist にも登録 |
| T18 | 無限 Redirect でアプリが使えなくなる | 更新画面自身を allowlist に含め、解除後は Home へ戻す |
| T19 | Snapshot 経由で任意 URL を開かされる | **Store URL を DB / Snapshot から受け取らない**。Platform 固定設定のみ。WebView 不使用 |
| T20 | 公開文面に HTML / スクリプトが混ざる | DB の `release_assert_safe_text()` と Ops / Flutter の検証で三重に拒否 |
| T21 | Internal 情報が公開 Snapshot に出る | Snapshot は allowlist で組み立てる（Internal Summary / Checklist / Admin ID / Commit / Store Reference を含まない） |
| T22 | 公開 API から端末が識別される | `get-public-release-policy` は User ID / installation ID を要求しない。Client 入力を永続ログへ保存しない |
| T23 | 同時操作で台帳が壊れる | `expected_version` による Optimistic Lock（不一致は 40001） |
| T24 | 過去の記録が改ざんされる | `app_release_versions` / `app_update_policy_versions` は追記専用 |
| T25 | リリースから勝手に Push が飛ぶ | 固定リンクのみ。自動送信しない。既存の dryRun / テスト送信 / 二段階確認を維持 |
| T26 | 監査ログから鍵・認証情報が漏れる | Audit に渡すのは platform / version / build / status / count まで。`assert_no_sensitive_text()` も併用 |
| T27 | 未検証 Model の AI が本番へ出る | Checklist の AI カテゴリで Health 先行 Deploy の順序を固定（OPS-6 §1） |

---

## 3. 権限と AAL2

| 操作 | Permission |
| --- | --- |
| 閲覧 | `release.read` |
| 作成・編集・Checklist・状態記録 | `release.write` |
| 承認 | `release.approve` |
| 更新ポリシー | `release.policy.write` |
| ストア公開確認 | `release.store.confirm` |
| 必須項目の免除 | `release.write` **かつ Role = owner** |
| Grace 24 時間未満の承認 | `release.approve` **かつ Role = owner** |

すべて AAL2 必須。

---

## 4. 保存しないもの

```text
証明書 / Private Key / Provisioning Profile
Store Credential / App Store Connect API Key / Google Play Service Account
Codemagic API Token
Build Log 全文 / Screenshot
メールアドレス / JWT
任意 URL / Store URL
```

`app_releases` に残せるのは、hex の Commit SHA・短いブランチ名・
allowlist の build_provider・短い build_reference・
マスク済みの store_submission_reference だけ。

---

## 5. 公開 API（`get-public-release-policy`）

- Verify JWT **OFF**（未ログインでも更新案内を受け取れるようにする）
- 入力は `platform` / `currentSnapshotVersion` / `checksum` のみ
- **User ID / installation ID を要求しない**
- Rate Limit（Platform 単位・1 分 60 回）
- `Cache-Control` と ETag 相当
- 1MB 上限
- **Client 入力を永続ログへ保存しない**（結果コードだけ）
- **Store URL を返さない**

---

## 6. 未実施

- Supabase 本番への 0037 適用
- `get-public-release-policy` の本番デプロイ
- App Store Connect / Google Play / Codemagic の API 連携（**実装しない**）
- 実端末での必須更新・任意更新の表示確認
- 自動テストの実行
