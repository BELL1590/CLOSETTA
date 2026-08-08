#!/usr/bin/env bash
# =============================================================
# CLOSETTA: DB 権限まわりのローカル検証を一度に流す。
#   1. ローカル PostgreSQL へ 0001〜 を Fresh 適用
#   2. 権限回帰テスト
#
# **本番 / Staging Supabase へは接続しない。**
# =============================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PGPORT="${CLOSETTA_PGPORT:-55432}"
PGBIN="${CLOSETTA_PGBIN:-$(ls -d /usr/lib/postgresql/*/bin | sort -V | tail -1)}"

"${HERE}/reset_local_db.sh"

export PGHOST=127.0.0.1 PGPORT PGUSER=postgres PGDATABASE=postgres
"${PGBIN}/psql" -X -q -v ON_ERROR_STOP=1 -f "${HERE}/privilege_regression_test.sql"
