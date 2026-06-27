/// share-card-text の出力（投稿文 + ハッシュタグ）
class ShareCardText {
  final String text;
  final List<String> hashtags;

  const ShareCardText({this.text = '', this.hashtags = const []});

  factory ShareCardText.fromMap(Map<String, dynamic> map) => ShareCardText(
        text: (map['text'] ?? '').toString(),
        hashtags: (map['hashtags'] is List)
            ? (map['hashtags'] as List).map((e) => e.toString()).toList()
            : const [],
      );
}
