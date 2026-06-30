# CLOSETTA MVP リリース前 QAチェックリスト（Phase 5.25）

実機（Android）での最終確認用チェックリスト。チェックボックスを埋めながら確認する。

実機起動:

```cmd
flutter devices
flutter run -d <DEVICE_ID> --dart-define=USE_MOCK_AUTH=false
```

適用済み migration の確認（Supabase）:

- `0010_purchase_memo_images_and_limits.sql`
- `0011_purchase_memo_subcategory.sql`
- `0012_user_design_theme.sql`
- `0013_user_theme_color.sql`

---

## 起動 / ナビゲーション

- [ ] アプリがクラッシュせず起動する
- [ ] ログイン済みで Home に入れる
- [ ] BottomNavigation が表示される
- [ ] Home / クローゼット / コーデ / 診断 / 設定 の各タブに移動できる
- [ ] BottomNavigation のラベルが折り返さず1行で収まる

---

## Home

- [ ] Home が起動する
- [ ] AppBar に「CLOSETTA」タイトルが出る
- [ ] AIクレジットチップ（AI n回 / AI --回）が表示され崩れない
- [ ] 天気カードが表示される（地域未設定時は地域設定への導線）
- [ ] 天気が null / 取得失敗でもクラッシュしない
- [ ] 「今日のコーデを作る」CTA が表示される
- [ ] 登録アイテム数サマリーが表示される
- [ ] クイックアクションが表示される
- [ ] 広告枠が BottomNavigation に近すぎない
- [ ] テーマカラー変更後に背景・CTA色が反映される
- [ ] RenderFlex overflow が出ない

---

## クローゼット (Closet)

- [ ] 検索バーが入力しやすい
- [ ] フィルター Dropdown（カテゴリ/サブカテゴリ/シーズン/並び替え）が2列で崩れない
- [ ] Dropdown が押しやすい
- [ ] カード画像（thumb 優先）が表示される
- [ ] 画像なしカードもプレースホルダーで自然
- [ ] 長押しで選択モードに入る
- [ ] 選択中カードの枠・背景がテーマカラーに合っている
- [ ] 一括削除前に確認 Dialog が出る
- [ ] 削除後に一覧が更新される
- [ ] 削除後に Settings 使用状況が更新される
- [ ] 検索/フィルター変更で選択が解除される
- [ ] 登録0件と検索0件の空状態が分かれている
- [ ] 登録/編集/削除が動く
- [ ] カテゴリ→サブカテゴリ選択、カテゴリ変更で不整合サブカテゴリがリセット
- [ ] 画像なし/あり登録、画像変更、画像削除ができる
- [ ] 30件到達で新規登録のみブロック（編集・削除は可）

Storage（画像付きアイテム削除後に消えること）:

- [ ] `wardrobe-images/{user_id}/{item_id}/original.jpg`
- [ ] `wardrobe-images/{user_id}/{item_id}/thumb.jpg`

---

## 購入予定メモ (PurchaseMemo)

- [ ] 検索バーが入力しやすい
- [ ] ステータス/カテゴリ/サブカテゴリ/優先度/チェック進捗で絞れる
- [ ] 並び替えできる
- [ ] 条件クリアできる
- [ ] 検索結果0件と登録0件の空状態が分かれている
- [ ] 長押しで複数選択、一括削除できる
- [ ] 削除後に一覧と Settings 使用状況が更新される
- [ ] 画像あり/なしメモを削除できる
- [ ] テーマカラー背景・カード・選択枠が自然
- [ ] 登録/編集：商品名・ブランド・価格・商品URL・カテゴリ・サブカテゴリ・優先度・
      ステータス・買う前チェックを保存できる
- [ ] 買う前チェック数に応じた判定が表示される
- [ ] 編集で既存値が表示され、画像変更・削除ができる
- [ ] Free 20件到達で新規追加のみブロック（編集・削除は可）

Storage（画像付きメモ削除後に消えること）:

- [ ] `purchase-memo-images/{user_id}/{memo_id}/original.jpg`
- [ ] `purchase-memo-images/{user_id}/{memo_id}/thumb.jpg`

---

## 診断 (Diagnosis)

- [ ] 診断タブが開ける
- [ ] 独立した「買い物前チェック」カードが残っていない
- [ ] 購入予定メモへの導線が自然
- [ ] カードが背景色に合っている
- [ ] Overflow がない

---

## 設定 (Settings)

- [ ] Settings が開ける
- [ ] 使用状況に「登録アイテム n / 30 件」が表示される
- [ ] 使用状況に「購入予定メモ n / 20 件」が表示される
- [ ] 画像容量表示がない（MB/GB が出ない）
- [ ] テーマカラーを変更できる
- [ ] テーマカラー変更後すぐ反映される
- [ ] アプリ再起動後もテーマカラーが維持される
- [ ] 地域設定が表示される
- [ ] 地域変更後に天気が更新される
- [ ] ログアウト導線が壊れていない

---

## テーマカラー (ThemeColor)

各色（CLOSETTAピンク / ラテベージュ / モカブラウン / ミント / ラベンダー）で:

- [ ] Home 背景が変わる
- [ ] カード・文字が読みやすい
- [ ] CTA / AIチップ / 検索バー / Dropdown / 選択中カードが自然
- [ ] BottomNavigation が自然
- [ ] Settings のスウォッチが現在色と一致

---

## 天気 (Weather)

確認SQL（`public.users` / `public.weather_cache`）は指示書参照。

- [ ] `weather_enabled` が true
- [ ] 地域設定済み
- [ ] Home で天気カードが出る
- [ ] WeatherAPI query が lat,lon になっている
- [ ] 取得失敗時も Home がクラッシュしない
- [ ] キャッシュが使われる

---

## 画像・Storage

- [ ] クローゼット：選択→圧縮→original/thumb 保存→一覧 thumb 表示→詳細/編集表示
- [ ] クローゼット：画像変更・削除、アイテム削除で Storage も削除
- [ ] メモ：original/thumb 保存→一覧 thumb 表示→編集表示
- [ ] メモ：画像変更・削除、メモ削除・一括削除で Storage も削除
- [ ] 削除後に signed URL cache が evict される
- [ ] signed URL 期限切れでも再取得される

---

## Free 上限 (FreeLimit)

- [ ] クローゼット：Free 30件、到達で新規のみブロック、編集/削除可、削除後は追加可
- [ ] 購入予定メモ：Free 20件、到達で新規のみブロック、編集/削除/一括削除可、削除後は追加可
- [ ] いずれも Settings 件数が更新される

---

## エラー表示（クラッシュしない・SnackBar 等で通知）

- [ ] 画像アップロード失敗
- [ ] Storage 削除失敗（DB削除は止めない）
- [ ] Supabase 保存失敗
- [ ] 天気取得失敗
- [ ] テーマカラー保存失敗
- [ ] 地域設定保存失敗
- [ ] 一括削除失敗

---

## ログ（連続エラーが出ていないこと）

- [ ] `analytics failed: app_open` が出ていない
- [ ] get-weather の body 空エラーが出ていない
- [ ] Storage signed URL エラーが連続していない
- [ ] `setState after dispose` が出ていない
- [ ] RenderFlex overflow が出ていない

---

## Known Issues / 残課題

- 実機（Android）での目視確認は本リポジトリのCI/ヘッドレス環境では未実施。
  上記チェックは実機で実施すること。
- 一部の細かな配色（バッジ・Progressバー・空状態アイコン・SnackBar 等＝優先度中/低）は
  まだ `AppColors` 直参照で、テーマカラーに完全追従していない。
- レイアウトテーマ（compact / soft）は内部に温存。UIからは standard 固定。
- 小画面かつフォント最大設定では、購入予定メモのフィルター（最大3行のDropdown）+
  検索バーで上部が詰まる可能性。実機で要確認。
