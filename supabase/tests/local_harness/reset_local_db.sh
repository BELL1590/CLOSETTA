#!/usr/bin/env bash
# =============================================================
# CLOSETTA: Docker 無しで supabase/migrations を Fresh 適用する。
#
# `supabase db reset` と同じ「空 DB へ 0001〜 を順に流す」を
# ローカル PostgreSQL クラスタ上で行う。
#
# **本番 / Staging Supabase へは一切接続しない。**
# 接続先は常に PGHOST=127.0.0.1 のローカル一時クラスタだけ。
#
# 使い方:
#   supabase/tests/local_harness/reset_local_db.sh
#   → 適用後、$CLOSETTA_PGPORT で接続できるクラスタが残る
# =============================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${HERE}/../../.." && pwd)"

PGDATA="${CLOSETTA_PGDATA:-/tmp/closetta-pg/data}"
# initdb / postgres は root で動かせない。root の場合だけ postgres ユーザーへ降格する。
RUNAS=""
if [ "$(id -u)" = "0" ]; then
  RUNAS="postgres"
fi
PGPORT="${CLOSETTA_PGPORT:-55432}"
PGBIN="${CLOSETTA_PGBIN:-$(ls -d /usr/lib/postgresql/*/bin | sort -V | tail -1)}"
LOGFILE="${PGDATA%/data}/postgres.log"

export PGHOST=127.0.0.1
export PGPORT
export PGUSER=postgres
export PGDATABASE=postgres

# postgres バイナリだけ降格して実行する（psql は誰で実行してもよい）。
as_pg() {
  if [ -n "${RUNAS}" ]; then
    setpriv --reuid="${RUNAS}" --regid="${RUNAS}" --clear-groups \
      env PATH="${PATH}" PGHOST="${PGHOST}" PGPORT="${PGPORT}" "$@"
  else
    "$@"
  fi
}

psql_run() { "${PGBIN}/psql" -v ON_ERROR_STOP=1 --no-psqlrc -q "$@"; }

# --- 1. クラスタを作り直す ------------------------------------
if [ -d "${PGDATA}" ]; then
  as_pg "${PGBIN}/pg_ctl" -D "${PGDATA}" -m immediate stop >/dev/null 2>&1 || true
  rm -rf "${PGDATA}"
fi
mkdir -p "$(dirname "${PGDATA}")"
if [ -n "${RUNAS}" ]; then
  chown -R "${RUNAS}" "$(dirname "${PGDATA}")"
fi
as_pg "${PGBIN}/initdb" -D "${PGDATA}" -U postgres --encoding=UTF8 --locale=C >/dev/null

# supabase CLI（db lint 等）は TLS を要求するので、loopback 専用の
# 自己署名証明書を用意して ssl=on で起動する。ローカル一時クラスタ限定。
openssl req -new -x509 -days 1 -nodes -subj "/CN=localhost" \
  -keyout "${PGDATA}/server.key" -out "${PGDATA}/server.crt" >/dev/null 2>&1
chmod 600 "${PGDATA}/server.key" "${PGDATA}/server.crt"
if [ -n "${RUNAS}" ]; then
  chown "${RUNAS}" "${PGDATA}/server.key" "${PGDATA}/server.crt"
fi

# listen は loopback のみ。外部へは繋がない / 繋がれない。
as_pg "${PGBIN}/pg_ctl" -D "${PGDATA}" -l "${LOGFILE}" \
  -o "-p ${PGPORT} -c listen_addresses=127.0.0.1 -c unix_socket_directories= -c ssl=on" \
  -w start >/dev/null

# --- 2. Supabase 相当の初期状態 -------------------------------
psql_run -f "${HERE}/00_supabase_bootstrap.sql"
psql_run -f "${HERE}/01_auth_storage_stub.sql"

# --- 3. migrations を番号順に Fresh 適用 ----------------------
applied=0
for f in $(ls "${REPO_ROOT}/supabase/migrations"/*.sql | sort); do
  if psql_run -f "${f}" >/dev/null; then
    applied=$((applied + 1))
    echo "OK  $(basename "${f}")"
  else
    echo "NG  $(basename "${f}")" >&2
    exit 1
  fi
done

total=$(ls "${REPO_ROOT}/supabase/migrations"/*.sql | wc -l | tr -d ' ')
echo "migrations applied: ${applied} / ${total}"
echo "db url: postgresql://postgres@127.0.0.1:${PGPORT}/postgres"
