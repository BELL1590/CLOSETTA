# CLOSETTA v1 メールOTP認証 設定チェックリスト（Phase PROD-5）

対象: CLOSETTA / クローゼッタ v1
用途: メール＋パスワード認証を廃止し、SNSログイン＋メール6桁OTPへ統一した後の
Supabase Dashboard / SMTP 設定。コード側は接続済み（`signInWithOtp` / `verifyOTP`）。

メールアドレス全文・OTPコード・user_id・JWT はログ・監査に記録しない。

---

## 1. 最終構成（実装済み）

- **Android**: Googleで続ける ／ メールで続ける
- **iOS**: Appleで続ける ／ Googleで続ける ／ メールで続ける
- **メール**: アドレス入力 → 6桁コード送信 → コード入力 → ログイン/新規登録
- パスワード認証・新規登録タブ・パスワード再設定・マジックリンクは廃止

## 2. Supabase Dashboard（ユーザー作業）

### 2.1 Email Provider
- [ ] Authentication → Providers → **Email** を有効化
- [ ] 「Confirm email」を有効（OTP 検証で確認が完了する）
- [ ] Secure email change 等は既定のまま

### 2.2 OTP を主導線にする（重要）
リンクではなく **コード** を主導線にする。Authentication → Email Templates →
**Magic Link**（signInWithOtp が使うテンプレート）の本文を以下に置換する。

```
件名:
CLOSETTA 認証コード

本文:
CLOSETTAへのログイン認証コードは以下です。

{{ .Token }}

このコードには有効期限があります。
心当たりがない場合は、このメールを破棄してください。
```

- [ ] `{{ .Token }}` を主導線にする（`{{ .ConfirmationURL }}` を主導線にしない）

### 2.3 OTP 有効期限 / Rate Limit
- [ ] Authentication → Providers → Email → **Email OTP Expiration**（既定 3600 秒等）を確認
- [ ] Rate Limits（メール送信）の値を確認し、アプリの再送UI（**60秒クールダウン**）と整合
- [ ] アプリの再送は 60 秒。Supabase 側の連投制限とぶつからないこと

### 2.4 Custom SMTP = Resend（本番必須）
Supabase 標準 SMTP は検証用（1時間あたり数通の低レート・本番不可）。
本番は **Resend** を Custom SMTP として設定する。API キー・DNS 値は Git にコミットしない。

送信ドメインは **`closetta.net`**（お名前.com 管理・DNS も お名前.com）。
アプリの Bundle ID は `jp.closetta.app`（アプリIDとメール送信ドメインは別物でよい）。

#### (A) Resend 側：ドメイン認証
- [ ] Resend アカウント作成（resend.com）
- [ ] Domains → **Add Domain** で `closetta.net` を追加
- [ ] 表示された DNS レコードを **お名前.com の「DNSレコード設定」** に登録
      （ホスト名は `.closetta.net` を除いたサブドメイン部分のみ・値は Resend から全文コピー）:
  - [ ] **DKIM**：`TXT` / ホスト名 `resend._domainkey` / VALUE `p=MIGfMA…QIDAQAB`
  - [ ] **MX**：`MX` / ホスト名 `send` / VALUE `feedback-smtp.…amazonses.com` / 優先 `10`
  - [ ] **SPF**：`TXT` / ホスト名 `send` / VALUE `v=spf1 include:amazonses.com ~all`
  - [ ] **DMARC**（任意だが推奨）：`TXT` / ホスト名 `_dmarc` / VALUE `v=DMARC1; p=none;`
- [ ] お名前.com のネームサーバーが お名前.com（`01〜04.dnsv.jp`）であること（別NSなら反映されない）
- [ ] Resend の Domains 画面で **Verified**（緑）になるまで待つ（DNS 反映に最大数時間）

#### (B) Resend 側：API キー
- [ ] API Keys → **Create API Key**（権限 Sending access で十分）
- [ ] 生成された `re_xxxxxxxx` を控える（**Git にコミットしない**・Supabase 側にのみ貼る）

#### (C) Supabase 側：SMTP 設定
Project Settings → Authentication → **SMTP Settings** → Enable Custom SMTP:
- [ ] **Host**: `smtp.resend.com`
- [ ] **Port**: `465`（SSL）。ブロックされる場合は `587`（STARTTLS）
- [ ] **Username**: `resend`（固定文字列）
- [ ] **Password**: Resend の API キー `re_xxxxxxxx`
- [ ] **Sender email**: `no-reply@closetta.net`（`@` の後ろは認証済みドメイン `closetta.net`。`send.` は付けない）
- [ ] **Sender name**: `CLOSETTA`
- [ ] 保存後、2.2 の OTP テンプレートで自分宛にテスト送信 → 受信・迷惑メール判定を確認

#### (D) レート整合
- [ ] Supabase の Auth Rate Limits（Emails per hour 等）を Resend の送信上限内に収める
- [ ] アプリの再送は 60 秒クールダウン。Resend / Supabase の連投制限とぶつからないこと
- [ ] 標準 SMTP のままリリースしない（Custom SMTP 有効を必ず確認）

> メモ: 送信ドメインが未確定の間は、Resend の共有ドメイン
> `onboarding@resend.dev` で疎通テストのみ可能（本番の送信元には使わない）。

## 3. 既存メールユーザー移行の確認（リリース前必須）

既存のメール＋パスワードユーザーは**削除しない**。同じメールへ OTP を送り、
ログイン後に次がすべて**同一**であることを確認する（別 user.id が生成されたら
リリース停止）。

- [ ] Supabase `user.id` が同じ
- [ ] `public.users`（プロフィール）が同じ
- [ ] `wardrobe_items` / `wear_logs` / `purchase_memos` が同じ
- [ ] `subscriptions` が同じ
- [ ] RevenueCat App User ID（= user.id）が同じ
- [ ] `device_push_tokens`（Push）が同じ user に紐づく
- [ ] メール一致だけで Google / Apple と自動統合されていない

## 4. セキュリティ / Analytics（実装済み）

- OTP・メール全文・user_id・JWT・Session token はログに出さない
- 登録済み/未登録をユーザーへ漏らさない（送信の成否文言を分けない）
- 追加イベント: `email_otp_started` / `_sent` / `_send_failed` /
  `_verify_started` / `_verified` / `_verify_failed` / `_resent`
  （いずれもメール・OTP を properties に載せない）

## 5. 実機確認

### Android A059
- [ ] Googleログイン / メールOTP新規登録 / メールOTP既存ログイン
- [ ] 誤コード → 「認証コードが正しくありません」
- [ ] 期限切れ → 「認証コードの有効期限が切れています」
- [ ] 再送（60秒クールダウン）→ 新しいコードで成功
- [ ] ログアウト → 再ログイン → クローゼット維持

### iOS TestFlight
- [ ] Appleログイン / Googleログイン / メールOTP新規・既存
- [ ] メールアプリ切替 → 復帰でクールダウン残り時間が正しい
- [ ] コード貼り付け（自動入力候補）で入力できる
- [ ] ログアウト → 再ログイン
