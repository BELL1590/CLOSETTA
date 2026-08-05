/// 通知設定（Phase PROD-4 §10/§13）。
///
/// - 通知は既定すべて OFF（master / 各種別とも）
/// - おやすみ時間の抑制ロジック自体は既定 ON（22:00〜07:00・日付跨ぎ）だが、
///   通知が OFF なら何も送られない
/// - 時刻は "HH:mm"（24時間・端末 Timezone のローカル時刻）
/// - timezone は IANA 名（例: Asia/Tokyo）。固定オフセットでは保存しない
class NotificationSettings {
  const NotificationSettings({
    this.masterEnabled = false,
    this.dailyOutfitEnabled = false,
    this.dailyOutfitTime = '07:30',
    this.wearLogEnabled = false,
    this.wearLogTime = '21:00',
    this.quietHoursEnabled = true,
    this.quietHoursStart = '22:00',
    this.quietHoursEnd = '07:00',
    this.timezone = 'Asia/Tokyo',
    this.announcementEnabled = true,
    this.supportReplyEnabled = true,
  });

  final bool masterEnabled;
  final bool dailyOutfitEnabled;
  final String dailyOutfitTime;
  final bool wearLogEnabled;
  final String wearLogTime;
  final bool quietHoursEnabled;
  final String quietHoursStart;
  final String quietHoursEnd;
  final String timezone;

  /// 運営からのお知らせ（一斉配信）の受信可否。既定 true。
  final bool announcementEnabled;

  /// お問い合わせへの運営返信の受信可否（Phase OPS-3.1）。既定 true。
  final bool supportReplyEnabled;

  NotificationSettings copyWith({
    bool? masterEnabled,
    bool? dailyOutfitEnabled,
    String? dailyOutfitTime,
    bool? wearLogEnabled,
    String? wearLogTime,
    bool? quietHoursEnabled,
    String? quietHoursStart,
    String? quietHoursEnd,
    String? timezone,
    bool? announcementEnabled,
    bool? supportReplyEnabled,
  }) {
    return NotificationSettings(
      masterEnabled: masterEnabled ?? this.masterEnabled,
      dailyOutfitEnabled: dailyOutfitEnabled ?? this.dailyOutfitEnabled,
      dailyOutfitTime: dailyOutfitTime ?? this.dailyOutfitTime,
      wearLogEnabled: wearLogEnabled ?? this.wearLogEnabled,
      wearLogTime: wearLogTime ?? this.wearLogTime,
      quietHoursEnabled: quietHoursEnabled ?? this.quietHoursEnabled,
      quietHoursStart: quietHoursStart ?? this.quietHoursStart,
      quietHoursEnd: quietHoursEnd ?? this.quietHoursEnd,
      timezone: timezone ?? this.timezone,
      announcementEnabled: announcementEnabled ?? this.announcementEnabled,
      supportReplyEnabled: supportReplyEnabled ?? this.supportReplyEnabled,
    );
  }

  /// DB の time 型（"HH:mm:ss"）を "HH:mm" に正規化する。
  static String _asHhMm(Object? value, String fallback) {
    if (value is! String || value.isEmpty) return fallback;
    final match = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(value);
    if (match == null) return fallback;
    final h = int.tryParse(match.group(1)!) ?? -1;
    final m = int.tryParse(match.group(2)!) ?? -1;
    if (h < 0 || h > 23 || m < 0 || m > 59) return fallback;
    return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
  }

  factory NotificationSettings.fromMap(Map<String, dynamic> map) {
    const d = NotificationSettings();
    return NotificationSettings(
      masterEnabled: (map['master_enabled'] as bool?) ?? d.masterEnabled,
      dailyOutfitEnabled:
          (map['daily_outfit_enabled'] as bool?) ?? d.dailyOutfitEnabled,
      dailyOutfitTime: _asHhMm(map['daily_outfit_time'], d.dailyOutfitTime),
      wearLogEnabled: (map['wear_log_enabled'] as bool?) ?? d.wearLogEnabled,
      wearLogTime: _asHhMm(map['wear_log_time'], d.wearLogTime),
      quietHoursEnabled:
          (map['quiet_hours_enabled'] as bool?) ?? d.quietHoursEnabled,
      quietHoursStart: _asHhMm(map['quiet_hours_start'], d.quietHoursStart),
      quietHoursEnd: _asHhMm(map['quiet_hours_end'], d.quietHoursEnd),
      timezone: (map['timezone'] as String?)?.trim().isNotEmpty == true
          ? (map['timezone'] as String).trim()
          : d.timezone,
      announcementEnabled:
          (map['announcement_enabled'] as bool?) ?? d.announcementEnabled,
      supportReplyEnabled:
          (map['support_reply_enabled'] as bool?) ?? d.supportReplyEnabled,
    );
  }

  Map<String, dynamic> toMap() => {
        'master_enabled': masterEnabled,
        'daily_outfit_enabled': dailyOutfitEnabled,
        'daily_outfit_time': dailyOutfitTime,
        'wear_log_enabled': wearLogEnabled,
        'wear_log_time': wearLogTime,
        'quiet_hours_enabled': quietHoursEnabled,
        'quiet_hours_start': quietHoursStart,
        'quiet_hours_end': quietHoursEnd,
        'timezone': timezone,
        'announcement_enabled': announcementEnabled,
        'support_reply_enabled': supportReplyEnabled,
      };
}
