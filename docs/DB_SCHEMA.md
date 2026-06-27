# CLOSETTA DBスキーマ

Supabase PostgreSQL。マイグレーションは `supabase/migrations/` に分割。

- `0001_initial_schema.sql` … テーブル定義・トリガ・集計関数
- `0002_rls_policies.sql` … RLS有効化・ポリシー・新規ユーザー初期化トリガ
- `0003_storage_buckets.sql` … Storageバケットとポリシー

## テーブル一覧

| テーブル | 主な役割 | 主要カラム |
|----------|----------|------------|
| `users` | ユーザープロフィール | id(=auth.uid), plan, onboarding_completed, default_location_id |
| `user_locations` | 地域（v1は単一） | prefecture, city, area_label, latitude, longitude, is_default |
| `wardrobe_items` | 服・小物 | main_category, color, purchase_price, weather_tags, is_waterproof… |
| `outfits` | コーデ | name, scene, ai_generated, favorite, score |
| `outfit_items` | コーデ構成 | outfit_id, wardrobe_item_id, role |
| `wear_logs` | 着用記録 | worn_date, outfit_id, weather_json, memo |
| `wear_log_items` | 着用アイテム | wear_log_id, wardrobe_item_id |
| `weather_forecasts` | 天気キャッシュ | location_id, forecast_date, weather_label, temperature… |
| `purchase_memos` | 購入予定メモ | item_name, expected_price, status, want_reason… |
| `purchase_check_results` | 買い物前チェック結果 | similarity_score, recommendation_level, ai_comment |
| `ai_suggestions` | AI入出力履歴 | suggestion_type, input_json, output_json, model_provider |
| `share_cards` | 共有カード | card_type, image_url, generated_text, hashtags |
| `subscriptions` | 課金状態 | platform, revenuecat_customer_id, status |
| `user_credit_balances` | AIクレジット残高 | subscription/purchased/reward/campaign_credits |
| `credit_transactions` | クレジット増減 | transaction_type, source, amount |
| `feature_usage_logs` | 機能利用ログ | feature_name, api_provider, success, latency_ms |
| `analytics_events` | 計測イベント | event_name, event_properties_json |
| `ad_events` | 広告イベント | ad_format, placement, event_type, revenue |

## 補助オブジェクト

- ビュー `item_wear_stats` … アイテム単位の着用回数・最終着用日
- 関数 `count_feature_usage_today(user, feature)` … 日次利用回数
- 関数 `count_feature_usage_this_month(user, feature)` … 月次利用回数
- トリガ `on_auth_user_created` … 新規 auth ユーザーに `users` / 残高を自動生成
- トリガ `set_updated_at` … updated_at 自動更新

## RLS方針

- 全ユーザー系テーブルで RLS を有効化
- `auth.uid() = user_id` で本人のみ select / insert / update / delete
- 子テーブル（outfit_items, wear_log_items）は親の所有者で判定
- `weather_forecasts` は自分の location に紐づくものを参照可（書き込みは service_role）
- Storage は先頭フォルダ `{user_id}` で本人のみ読み書き（avatars は公開読み取り）

## 1回あたり着用コスト

```text
1回あたり着用コスト = purchase_price ÷ 着用回数
（着用回数0は「未着用」と表示）
```
