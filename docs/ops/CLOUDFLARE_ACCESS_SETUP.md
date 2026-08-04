# Cloudflare Access 導入手順（CLOSETTA Ops）

作成: Phase OPS-1
状態: **未実施 / 未確認**（この文書は手順のみ。実設定は外部作業）

このファイルに **Secret・Token・Client Secret・実メールアドレス・
Team Domain の実値を書かないこと。**

---

## 1. 目的

CLOSETTA Ops は運用者専用の管理画面であり、インターネットへ素で公開しない。
Supabase Auth に到達する前段で Cloudflare Access による認証を必須にし、
多層防御にする。

```text
[ブラウザ]
  → Cloudflare Access（IdP 認証・管理者メール限定）   ← 第1層
  → CLOSETTA Ops（静的配信）
  → Supabase Auth（メール + パスワード / OTP）        ← 第2層
  → Supabase TOTP MFA → AAL2                          ← 第3層
  → admin_users / RBAC（サーバー側判定）              ← 第4層
```

Cloudflare Access が突破されても、第2〜4層は独立して有効である
（逆に、Cloudflare Access だけで管理者判定を行わない）。

---

## 2. 前提（未確定）

| 項目 | 想定値 | 状態 |
| --- | --- | --- |
| Ops ドメイン | `ops.closetta.net` | **未確定** |
| DNS（`closetta.net`）の Cloudflare 管理 | 必要 | **未確認** |
| ホスティング先 | 未定（Cloudflare Pages 等） | **未確定** |
| Cloudflare Zero Trust プラン | Free で可 | **未確認** |

ドメイン・DNS が未確定のため、本手順は実行できていない。
確定するまで「未確認」として扱い、完了扱いにしない。

---

## 3. 設定手順

### 3.1 Zero Trust の準備

1. Cloudflare ダッシュボード → **Zero Trust** を開く。
2. Team domain（`<team>.cloudflareaccess.com`）を決める。
   - 実値はこの文書に書かない。
3. **Settings → Authentication** で IdP を追加する。
   - 推奨: Google Workspace / GitHub / One-time PIN のいずれか。
   - One-time PIN のみの場合、実質メール到達性が唯一の要素になるため、
     Supabase 側の TOTP MFA が必須である（本実装では強制済み）。

### 3.2 Access Application の作成

**Access → Applications → Add an application → Self-hosted**

| 項目 | 値 |
| --- | --- |
| Application name | `CLOSETTA Ops` |
| Session Duration | **24 時間以内**（推奨 8 時間） |
| Application domain | `ops.closetta.net`（path なし＝全体を保護） |
| Identity providers | 3.1 で追加したもののみ |
| Instant Auth | 任意 |

`/login` だけでなく **アプリ全体**を保護対象にする
（静的アセットも含めて未認証で配らない）。

### 3.3 Allow Policy

**Policies → Add a policy**

| 項目 | 値 |
| --- | --- |
| Policy name | `closetta-ops-admins` |
| Action | **Allow** |
| Rule type | Include → **Emails**（個別に列挙）または Emails ending in（自社ドメイン） |
| 追加要件 | Require → 3.1 の IdP |

- 管理者メールは **個別列挙**を基本にする。ドメイン一致は退職者が残りやすい。
- 実メールアドレスはこの文書に書かず、Cloudflare 側でのみ管理する。
- `admin_users` に行がある人だけを列挙し、**両方を同時に更新する運用**にする。
  （どちらか片方だけ消しても実害はないが、棚卸しが困難になる）

### 3.4 Deny Policy（推奨）

`Action: Block` で「Everyone」を最下位に置き、明示 Allow 以外を拒否する。

---

## 4. MFA 方針

| 層 | MFA |
| --- | --- |
| Cloudflare Access | IdP 側の MFA（Google Workspace の 2 段階認証など）を推奨 |
| Supabase | **TOTP を必須**。`has_admin_permission()` が `aal2` を要求するため、未登録では何も操作できない |

Supabase 側の MFA はコードで強制済みであり、外部設定に依存しない。
Cloudflare 側の MFA は IdP 依存のため **未確認**。

---

## 5. Break-glass アカウント

全管理者が MFA デバイスを失うと Ops へ入れなくなる。以下を用意する。

1. Cloudflare Access の Allow Policy に、通常運用では使わない
   Break-glass 用メールを 1 件だけ含める。
2. そのアカウントの認証情報は**オフラインで保管**し、Git・チャット・
   パスワードマネージャの共有領域へ置かない。
3. Supabase 側の TOTP factor は、必ず **2 台以上の端末**に登録する
   （Supabase はリカバリコードを発行しない）。
4. 最終手段として、Supabase プロジェクト所有者が Dashboard / Admin API で
   対象ユーザーの MFA factor を削除できる。この操作は監査対象とし、
   実施後に `admin_audit_logs` へ手動で記録する。
5. Break-glass 使用時は必ず事後に Slack / Issue で共有する。

---

## 6. ローカル開発との差

| | ローカル | 本番 |
| --- | --- | --- |
| Cloudflare Access | **省略可**（`http://localhost:5173`） | **必須** |
| Supabase Auth | 必須 | 必須 |
| TOTP / AAL2 | **必須**（コードで強制） | 必須 |
| 使う Supabase Project | 開発用 | 本番 |

ローカルで Cloudflare Access を省略できるのは、到達経路が localhost に
限られるためである。**Staging 以降では省略しない。**

---

## 7. 確認項目（実施後にチェックする）

- [ ] 未認証のブラウザで `ops.closetta.net` を開くと Cloudflare の認証画面になる
- [ ] Allow Policy に無いメールでログインすると拒否される
- [ ] Access を通過しても、`admin_users` に無いユーザーは `/unauthorized` になる
- [ ] TOTP 未登録の管理者は `/mfa` から先へ進めない
- [ ] AAL1 のまま `/dashboard` を直接開いても集計が表示されない
- [ ] Session Duration 経過後に再認証が要求される
- [ ] Break-glass アカウントで復旧できる

**現時点ではいずれも未確認。**

---

## 8. 書いてはいけないもの

```text
Cloudflare API Token
Team domain の実値
IdP の Client ID / Client Secret
管理者の実メールアドレス
Break-glass アカウントの認証情報
Supabase service_role key
```
