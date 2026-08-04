import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repositories/faq_repository.dart';

final faqRepositoryProvider = Provider((_) => const FaqRepository());

/// FAQ の読み込み状態。
///
/// 読み込み優先順位（実装指示書 §10.2）:
///   1. 最後に正常取得・検証した Remote Snapshot（端末キャッシュ）
///   2. 同梱 Snapshot
///   3. 空（画面は問い合わせ導線だけ出す）
///
/// Remote 取得中も Cache / 同梱を即時表示する。
class FaqController extends StateNotifier<FaqLoadResult> {
  FaqController(this._repository) : super(FaqLoadResult.empty);

  final FaqRepository _repository;
  bool _initialized = false;
  bool _refreshing = false;

  bool get isRefreshing => _refreshing;

  /// FAQ 画面の初回表示で呼ぶ。ローカルを即時反映してから Remote を試す。
  Future<void> load() async {
    if (_initialized) return;
    _initialized = true;
    state = await _repository.loadLocal();
    if (await _repository.shouldRefresh()) {
      await _refresh();
    }
  }

  /// 手動再読み込み（引っ張って更新）。
  Future<void> refresh() => _refresh(force: true);

  Future<void> _refresh({bool force = false}) async {
    if (_refreshing) return;
    if (!force && !await _repository.shouldRefresh()) return;
    _refreshing = true;
    try {
      // 失敗しても現在の表示は維持する（FAQ 画面を利用不能にしない）。
      state = await _repository.refresh(current: state);
    } finally {
      _refreshing = false;
    }
  }
}

final faqControllerProvider =
    StateNotifierProvider<FaqController, FaqLoadResult>(
  (ref) => FaqController(ref.watch(faqRepositoryProvider)),
);
