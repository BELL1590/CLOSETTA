# Runbook: 管理者を招待する（OPS-8）

> **招待メールの実送信は本番未確認。**
> Supabase Auth の SMTP 設定が済むまで、この手順は検証できない。

---

## 前提

- 実行者は `owner`（`admin.manage` を持つのは owner だけ）
- **AAL2**（TOTP を通したセッション）でログインしている
- 招待する相手の Role が決まっている

---

## 手順

1. `/settings/admins/invitations` を開く
2. メールアドレス・表示名（40 文字まで）・Role を入力する
3. 「招待を送信する」を押す
4. 画面に `ADM-INV-…` と Masked Email（`a***@e***.com`）が出る
5. 一覧の状態が `招待済み` になっていることを確認する

---

## 制約

- **オーナーとして直接は招待できない。**
  選択肢に owner は出ない。DB の CHECK と Edge Function の allowlist の
  両方で拒否される。owner にするときは、通常 Role で招待したあと
  二者承認で昇格する
- 表示名にメールアドレスは入れられない（`@` を含む値を弾く）
- 同じ宛先の未完了の招待は 1 件だけ。二重に作ろうとすると
  `OPS_ADMIN_INVITE_DUPLICATE` になる

---

## 再送

- **15 分に 1 回・最大 5 回**まで
- 対象の状態は `招待済み` / `失敗` / `期限切れ`
- **受諾済み（accepted）は再送できない**
- 上限や間隔に引っかかると `OPS_ADMIN_INVITE_RATE_LIMITED`

再送のとき、宛先はサーバー側で
「Auth に登録済みのメールアドレスをハッシュ化して突き合わせる」
方法で解決する。**Full Email は DB に持っていない。**

---

## 取消

1. 対象の行で「取消」を押す
2. 確認欄に **`招待取消`** と入力する
3. 「招待を取消する」を押す

取消でやること:

- 招待を `cancelled` にする
- 既に管理者行が作られていれば `is_active = false` にする
- ログイン禁止（Auth Ban）を試みる

**Auth のアカウントは削除しない。**
ログイン禁止に失敗しても、招待の取消と管理者の無効化は有効なまま。

**受諾済み（accepted）は取消できない。**
受諾後に止めたい場合は `OPS_ADMIN_DISABLE_RUNBOOK.md` の無効化を使う。

---

## うまくいかないとき

| 表示 | 意味 | 対応 |
| --- | --- | --- |
| `OPS_ADMIN_INVITE_DUPLICATE` | 未完了の招待か既存の管理者がある | 一覧を確認する |
| `OPS_ADMIN_INVITE_RATE_LIMITED` | 15 分以内の再送、または 5 回超 | 時間をおく |
| `OPS_ADMIN_INVALID_ROLE` | owner を直接招待しようとした | 通常 Role で招待する |
| `OPS_ADMIN_INVITE_FAILED` | 送信に失敗（SMTP 未設定など） | 外部設定を確認する |
| `OPS_ADMIN_FORBIDDEN` | 権限不足 / AAL2 未達 | MFA を通す。owner に依頼する |

---

## 記録されること

- Invitation の `public_id`
- Masked Email
- 要求した Role
- 送信回数・最終送信日時・失敗コード（短いコードのみ）

**記録されないこと**: メールアドレス全文 / 招待 URL / Token /
Auth のユーザーオブジェクト / Provider 応答全文。
