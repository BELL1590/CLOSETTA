import '../../core/utils/date_utils.dart';

/// public.wear_logs に対応する着用記録モデル
class WearLog {
  final String id;
  final String userId;
  final String? outfitId;
  final DateTime wornDate;
  final String? memo;
  final List<String> itemIds;

  const WearLog({
    required this.id,
    required this.userId,
    this.outfitId,
    required this.wornDate,
    this.memo,
    this.itemIds = const [],
  });

  factory WearLog.fromMap(Map<String, dynamic> map) {
    final rawItems = (map['wear_log_items'] is List)
        ? (map['wear_log_items'] as List)
        : const [];
    return WearLog(
      id: map['id'] as String,
      userId: (map['user_id'] as String?) ?? '',
      outfitId: map['outfit_id'] as String?,
      wornDate: AppDateUtils.parse(map['worn_date']) ?? DateTime.now(),
      memo: map['memo'] as String?,
      itemIds: rawItems
          .whereType<Map>()
          .map((e) => e['wardrobe_item_id']?.toString() ?? '')
          .where((s) => s.isNotEmpty)
          .toList(),
    );
  }

  factory WearLog.fromJson(Map<String, dynamic> json) => WearLog.fromMap(json);

  /// insert 用（id・user_id は含めない）。
  Map<String, dynamic> toJson() => {
        'outfit_id': outfitId,
        'worn_date': wornDate.toIso8601String().split('T').first,
        'memo': memo,
      };
}
