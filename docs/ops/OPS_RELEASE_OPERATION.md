# CLOSETTA リリース管理 運用手順（OPS-7）

作成: Phase OPS-7

> **Ops の Release 状態は、実際のストアの状態ではない。**
> **Store API 連携は未実装。** ストアへの提出・審査・公開は
> App Store Connect / Google Play Console で人が行う。
> **Supabase 本番適用・Edge Deploy・実端末更新確認は未実施。**

---

## 1. 画面

| Route | 内容 | 必要 Permission |
| --- | --- | --- |
| `/releases` | 台帳の概要と一覧 | `release.read` |
| `/releases/new` | リリースの新規作成 | `release.write` |
| `/releases/:id` | 詳細・承認・ストア確認・状態記録 | `release.read`（操作は各権限） |
| `/releases/:id/checklist` | チェックリスト | `release.read`（記録は `release.write`） |
| `/releases/policies` | 更新ポリシー一覧 | `release.read` |
| `/releases/policies/new` | ポリシー作成 | `release.policy.write` |
| `/releases/policies/:id` | ポリシー詳細・承認・有効化 | `release.read`（操作は各権限） |

すべて Lazy Load。UI の出し分けは補助で、最終判定は DB（RLS / RPC）が行う。

---

## 2. リリースを作る

1. `/releases/new` を開く
2. プラットフォームとチャネルを選ぶ
   - Android では TestFlight を選べない
   - iOS ではクローズドテストを選べない
3. Version Name（SemVer）と Build Number（1 以上の整数）を入れる
   - 同じ platform / channel / build の重複は DB が拒否する
   - **更新判定は Build Number（整数）で行う。**
     バージョン文字列の辞書順比較はしない
4. タイトル・公開 Release Notes・社内メモを書く
   - 公開文面に HTML・画像・外部 URL は入力できない
5. Commit SHA（hex のみ）とブランチを記録する

> **Secret・証明書・Private Key・Provisioning Profile・
> Store の認証情報・URL の入力欄は存在しない。**

作成すると、Checklist が Template から展開される（**すべて未確認**）。

---

## 3. チェックリストを進める

1. `/releases/:id/checklist` を開く
2. 実際に確認した項目だけを「確認済み」にする
   - **実行していない確認を「確認済み」にしない**
3. 問題があれば「問題あり」にする（1 件でもあると承認を依頼できない）
4. 対象外の項目は「対象外」にする
5. どうしても実施できない必須項目は「免除」にする
   - **owner のみ**が実行できる
   - 理由の記録が必須

記録に書いてよいのは「確認したこと」と短いマスク済み参照だけ。
Secret の値・証明書・URL・ログ全文は書かない。

### 3.1 AI（OPS-6）の順序

AI カテゴリの項目は **この順序どおり**に並んでいる。

```text
1. migration 0036 を適用した
2. ai-provider-health だけを先行 Deploy した
3. 現在 Model の Metadata Health / Smoke Test を実施した
4. 確認済み Model だけを active / selectable へ昇格した
5. ai-outfit / ai-image-tagging / update-trend-dictionary を Deploy した
6. Runtime Config / Fallback / Kill Switch を Staging で確認した
7. maintain-ai-ops-data を Deploy した
8. AI_OPS_CRON_TOKEN と Cron を設定した
```

**未検証 Model を新しい Route へ切り替えない。**
詳細は `../release/OPS6_AI_DEPLOYMENT_ORDER.md`。

---

## 4. 承認する

1. 作成者が「承認を依頼する」を押す（必須 Checklist 完了が条件）
2. **別の管理者**（`release.approve` 権限）が承認する
   - 作成者本人・申請者本人には承認ボタンが出ない
   - DB も `OPS_RELEASE_SELF_APPROVAL_FORBIDDEN` で拒否する

> Ops の承認は **ストア審査の承認ではない**。

---

## 5. ストアへ提出する（Ops の外）

1. App Store Connect / Google Play Console でビルドをアップロードする
2. 審査へ提出する
3. Ops の `/releases/:id` で状態を「提出記録済み」へ進める

> ここでの操作はストアへ何も送信しない。
> 画面にも「手動で記録した値」と表示される。

詳細は `../release/STORE_SUBMISSION_RUNBOOK.md`。

---

## 6. ストア公開確認を記録する

状態が「ストア承認（記録）」「配信中」「公開中」のいずれかになったら:

1. **実際のストアで対象 Version / Build を取得できることを確認する**
2. `/releases/:id` の「ストア公開確認」で確認入力 **`ストア確認`** を入れる
3. 「ストアで取得できることを確認した」を押す

画面に固定表示される文言:

```text
この操作はストアへ公開しません。
実際のストアで対象Version／Buildを取得可能であることを確認した記録です。
```

**ストア公開確認が済んでいないと、配信中・公開中へは進めない。**

---

## 7. 更新ポリシー

### 7.1 任意更新（recommended）

1. `/releases/policies/new` で種別「任意更新」を選ぶ
2. 推奨 Build Number と文面を入れる
3. 承認 → 有効化

アプリでは閉じられるバナーが出る。**アプリ機能は止まらない。**

### 7.2 必須更新（required）

必要なもの（すべて必須）:

```text
対象 Release が store_approved または live
ストア公開確認が済んでいる
最低 Build Number が設定されている
適用開始日時が設定されている
猶予期限（Grace）が設定されている
作成者とは別の release.approve 権限者による承認
AAL2
確認入力「必須更新」
```

猶予は原則 24 時間以上。24 時間未満にできるのは、
固定理由（`critical_security` / `data_corruption` /
`authentication_failure` / `store_policy`）を選び、
**owner が承認した場合だけ**。

流れ:

```text
作成（下書き）
→ ストア公開確認
→ 承認を依頼
→ 別管理者が承認
→ 「必須更新」と入力して有効化
```

詳細は `OPS_REQUIRED_UPDATE_RUNBOOK.md`。

### 7.3 解除

確認入力 **`解除`** を入れて「解除する」を押す。
公開情報（Snapshot）がすぐ作り直される。

---

## 8. アプリ側の挙動

| 状況 | 表示 |
| --- | --- |
| 取得成功 + 条件を満たす | 任意更新バナー / 必須更新画面 |
| 取得失敗 + Cache 6 時間以内 | 必須更新を継続 |
| 取得失敗 + Cache 6〜24 時間 | **必須更新を任意更新へ降格** |
| 取得失敗 + Cache 24 時間超 | **ポリシー無しとして通常表示（Fail-open）** |
| Build Number を取得できない | **強制更新しない** |
| Platform が一致しない | 適用しない |

**古い Cache で利用者を永久に締め出さない。**

必須更新中でも次は開ける:

```text
サービス状況 / FAQ / お問い合わせ / 利用規約 /
プライバシーポリシー / 特商法 / アカウント削除案内
```

ストアを開く URL は **アプリの固定設定**（`lib/config/store_links.dart`）
から解決する。DB / Snapshot からは受け取らない。WebView は使わない。
URL 未設定・起動失敗でも強制ロックせず、FAQ・問い合わせを残す。

---

## 9. 新機能（What's New）

- 設定 →「新機能・更新履歴」で開ける
- 新しい Version の初回起動時に 1 回だけ案内する
- 表示するのは公開 Release Notes だけ
- Remote 取得に失敗しても起動を妨げない

---

## 10. 告知・障害の連携

**自動実行しない。** 用意してあるのは固定リンクだけ:

- 「通知センターでリリース告知を作成」→ `/notifications/new`
- 「障害情報を作成」→ `/incidents/new`

通知は既存の dryRun → 自分へのテスト送信 → 二段階確認を必ず通す。
遷移先は `/whats-new` などの固定 Route のみで、任意 URL は指定できない。

---

## 11. やらないこと

- Ops の記録をストアの状態そのものとして扱う
- App Store Connect / Google Play / Codemagic の API を呼ぶ
- 自動ビルド・自動提出・自動段階配信
- Secret・証明書・Private Key・Provisioning Profile を Ops / DB に入れる
- 実行していない確認を「確認済み」にする
- 自分が作成したリリース・ポリシーを自分で承認する
- Store URL を DB / Snapshot から配る
- バージョン文字列の辞書順比較で更新を判定する
- 古い Cache のまま利用者をロックし続ける

---

## 12. 未実施（コードでは完了扱いにできない）

- Supabase 本番への 0037 適用
- `get-public-release-policy` の本番デプロイ
- App Store Connect の App 登録と App Store ID の採番
  （未採番のため iOS のストア導線は非表示）
- Google Play Console のトラック設定
- ストアへの実提出・審査・段階配信
- 実端末での必須更新・任意更新の表示確認
- 自動テストの実行
