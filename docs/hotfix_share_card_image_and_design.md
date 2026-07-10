# Hotfix: 共有カード 画像表示安定化・デザイン改善

対象: Phase 5.36 で実導線化した共有カード（アイテム詳細 / 着用記録 / コーデ）。

## 原因（画像がプレビュー/PNGに出にくい）

- 旧実装はカード内で `WardrobeImage`（署名付きURL provider + CachedNetworkImage）を使い、
  署名付きURLの解決が非同期のため、RepaintBoundary キャプチャ時に未ロードで placeholder に
  なることがあった。

## 修正内容

### 画像表示安定化
- `ShareCardContent` は解決済みの `ImageProvider` を受け取り `BoxFit.cover` で描画する。
- BottomSheet 側（`share_card_sheet.dart`）で画像を解決:
  ローカルプレビュー → `imageLocalPath` → 署名付きURL（`wardrobeSignedUrlProvider`）→ 旧 `imageUrl`。
- 「共有する」押下時に、署名付きURL未解決なら `.future` で解決 → `precacheImage` →
  PNG生成（`renderToFile`, pixelRatio 3.0, 300ms 遅延）→ `Share.shareXFiles`。
- 画像読み込み失敗でも落とさず placeholder で共有継続。

### デザイン改善（参考画像に寄せる）
- 正方形カード・アイボリー背景・角丸・広めの余白。
- 季節/シーン/色は角丸ピル、trend_tags は `🔥 + #タグ`（最大3件・空は非表示）。
- 下部に CLOSETTA ロゴ＋「my closet, my style.」＋`#CLOSETTA` の透かし。
- カテゴリ/サブカテゴリ・色・季節・シーンは値がある時のみ表示。長文は ellipsis。

### 種類別
- アイテム詳細: 画像＋名前＋カテゴリ/サブ＋色/季節/シーン＋trend。
- 着用記録: 日付（ヘッダ）＋代表画像＋アイテム名一覧（最大5・超過は「ほかN点」）＋メモ＋trend。
- AIコーデ/コーデ詳細: タイトル＋代表画像＋アイテム名＋trend（共有時 AI 非呼び出し）。

## 維持したこと（禁止事項）
- 旧 `ShareCardScreen` / `ShareCardPreview` / `RouteNames.shareCard` / Home generic 導線は復活させない。
- 共有時に AI（`share-card-text` / `generateText`）を呼ばない。WebView・SNS API 直接投稿なし。

## Known Issues
- カードは正方形（1:1・§2.2 準拠）。参考ポスターの 4:5 縦長ではなく、レイアウト安定性を優先した。
- 署名付きURLの取得が非常に遅い/失敗する場合は placeholder で共有される（クラッシュはしない）。
