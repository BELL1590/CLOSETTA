# iOS クラウドビルド・TestFlight 配信準備（Phase 5.29）

CLOSETTA を Windows 開発環境からでも iPhone 実機で確認できるよう、
Codemagic を使った iOS / TestFlight 配信の準備。実課金・App Store 本申請は含まない。

## 現在の状態

- Apple Developer Program は登録済みだが **有効化メール待ち**
  （`Your Apple Developer Program membership is now active` が未着）。
- そのため App Store Connect でアプリ作成 / Bundle ID 登録 / API Key 作成 /
  TestFlight 配信は **まだ進められない**。
- リポジトリ側の準備（iOS プロジェクト生成・Bundle ID 統一・Info.plist・
  codemagic.yaml・docs）は**先行して完了**している。

## 採用 Bundle ID

```
jp.closetta.app
```

`bell199001` を含む ID は使わない。Android の applicationId / package name は変更しない。

- iOS `PRODUCT_BUNDLE_IDENTIFIER` = `jp.closetta.app`（RunnerTests は
  `jp.closetta.app.RunnerTests`）。`ios/Runner.xcodeproj/project.pbxproj` に設定済み。
- 表示名 `CFBundleDisplayName` = `CLOSETTA`（`ios/Runner/Info.plist`）。

## リポジトリ側で完了済みの内容

- `ios/`（Runner）を Flutter 3.44.4 で生成し、Bundle ID を統一。
- `ios/Runner/Info.plist`:
  - `CFBundleDisplayName` = `CLOSETTA`
  - `NSPhotoLibraryUsageDescription` / `NSCameraUsageDescription`（画像登録・撮影）
  - `CFBundleURLTypes` に Deep Link スキーム `closetta`（メール確認リンク
    `closetta://auth-callback` 用。`AUTH_DEEPLINK_SETUP.md` と対）
- `codemagic.yaml`（TestFlight ワークフロー雛形・Secrets 前提）
- ビルド生成物（`ios/Flutter/ephemeral/`・`Generated.xcconfig`・
  `flutter_export_environment.sh`・`GeneratedPluginRegistrant.*`）は
  `ios/.gitignore` で除外（ローカルパスを含むためコミットしない）。

> `NSPhotoLibraryAddUsageDescription` は写真ライブラリへの保存機能が無いため未追加。
> 共有カードの端末保存を実装したら追加する。

---

## Apple Developer Program が Active になった後の作業

### 1. Apple Developer で App ID 作成

```
Certificates, Identifiers & Profiles → Identifiers → App IDs → App → Explicit
  Description: CLOSETTA
  Bundle ID:   jp.closetta.app
  Capabilities: Sign in with Apple
```

将来候補（今回は使わない）: Push Notifications / Associated Domains / In-App Purchase

### 2. App Store Connect でアプリ作成

```
My Apps → + → New App
  Platform: iOS
  Name: CLOSETTA
  Primary Language: Japanese
  Bundle ID: jp.closetta.app
  SKU: closetta-ios-001
```

作成後に採番される **Apple ID（数値）** を `codemagic.yaml` の
`APP_STORE_APPLE_ID` に設定する。

### 3. App Store Connect API Key 作成（Codemagic → TestFlight 用）

```
App Store Connect → Users and Access → Integrations → App Store Connect API → Keys
  取得: Issuer ID / Key ID / .p8 key
```

- `.p8` は一度しかダウンロードできない。**リポジトリには絶対に置かない。**
- Codemagic の Integrations（App Store Connect）に登録し、
  `codemagic.yaml` の `integrations.app_store_connect` にその名前
  （雛形では `CLOSETTA_ASC_API_KEY`）を書く。

---

## Codemagic Secrets 一覧

Codemagic の Environment variables（Secure）に設定する。リポジトリには置かない。

グループ `appstore_credentials`:

```
APP_STORE_CONNECT_ISSUER_ID
APP_STORE_CONNECT_KEY_IDENTIFIER
APP_STORE_CONNECT_PRIVATE_KEY     # .p8 の中身
IOS_GOOGLE_CLIENT_ID              # Google「iOS」OAuth Client ID（必須）
IOS_GOOGLE_REVERSED_CLIENT_ID     # 上記の反転 URL Scheme（必須）
```

> Hotfix（iOS Googleログインクラッシュ対策）以降、上記2つと
> `GOOGLE_SERVER_CLIENT_ID` は**必須**。欠けているとビルドが
> 「Google OAuth environment variables are present」チェックで fail する
> （未設定のまま IPA を作ると実機で GIDSignIn がクラッシュするため）。
>
> これらは Codemagic の **`google_oauth`** グループにまとめ、iOS ワークフローの
> `environment.groups` に追加すること。`IOS_GOOGLE_CLIENT_ID` は Info.plist 注入に
> 加えて `--dart-define=IOS_GOOGLE_CLIENT_ID` で Dart 側にも渡す
> （`GoogleSignIn(clientId:)` に明示する。空だと iOS ネイティブが
> `NSInvalidArgumentException` でクラッシュするため）。
> ビルド後は Archive 内 `Runner.app/Info.plist` の GIDClientID / GIDServerClientID /
> URL scheme も検証する（`Archived Google Sign-In configuration validated`）。

グループ `supabase`（実機で本番挙動を確認する場合）:

```
SUPABASE_URL
SUPABASE_ANON_KEY
GOOGLE_SERVER_CLIENT_ID           # Web Client ID（未設定なら既定値を使用）
```

> `codemagic.yaml` の IPA ビルドは上記を `--dart-define` で注入する。
> 未設定だとモックモードで焼かれてしまうため、実機確認時は必ず設定する。

---

## Google iOS OAuth Client 作成手順（後で）

```
Google Cloud Console → 認証情報 → OAuth クライアント ID を作成 → iOS
  Bundle ID: jp.closetta.app
取得: iOS Client ID / REVERSED_CLIENT_ID
```

反映方法（Codemagic 注入・一本化）:

`IOS_GOOGLE_CLIENT_ID` / `IOS_GOOGLE_REVERSED_CLIENT_ID` /
`GOOGLE_SERVER_CLIENT_ID` を Codemagic の Secret に設定すると、
`codemagic.yaml` のビルド前スクリプトが Info.plist へ確実に注入・検証する。

```text
GIDClientID        ← IOS_GOOGLE_CLIENT_ID（iOS Client ID）
GIDServerClientID  ← GOOGLE_SERVER_CLIENT_ID（Web Client ID）
CFBundleURLTypes:1 ← IOS_GOOGLE_REVERSED_CLIENT_ID（com.googleusercontent.apps....）
```

注入後に形式検証も行う（*.apps.googleusercontent.com / 反転scheme /
iOS≠Web / closetta ディープリンク維持）。3変数のいずれかが欠けると
ビルドは fail-fast する。

> Info.plist に Client ID の実値はコミットしない（CI 注入のみ）。
> GIDClientID 無しの IPA は「Googleで続ける」押下時にネイティブ
> （GIDSignIn）が NSException でクラッシュするため、この注入は必須。

---

## Supabase Provider 確認項目（Active 後）

### Apple Provider（Authentication → Providers → Apple）

```
Team ID / Key ID / Private Key / Service ID / Bundle ID(App ID) / Redirect URL
```

### Google Provider（Authentication → Providers → Google）

```
Web Client ID / Secret / Android Client ID / iOS Client ID
Bundle ID: jp.closetta.app
```

- Flutter 側の Google ログインが **Android で壊れていないこと**を必ず確認する
  （iOS Client 追加は Android に影響しない）。

### URL Configuration（メール確認 Deep Link）

```
Site URL / Redirect URLs: closetta://auth-callback
```

（`docs/AUTH_DEEPLINK_SETUP.md` 参照）

---

## Sign in with Apple の iOS 設定（Phase 5.38 で実装済み）

リポジトリ側は完了:

- `ios/Runner/Runner.entitlements`（`com.apple.developer.applesignin` = `Default`）
- pbxproj の Debug/Profile/Release に `CODE_SIGN_ENTITLEMENTS = Runner/Runner.entitlements;`
- Codemagic に entitlement 検証ステップ（`Sign in with Apple entitlement validated`）
- Apple ボタンは **iOS / macOS のみ表示**、Android は Google のみ
- nonce: Apple へ SHA-256 / Supabase へ raw（`signInWithIdToken(provider: apple)`）
- 氏名は初回のみ user metadata（full_name/given_name/family_name）へ保存
  （既存 full_name は上書きしない・保存失敗でもログイン成功扱い）

ユーザー側で必要な作業（Active 後）:

1. Apple Developer → Identifiers → `jp.closetta.app` → Capabilities →
   **Sign in with Apple を有効化**（Primary App ID / Notification Endpoint 空欄）
2. Provisioning Profile を再生成（Codemagic の `fetch-signing-files` は
   `--create` 付きのため、古い Profile が entitlement を含まない場合は
   Apple Developer 側で無効化してから再ビルドすると確実）
3. Supabase Dashboard → Authentication → Providers → **Apple を Enable** し、
   Client IDs に `jp.closetta.app` を登録（Team ID ではなく Bundle ID）。
   UI が Secret 必須の場合は Sign in with Apple Key（.p8）から Client Secret を
   生成して Supabase にのみ設定する。**.p8 はリポジトリ・Codemagic・アプリに置かない。**

> `Provisioning profile doesn't include the com.apple.developer.applesignin
> entitlement` が出た場合は、App ID の capability 有効化 → Profile 再生成 →
> 再ビルドの順で解消する（コード追加だけでは直らない）。

---

## TestFlight 配信手順（Active 後）

1. Apple Developer で App ID（`jp.closetta.app` + Sign in with Apple）を作成
2. App Store Connect で New App を作成し、Apple ID を `codemagic.yaml` に反映
3. App Store Connect API Key を作成し Codemagic に登録
4. Codemagic の Secrets（上記グループ）を設定
5. `codemagic.yaml` の `ios-testflight` ワークフローを実行
   （pub get → analyze → test → 署名 → `flutter build ipa` → TestFlight アップロード）
6. App Store Connect → TestFlight でビルドを内部テスターに配布
7. iPhone に TestFlight アプリを入れてインストール

---

## iPhone 実機確認チェックリスト

### 起動・認証
- [ ] アプリ起動 / Splash・Loading 表示
- [ ] メールログイン / Google ログイン / Apple ログイン
- [ ] ログアウト → Auth 画面へ戻る

### Onboarding
- [ ] 新規ユーザーで Onboarding に入る
- [ ] 地域を手動選択（現在地取得は未実装扱いでOK）
- [ ] 完了後 Home へ遷移

### Home
- [ ] 天気カード / AIクレジットチップ / テーマカラー反映 / BottomNav 崩れなし

### Closet
- [ ] 登録 / 画像選択 / 表示 / 編集 / 削除 / 複数選択・一括削除 / Free 30件制限

### Purchase Memo
- [ ] 登録 / 画像選択 / 編集 / ステータス変更 / 削除 / 一括削除 / Free 20件制限

### Settings
- [ ] テーマカラー変更 / 地域変更 / ログアウト / アカウント削除2段階確認

### 退会
- [ ] **本番アカウントでは実行しない**（捨てユーザーのみ）
- [ ] 削除後ログイン画面へ戻る
- [ ] Supabase の auth.users / public.users / Storage が削除される

---

## トラブルシュート

- **「Apple Account が iTunes Connect 用に設定されていません」**:
  Apple Developer Program がまだ Active でない。有効化メール待ち。
- **メール確認後 localhost:3000 に飛ぶ**: Supabase の Site URL / Redirect URLs を
  `closetta://auth-callback` にする（`AUTH_DEEPLINK_SETUP.md`）。
- **Google ログインが iOS で失敗**: iOS OAuth Client 未作成 / REVERSED_CLIENT_ID
  未反映。上記手順で Info.plist に URLType を追加。
- **Apple ログインが失敗**: App ID の Sign in with Apple 未有効化 /
  entitlements 未設定 / Supabase Apple Provider 未設定。
- **ビルドがモックデータで起動**: `--dart-define` の SUPABASE_URL/ANON_KEY 未設定。
  Codemagic の `supabase` グループを設定する。

---

## Known Issues / このPhaseでやらないこと

- App Store 本申請 / 審査対応 / 課金（Apple IAP・Google Play Billing）/ Push 通知
- GPS 現在地取得（`use_current_location` は将来用・UIは出さない）
- Apple Developer Program 未 Active 状態での App Store Connect 作業
- 秘密鍵・`.p8`・client secret のコミット（厳禁）
- Android のクラウドビルドワークフロー（本 Phase は iOS 配信準備が対象）
