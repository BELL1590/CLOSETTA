/// 登録/更新直後の体感速度改善用の「一時ローカルプレビュー」。
/// 保存の正は Supabase Storage（image_storage_path）。ここはセッション内の
/// UX 改善目的のみで、永続保存ではない。itemId → ローカルファイルパス。
class RecentImagePreviewCache {
  final Map<String, String> _byItemId = {};

  void put(String itemId, String localPath) {
    if (itemId.isEmpty || localPath.isEmpty) return;
    _byItemId[itemId] = localPath;
  }

  String? pathFor(String itemId) => _byItemId[itemId];

  void remove(String itemId) => _byItemId.remove(itemId);

  void clear() => _byItemId.clear();
}
