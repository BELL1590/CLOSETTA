# Hotfix: 共有カードを参考画像ベースの複数アイテム画像グリッド型に修正

対象: コーデ（AIコーデ/コーデ詳細）・着用記録の共有カード。アイテム単体カードは1枚レイアウトを維持。

## 方式

完成コーデ画像を AI 生成しない。登録済みアイテム画像を Flutter でグリッド配置し、
テキスト・タグを Widget 描画 → RepaintBoundary で PNG 化 → share_plus で共有する。

## レイアウト（参考画像: 涼やか通勤スタイルコーデ.png）

- 上部左に大きめの CLOSETTA（右上の英字種別ラベルは削除）
- 着用記録は CLOSETTA の下に 📅日付
- アイテム画像グリッド:
  - 1枚: 大きく1枚 / 2枚: 2カラム / 3枚: 大2+小1 / 4枚以上: 大2+右列に小2（最大4枚）
- 🔥 + #付き trend_tags ピル（最大3件・空なら非表示）
- 短いタイトル（`compactShareTitle` で整形）
- アイテム名の縦リスト（item.name 優先・最大4件・5件以上は「ほかN点」）
- メモ（着用記録・1行 ellipsis）
- 下部に CLOSETTA / my closet, my style. / #CLOSETTA（URL・二次元コードなし）

## タイトル整形（compactShareTitle・AI非呼び出し）

- 固定変換: 通勤+真夏/涼→「涼やか通勤コーデ」、デート→「お出かけデートコーデ」、
  カフェ→「カフェコーデ」、きれいめ→「きれいめコーデ」
- それ以外: ！/!/。を除去して14文字超は「…」で切り詰め

## 画像

- `ShareCardPayload.items`（グリッド用・`gridItems` で最大4件）を追加
- Sheet 側で解決: local preview → imageLocalPath → 署名付きURL（storagePath）→ 旧 imageUrl
- 共有時は最大4枚を precacheImage してからキャプチャ（失敗しても placeholder で継続）
- ShareCardContent は解決済み `List<ImageProvider?>` を受け取る（Widget内で非同期解決しない）

## 表示しないもの

- 天気の長文（weatherLabel は保持するがカードに描画しない）
- カテゴリだけの羅列（itemNames は item.name 優先、fallback のみカテゴリ）

## アイテム表示名整形・カテゴリ別 BoxFit（追記 Hotfix）

- `compactShareItemName`: 共有カードの itemNames を整形（DBは変更しない）。
  優先順位 = 整形済み name → subCategory → category の自然名（靴→シューズ / 空→アイテム）。
  name は、ブランド前置き（Latin含む）や14文字超のときだけ代表パターン（ドローストリングバッグ/
  スニーカー/ワイドパンツ等）へ短縮。短い日本語名（ドットトップス等）はそのまま活かす。
- 画像 Fit は「カテゴリ × 枠サイズ」で決定（`shareCardImageFit` / `shareCardImagePadding`）:
  - 大枠（左・中央）: 服=cover、靴/バッグ/小物=contain（薄ベージュ #EFE7DD 背景 + 4px padding）
  - 小枠（右上・右下）: 全カテゴリ cover・padding 0（極端に小さくならないよう視認性優先）
- subCategory は `ShareCardPayload` が完全な `WardrobeItem` を保持するため欠落しない。
  itemNames は name→subCategory→category自然名の順で、subCategory があれば category を出さない。

## カテゴリ順ソート（追記 Hotfix）

- 共有カード（コーデ/着用記録）の gridItems・itemNames・trend_tags 集約順は
  `sortShareCardItemsForGrid` によるカテゴリ順:
  アウター → トップス → ワンピース → ボトムス → 靴 → バッグ → 小物 → 雨具 → 防寒具 → その他 → 未知(最後)
- 同カテゴリ内は元の順番を維持（stable）。元リスト・DB保存順・一覧表示順は変更しない。
- アイテム単体カードは対象外。
