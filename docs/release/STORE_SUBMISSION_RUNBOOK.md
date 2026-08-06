# ストア提出 Runbook（OPS-7）

作成: Phase OPS-7

> **この手順は CLOSETTA Ops の外で行う。**
> **App Store Connect API / Google Play Developer API / Codemagic API は
> 連携していない。** Ops は結果を記録するだけ。
> **証明書・Private Key・Provisioning Profile・ストアの認証情報を
> Ops や DB に入れない。**
> **実提出・審査・公開は未実施。**

---

## 0. 前提

- Ops の Release が「承認済み」になっている
- 必須 Checklist が完了している（免除がある場合は理由が記録されている）
- 署名まわりの設定はローカル／CI 側にある（Ops には無い）

---

## 1. iOS（App Store Connect）

### 1.1 準備

1. App Store Connect で App が登録されていること
   - **未登録の場合は App Store ID が採番されない**
   - `lib/config/store_links.dart` の `appStoreId` が空のままだと、
     アプリの更新画面はストア導線を出さず、
     「ストアアプリから CLOSETTA を検索してください」と案内する
2. Bundle ID が `jp.closetta.app` であること
3. 証明書・Provisioning Profile が有効であること
   （**値は Ops に記録しない**）

### 1.2 ビルドとアップロード

1. `flutter build ipa` またはCI でビルドする
2. Transporter / Xcode Organizer でアップロードする
3. TestFlight で処理完了を待つ

### 1.3 提出

1. App Store Connect でビルドを選ぶ
2. 「App Store 情報」「年齢区分」「審査メモ」を確認する
3. 審査へ提出する
4. **Ops の `/releases/:id` で状態を「提出記録済み」にする**

### 1.4 審査結果

| ストアの状態 | Ops の記録 |
| --- | --- |
| 審査中 | 審査中（記録） |
| 承認 | ストア承認（記録） |
| リジェクト | リジェクト（記録） |

---

## 2. Android（Google Play Console）

### 2.1 準備

1. applicationId が `jp.closetta.app` であること
2. アップロード鍵・Play App Signing が設定されていること
   （**値は Ops に記録しない**）

### 2.2 ビルドとアップロード

1. `flutter build appbundle` またはCI でビルドする
2. 内部テスト → クローズドテスト → 製品版の順にトラックを進める

### 2.3 提出

1. リリースノートを入力する
2. 審査へ提出する
3. **Ops の `/releases/:id` で状態を「提出記録済み」にする**

---

## 3. ストア公開確認（重要）

ストアで「公開」になったら、**実際に取得できるか自分で確認する**。

1. 端末のストアアプリで CLOSETTA を検索する
2. 表示されている Version / Build が対象と一致することを確認する
3. Ops の `/releases/:id` の「ストア公開確認」で
   確認入力 `ストア確認` を入れて記録する

画面に固定表示される文言:

```text
この操作はストアへ公開しません。
実際のストアで対象Version／Buildを取得可能であることを確認した記録です。
```

**この記録が無いと、必須更新ポリシーは有効化できない。**

---

## 4. 段階配信

1. ストア側で段階配信の割合を上げる
2. Ops で「配信中（記録）」→「公開中（記録）」と記録する
3. 問題があれば ストア側で配信を停止し、
   Ops でも「配信停止」を記録する

**Ops から段階配信を操作することはできない。**

---

## 5. やらないこと

- Ops からストアへ提出・公開・停止を行おうとする
- 証明書 / Private Key / Provisioning Profile / API Key を
  Ops や DB に貼る
- ストアで確認していない状態を Ops に記録する
- ストア公開確認をせずに必須更新を有効化する

---

## 6. 未実施

App Store Connect の App 登録と App Store ID の採番、
Google Play Console のトラック設定、ストアへの実提出・審査・段階配信は
いずれも未実施。
