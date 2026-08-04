import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 未ログインで作成した問い合わせの参照情報（端末ローカルのみ）。
@immutable
class GuestTicketRef {
  const GuestTicketRef({
    required this.publicId,
    required this.accessToken,
    required this.savedAt,
  });

  final String publicId;

  /// 作成時に 1 回だけ返る平文 Token。
  /// **画面にもログにも出さない。** サーバーは hash しか保持していない。
  final String accessToken;

  final DateTime savedAt;

  Map<String, dynamic> toJson() => {
        'publicId': publicId,
        'accessToken': accessToken,
        'savedAt': savedAt.toIso8601String(),
      };

  static GuestTicketRef? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final publicId = raw['publicId'];
    final token = raw['accessToken'];
    if (publicId is! String || publicId.isEmpty) return null;
    if (token is! String || token.length < 16) return null;
    return GuestTicketRef(
      publicId: publicId,
      accessToken: token,
      savedAt: DateTime.tryParse('${raw['savedAt']}') ?? DateTime.now(),
    );
  }
}

/// Guest チケットの参照情報を端末に保存する（Phase OPS-3 §13.5）。
///
/// - 作成した端末でだけ閲覧できる（サーバーは Token の hash 比較で判定）
/// - Token は画面にもログにも出さない
/// - 端末を失った場合の復旧は今回実装しない（後続 Phase）
///
/// UI から SharedPreferences を直接呼ばず、必ずこのクラス経由で扱う。
class GuestTicketStore {
  const GuestTicketStore();

  static const String _key = 'support_guest_tickets_v1';
  static const int maxEntries = 20;

  Future<List<GuestTicketRef>> readAll() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw == null || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      final refs = <GuestTicketRef>[];
      for (final item in decoded) {
        final ref = GuestTicketRef.tryParse(item);
        if (ref != null) refs.add(ref);
      }
      refs.sort((a, b) => b.savedAt.compareTo(a.savedAt));
      return refs;
    } catch (_) {
      // 壊れた保存内容は無いものとして扱う（問い合わせ導線は止めない）。
      return const [];
    }
  }

  Future<GuestTicketRef?> findByPublicId(String publicId) async {
    for (final ref in await readAll()) {
      if (ref.publicId == publicId) return ref;
    }
    return null;
  }

  Future<void> save(GuestTicketRef ref) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final existing = await readAll();
      final next = <GuestTicketRef>[
        ref,
        ...existing.where((e) => e.publicId != ref.publicId),
      ].take(maxEntries).toList();
      await prefs.setString(
        _key,
        jsonEncode(next.map((e) => e.toJson()).toList()),
      );
    } catch (e) {
      // Token の内容は出さない（型だけ）。
      debugPrint('[support] guest ticket save failed: ${e.runtimeType}');
    }
  }

  Future<void> clear() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_key);
    } catch (_) {
      // 失敗しても致命的ではない。
    }
  }
}
