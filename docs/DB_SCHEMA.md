# CLOSETTA DBスキーマ（Phase 2）

Supabase PostgreSQL。マイグレーションは4分割。

| ファイル | 内容 |
|---|---|
| `0001_initial_schema.sql` | テーブル定義（NOT NULL厳密化） |
| `0002_rls_policies.sql` | RLS有効化・ポリシー |
| `0003_storage_buckets.sql` | Storageバケットとポリシー |
| `0004_indexes_and_functions.sql` | trigger / function / index / view |

## テーブル一覧

| テーブル | 役割 | 主要カラム |
|---|---|---|
| `users` | プロフィール | id(=auth.uid), plan, onboarding_completed, default_location_id |
| `user_locations` | 地域 | prefecture, city, area_label, latitude, longitude, is_default |
| `wardrobe_items` | 服・小物 | item_name(not null), main_category, color, purchase_price, weather_tags, is_waterproof… |
| `outfits` | コーデ | name(not null), scene, ai_generated, favorite, score |
| `outfit_items` | コーデ構成 | outfit_id, wardrobe_item_id, role |
| `wear_logs` | 着用記録 | worn_date, outfit_id, weather_json, memo |
| `wear_log_items` | 着用アイテム | wear_log_id, wardrobe_item_id |
| `weather_forecasts` | 天気キャッシュ | location_id, forecast_date, weather_label, temperature… |
| `purchase_memos` | 購入予定メモ | item_name(not null), expected_price, status |
| `purchase_check_results` | 買い物前チェック結果 | similarity_score, recommendation_level, ai_comment |
| `ai_suggestions` | AI入出力履歴 | suggestion_type, input_json, output_json, model_provider |
| `share_cards` | 共有カード | card_type, image_url, generated_text, hashtags |
| `subscriptions` | 課金状態 | platform, revenuecat_customer_id, status |
| `user_credit_balances` | クレジット残高 | subscription/purchased/reward/campaign_credits |
| `credit_transactions` | クレジット増減 | transaction_type, source, amount |
| `feature_usage_logs` | 機能利用ログ | feature_name, api_provider, success, latency_ms |
| `analytics_events` | 計測イベント | event_name, event_properties_json, anonymous_id |
| `ad_events` | 広告イベント | ad_format, placement, event_type, revenue |

## index（0004）

wardrobe_items(user_id) / (user_id,main_category) / (user_id,is_archived)、
outfits(user_id)、wear_logs(user_id,worn_date)、user_locations(user_id)、
purchase_memos(user_id,status)、ai_suggestions(user_id,suggestion_type)、
share_cards(user_id,card_type)、feature_usage_logs(user_id,feature_name)、
analytics_events(user_id,event_name)、weather_forecasts(location_id,forecast_date)、
中間テーブルの結合キー。

## trigger / function / view（0004）

- `set_updated_at()` … updated_at 自動更新（users/user_locations/wardrobe_items/outfits/purchase_memos/subscriptions）
- `handle_new_user()` … 新規 auth ユーザーに users / 残高を自動生成
- `item_wear_stats`（view）… アイテム単位の着用回数・最終着用日
- `count_feature_usage_today(user,feature)` / `count_feature_usage_this_month(user,feature)`

## RLS方針（詳細は RLS_POLICY.md）

- 全ユーザー系テーブルで RLS 有効化、`auth.uid() = user_id`
- `users` は `auth.uid() = id`
- 中間テーブル（outfit_items / wear_log_items）は親の所有者で判定
- `weather_forecasts` は user_locations 経由参照、書き込みは service_role
- `analytics_events` / `ad_events` は `user_id is null` の匿名 insert を許容

## Flutter Repository 対応表（Phase 3）

| Repository | 主なテーブル / Function |
|---|---|
| AuthRepository | Supabase Auth |
| UserRepository | users / user_locations / user_credit_balances |
| WardrobeRepository | wardrobe_items / item_wear_stats / wear_logs / wear_log_items / Storage(wardrobe-images) |
| OutfitRepository | outfits / outfit_items |
| WeatherRepository | weather-fetch（→ weather_forecasts） |
| AiRepository | ai-outfit / ai-diagnosis / ai-shopping-check / share-card-text |
| PurchaseMemoRepository | purchase_memos |
| ShareCardRepository | share-card-text / share_cards |
| BillingRepository | users(plan) / user_credit_balances / credit_transactions |
| AnalyticsRepository | log-event（→ analytics_events）/ feature_usage_logs / ad_events |

すべて RLS 前提（本人データのみ）。`weather_forecasts` への書き込みは
Edge Function（service_role）側のみ。

## 1回あたり着用コスト

```text
1回あたり着用コスト = purchase_price ÷ 着用回数（0回は「未着用」）
```
