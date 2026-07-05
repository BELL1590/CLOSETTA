# Android applicationId 統一（Phase 5.31.1）

Android の applicationId / namespace を **`jp.closetta.app`** に統一した
（iOS Bundle ID `jp.closetta.app` と同一。`bell199001` は一切含めない）。

## リポジトリ側の設定（適用済み）

| 箇所 | 値 |
|---|---|
| `android/app/build.gradle.kts` `applicationId` | `jp.closetta.app` |
| `android/app/build.gradle.kts` `namespace` | `jp.closetta.app` |
| `MainActivity` | `android/app/src/main/kotlin/jp/closetta/app/MainActivity.kt`（`package jp.closetta.app`） |
| `AndroidManifest.xml` `android:label` | `CLOSETTA` |
| `AndroidManifest.xml` | `INTERNET` 権限＋Deep Link `closetta://auth-callback` 追加済み |

> `android/` はこのコミットからリポジトリ管理。ローカルに旧 package
> （`com.bell199001.*` 等）の `android/` が残っている場合は、リポジトリ版で
> 置き換えること（`git checkout -- android/` あるいは旧フォルダ削除→pull）。

## package 変更による影響（重要）

applicationId が変わると **Android では「別アプリ」扱い**になる。

1. **旧IDでインストール済みの実機**には上書きインストールされない。
   旧アプリをアンインストールしてから `flutter run` する
   （ローカルデータ・SharedPreferences のテーマカラーキャッシュ等は消える。
   サーバー側データは Supabase にあるため影響なし）。
2. **Google ログインが一時的に失敗する**（下記の OAuth Client 再登録まで）。
   `ApiException: 10`（DEVELOPER_ERROR）は package name / SHA-1 の不一致が原因。
3. 将来の **Google Play 登録**もこの applicationId で行う（後から変更不可）。
4. Supabase・メールログインは package 名に依存しないため影響なし。

## Google OAuth 側の手動作業（Google Cloud Console）

Google ログイン（Android）を動かすには、**Android OAuth Client** の登録が
新 package 名で必要：

```
Google Cloud Console → APIとサービス → 認証情報
→ OAuth クライアント ID を作成（または既存 Android Client を更新）
   種類: Android
   パッケージ名: jp.closetta.app      ← 旧 package のままだと動かない
   SHA-1: 開発機の debug keystore の SHA-1
```

SHA-1 の確認（開発機）:

```cmd
cd /d C:\dev\CLOSETTA\android
gradlew signingReport
```

または:

```cmd
keytool -list -v -alias androiddebugkey -keystore %USERPROFILE%\.android\debug.keystore -storepass android
```

注意:

- Flutter コードが使う `GOOGLE_SERVER_CLIENT_ID` は **Web Client ID** のまま
  （変更不要）。Android Client ID はコードに書かず、GCP 登録だけで効く。
- release 署名を作ったら、その SHA-1 も同じ Android Client に追加する。
- Supabase Dashboard → Authentication → Providers → Google の
  「Authorized Client IDs」に Android Client ID を追加している場合は確認する。

## 確認手順

1. 旧アプリをアンインストール → `flutter run -d <device>`
2. メールログイン / Google ログイン（OAuth 再登録後）
3. Home / クローゼット / 購入予定メモ / AIコーデ画面 / 天気カード
4. メール確認リンクで `closetta://auth-callback` からアプリが開く
