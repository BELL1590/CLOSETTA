# 認証 Deep Link 設定（メール確認リンクの戻り先）

メールサインアップ後の確認リンクを踏むと `localhost:3000` に飛ぶ問題への対処。
アプリ側は `emailRedirectTo` / `redirectTo` に Deep Link を指定済み（`Env.authRedirectUrl`）。
残りは **Supabase Dashboard** と **各プラットフォームの Deep Link 登録** が必要。

- スキーム: `closetta`
- ホスト: `auth-callback`
- URL: `closetta://auth-callback`（`Env.authRedirectUrl` の既定値）

`.env` / `--dart-define=AUTH_REDIRECT_URL=...` で上書き可能。

---

## 1. Supabase Dashboard の設定（必須）

Authentication → **URL Configuration**

- **Site URL**: `closetta://auth-callback`
- **Redirect URLs**（許可リストに追加）: `closetta://auth-callback`

> Site URL が `http://localhost:3000` のままだと、`emailRedirectTo` を送っても
> 許可リスト外の URL は Site URL にフォールバックされ、localhost に戻ってしまう。
> 必ず上記2箇所を設定すること。

---

## 2. Android：Deep Link intent-filter（**適用済み・Phase 5.31.1**）

`android/` はリポジトリ管理になり、`android/app/src/main/AndroidManifest.xml`
に以下の intent-filter を**追加済み**（applicationId は `jp.closetta.app`・
`docs/android_app_id.md` 参照）。参考として残す：

```xml
<intent-filter android:autoVerify="false">
    <action android:name="android.intent.action.VIEW" />
    <category android:name="android.intent.category.DEFAULT" />
    <category android:name="android.intent.category.BROWSABLE" />
    <!-- closetta://auth-callback -->
    <data android:scheme="closetta" android:host="auth-callback" />
</intent-filter>
```

既存の `<intent-filter>`（LAUNCHER）はそのまま残し、これを**追加**する。

---

## 3. iOS：URL Scheme（ios/ 生成後に追記）

`ios/Runner/Info.plist` に以下を追加する（Google/Apple ログインと併存可）。

```xml
<key>CFBundleURLTypes</key>
<array>
    <dict>
        <key>CFBundleTypeRole</key>
        <string>Editor</string>
        <key>CFBundleURLSchemes</key>
        <array>
            <string>closetta</string>
        </array>
    </dict>
</array>
```

---

## 4. 戻り時のセッション処理（コード変更不要）

`supabase_flutter` (^2.5.6) は `Supabase.initialize()` 実行時に
`app_links` 経由で Deep Link を購読し、`closetta://auth-callback?code=...`
で戻った際に **自動で PKCE code 交換** を行いセッションを確立する
（`SupabaseClientProvider.initialize()` で初期化済み）。

セッション確立は `auth.onAuthStateChange` に流れ、既存の
`AuthRepository.authStateChanges()` → ルーターの refresh が反応して
自動的に画面遷移する。**アプリ側の追加実装は不要。**

---

## 5. 動作確認手順

1. Dashboard の Site URL / Redirect URLs を `closetta://auth-callback` に設定
2. `flutter create .` で `android/`・`ios/` を生成し、上記 2・3 を追記
3. 実機/エミュレータでメールサインアップ
4. 受信メールの確認リンクをタップ → ブラウザではなく **CLOSETTA が起動**し、
   ログイン済み状態でホームに入れれば成功
