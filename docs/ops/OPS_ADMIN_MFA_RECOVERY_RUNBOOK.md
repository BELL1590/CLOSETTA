# Runbook: 管理者の MFA を復旧する（OPS-8）

> **MFA Factor を `auth.mfa_factors` から直接 DELETE しない。**
> サーバー専用の Auth Admin API（Edge Function）だけが削除する。
>
> **実 MFA 復旧は本番未確認。**

---

## いつ使うか

- 管理者が MFA（TOTP）の端末を失った
- アカウント侵害の疑いで MFA を作り直したい

---

## 大前提

**MFA を削除しただけでは、管理機能は使えるようにならない。**
復旧は「無効化 → MFA 削除 → 対象が再登録 → 別の管理者が再有効化」で
1 セット。途中で止めない。

---

## 手順

### 1. まず対象を無効化する

`OPS_ADMIN_DISABLE_RUNBOOK.md` に従い、理由 `MFA を紛失` で無効化する。

理由: MFA が無い状態のアカウントを有効なまま放置しない。

### 2. MFA 復旧を申請する

1. `/settings/admins/:adminId` の「MFA を復旧する」
2. 理由を選ぶ（`MFA を紛失` / `アカウント侵害の疑い` /
   `セキュリティインシデント` / `緊急手動対応`）
3. 確認欄に **`MFA復旧`** と入力する
4. 「MFA 復旧を申請する」を押す

この時点では **Factor は削除されない**。申請が作られるだけ。

### 3. 別の管理者が承認する

**申請者本人は承認できない。**
承認ボタンは、申請者本人・対象本人の画面には出ない。
DB 側でも CHECK と RPC の両方で拒否する。

### 4. MFA を削除する

1. 承認済みになった詳細画面で、確認欄に **`MFA復旧`** と入力
2. 「MFA を削除する」を押す

Edge Function が `auth.admin.mfa.listFactors` →
`auth.admin.mfa.deleteFactor` を実行する。

画面に出るのは**削除できた件数だけ**。
Factor ID も秘密鍵も返らず、保存もされない。

この時点でも対象は **無効のまま**。

### 5. 対象が MFA を登録し直す

対象の方に、通常のログイン → MFA 登録をやり直してもらう。
（Ops の `/mfa` から TOTP を登録する）

### 6. 再有効化する（**再び二者承認**）

1. 「再有効化を申請する」
2. **申請者とは別の管理者**が承認する
3. 確認欄に **`再有効化`** と入力して実行

先にログイン禁止を解除し、成功したときだけ有効へ戻す。

---

## 制約

| 表示 | 意味 |
| --- | --- |
| `OPS_ADMIN_SELF_CHANGE_FORBIDDEN` | 自分自身の MFA 復旧はできない |
| `OPS_ADMIN_MFA_RESET_APPROVAL_REQUIRED` | 承認がまだ |
| `OPS_ADMIN_SELF_APPROVAL_FORBIDDEN` | 自分の申請は自分で承認できない |
| `OPS_ADMIN_MFA_FACTOR_NOT_FOUND` | 削除できる MFA が無かった |
| `OPS_ADMIN_FORBIDDEN` | 権限不足 / AAL2 未達 |

**自分が MFA を失った場合、自分で復旧することはできない。**
別のオーナーに依頼する。オーナーが 1 名しかいない状態でこれが起きると
詰むため、**オーナーは常に 2 名以上**にしておく
（`OPS_ADMIN_BOOTSTRAP_OWNER_RUNBOOK.md`）。

---

## 記録されること

- 申請の `public_id` / 種別 / 理由コード
- 承認した人（申請者と別人であること）
- **削除できた Factor の件数**
- 結果コード

**記録されないこと**: Factor ID / MFA Secret / QR / リカバリコード /
JWT / メールアドレス全文 / IP / User Agent。

---

## やらないこと

- `auth.mfa_factors` への直接 SQL（SELECT も含めて Ops からは行わない）
- `auth.sessions` の直接更新
- Auth User の削除
- MFA 削除だけで再有効化を省略すること
