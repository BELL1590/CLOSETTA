# CLOSETTA リリース管理 テスト計画（OPS-7）

作成: Phase OPS-7

> **このフェーズでは自動テストを実行していない。**
> テストコードは追加・更新済み。実行は `flutter test` / `npm test` を
> 別途走らせること。
> **Supabase 本番適用・Edge Deploy・Store API 連携・実端末更新確認は未実施。**

---

## 1. 実行したもの

```bash
dart format .
flutter analyze                 # No issues found
cd ops && npm run typecheck     # 成功
cd ops && npm run lint          # 成功
cd ops && npm run build         # 成功
```

Build 成果物を Private Key / Certificate / Provisioning Profile /
Store API Key / service_role / JWT / 実メールで走査し、0 件であることを
確認する（§6）。

## 2. 実行していないもの

```bash
flutter test
npm test
Supabase 本番接続
Codemagic API
App Store Connect API
Google Play API
ストア提出
実端末更新
```

---

## 3. Backend（コードで担保している内容）

| # | 観点 | 担保 |
| --- | --- | --- |
| B1 | Platform / Channel 制約 | `app_releases_platform_channel_check` + `create_ops_release` |
| B2 | Version / Build validation | SemVer の CHECK + `build_number >= 1` |
| B3 | Build 重複 | `unique (platform, channel, build_number)` |
| B4 | 状態遷移 | `release_transition_allowed()` |
| B5 | Checklist incomplete 拒否 | `request_ops_release_approval` が `requiredPending` / `failed` を確認 |
| B6 | Waiver owner 限定 | `set_ops_release_checklist_item` が Role を確認 |
| B7 | 自己承認拒否 | CHECK 制約 + `approve_ops_release` / `approve_ops_update_policy` |
| B8 | required の Store 確認 | `validate_ops_update_policy()` の `store_not_confirmed` |
| B9 | required の Grace | `grace_required` / `grace_too_short` |
| B10 | required の承認 | `activate_ops_update_policy` が `approved_by <> requested_by` を再確認 |
| B11 | Public Snapshot の内部情報除外 | `build_public_release_payload()` は allowlist |
| B12 | Store URL 非配布 | Snapshot に URL の項目が無い |
| B13 | AAL2 / Permission / RLS | `release_require()` → `has_admin_permission()` |
| B14 | Optimistic Lock | `release_fetch_locked` / `policy_fetch_locked`（40001） |
| B15 | Audit | `log_admin_audit()` に platform / version / build / status のみ |
| B16 | 履歴の不変性 | `app_release_versions` / `app_update_policy_versions` は追記のみ |

---

## 4. Flutter テスト（`test/release_policy_guardrail_test.dart` ほか）

| # | 観点 |
| --- | --- |
| F1 | Installed Version / Build を DataSource 経由で取得する |
| F2 | Build Number の parse（数字以外・0・空文字は `null`） |
| F3 | Build 比較が整数で行われる（`1.10.0` と `1.9.0` の辞書順事故が起きない） |
| F4 | Platform 不一致の Policy を適用しない |
| F5 | Build Number 不明なら強制更新しない |
| F6 | recommended の表示と Dismiss（Policy Version 単位） |
| F7 | required の effective_at / grace_until 前は recommended に留まる |
| F8 | Cache 6 時間超で required → recommended に降格 |
| F9 | Cache 24 時間超で Policy 無し（Fail-open） |
| F10 | 未知の `schemaVersion` の Snapshot を保存も適用もしない |
| F11 | HTML / URL を含む文面を取り込まない |
| F12 | Required 中も FAQ / Contact / Legal / Status が Router の allowlist にある |
| F13 | Store URL を Remote から受け取らない（`StoreLinks` の固定値のみ） |
| F14 | What's New の初回表示と `lastSeenReleaseVersion` の保存 |

---

## 5. Ops テスト（`ops/tests/releaseContent.test.ts`）

| # | 観点 |
| --- | --- |
| O1 | Route Guard（`/releases` 系の Permission） |
| O2 | 取得失敗時に 0 を表示しない |
| O3 | Platform ごとの Channel 制限 |
| O4 | 状態遷移表が DB と一致する |
| O5 | Checklist の状態ラベルと免除の注意書き |
| O6 | ストア公開確認の固定文言 |
| O7 | 確認入力（`ストア確認` / `必須更新` / `解除`） |
| O8 | Secret / 証明書 / 任意 URL の入力欄が無い |
| O9 | 自動ストア公開の API 呼び出しが無い |
| O10 | `appMeta` の migration 番号が `0037` |

---

## 6. Build 成果物の走査

```bash
cd ops && npm run build
grep -RIn "service_role" dist/ | wc -l                    # 0
grep -RIn "BEGIN PRIVATE KEY\|BEGIN CERTIFICATE" dist/     # 0
grep -RIn "mobileprovision\|\.p12\|\.p8" dist/             # 0
grep -RIn "eyJhbGciOi" dist/ | wc -l                       # 0（JWT）
grep -RIn "appstoreconnect\|androidpublisher" dist/        # 0
```

---

## 7. 本番前に必要な確認（未実施）

1. Supabase 本番へ 0037 を適用する
2. `get-public-release-policy` をデプロイする（Verify JWT OFF）
3. Ops で Release を 1 件作り、Checklist を最後まで進める
4. 別管理者で承認できること／作成者本人が承認できないことを確認する
5. ストア公開確認を記録し、配信中・公開中へ進められることを確認する
6. 任意更新ポリシーを有効化し、実端末でバナーが出ることを確認する
7. 必須更新ポリシーを検証環境で有効化し、
   更新画面から FAQ / 問い合わせ / 法務 / サービス状況 が開けることを確認する
8. 機内モードで 6 時間・24 時間経過を模擬し、降格と Fail-open を確認する
9. `flutter test` / `npm test` を実行する
