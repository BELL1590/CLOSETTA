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

  factory ShareCardText.fromJson(Map<String, dynamic> json) =>
      ShareCardText.fromMap(json);

  Map<String, dynamic> toJson() => {'text': text, 'hashtags': hashtags};
}

/// public.share_cards 1行に対応するモデル
class ShareCard {
  final String id;
  final String userId;
  final String? cardType;
  final String? sourceType;
  final String? sourceId;
  final String? imageUrl;
  final String? generatedText;
  final List<String> hashtags;
  final String? templateId;

  const ShareCard({
    required this.id,
    required this.userId,
    this.cardType,
    this.sourceType,
    this.sourceId,
    this.imageUrl,
    this.generatedText,
    this.hashtags = const [],
    this.templateId,
  });

  factory ShareCard.fromJson(Map<String, dynamic> json) => ShareCard(
        id: json['id'] as String,
        userId: (json['user_id'] as String?) ?? '',
        cardType: json['card_type'] as String?,
        sourceType: json['source_type'] as String?,
        sourceId: json['source_id'] as String?,
        imageUrl: json['image_url'] as String?,
        generatedText: json['generated_text'] as String?,
        hashtags: (json['hashtags'] is List)
            ? (json['hashtags'] as List).map((e) => e.toString()).toList()
            : const [],
        templateId: json['template_id'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'card_type': cardType,
        'source_type': sourceType,
        'source_id': sourceId,
        'image_url': imageUrl,
        'generated_text': generatedText,
        'hashtags': hashtags,
        'template_id': templateId,
      };
}
