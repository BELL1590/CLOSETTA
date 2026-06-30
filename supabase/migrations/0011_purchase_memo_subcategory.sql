-- =============================================================
-- CLOSETTA Phase 5.22 : 購入予定メモのサブカテゴリ列
--
-- カテゴリ・サブカテゴリを選択式化（WardrobeTaxonomy 流用）するための列追加。
-- 既存値の強制マイグレーションはしない（未知値は UI 側で「その他/未設定」扱い）。
-- 冪等（add column if not exists）。
-- =============================================================

alter table public.purchase_memos
  add column if not exists sub_category text;
