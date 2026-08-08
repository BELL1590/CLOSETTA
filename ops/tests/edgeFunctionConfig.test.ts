import { existsSync, readFileSync, readdirSync, statSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { describe, expect, it } from 'vitest';

/// Phase OPS-HARDEN-2 / 指示書 §13。
///
/// `supabase/functions/<name>/index.ts` が増えたのに
/// `supabase/config.toml` へ宣言し忘れる事故を、テストで落とす。
///
/// 宣言漏れの Function は `supabase functions deploy` の対象から外れ、
/// **Deploy されないまま気付けない**。だから静かに見逃さない。
///
/// verify_jwt を明示していない Function も落とす。
/// 既定値に頼ると「認証必須のつもりが公開だった」を検出できない。

const testsDir = dirname(fileURLToPath(import.meta.url));
const repoRoot = join(testsDir, '..', '..');
const functionsDir = join(repoRoot, 'supabase', 'functions');
const configPath = join(repoRoot, 'supabase', 'config.toml');

function readText(path: string): string {
  return readFileSync(path, 'utf8').replace(/\r\n/g, '\n').replace(/\r/g, '\n');
}

/// 実在する Edge Function ディレクトリ（index.ts を持つものだけ）。
/// `_shared` のような共有コード置き場は Function ではない。
function actualFunctionNames(): string[] {
  return readdirSync(functionsDir)
    .filter((name) => statSync(join(functionsDir, name)).isDirectory())
    .filter((name) => existsSync(join(functionsDir, name, 'index.ts')))
    .sort();
}

type DeclaredFunction = {
  name: string;
  verifyJwt: boolean | null;
};

/// `[functions.<name>]` セクションを取り出し、その中の verify_jwt を読む。
/// 別セクションの値を拾わないよう、次の `[` までを範囲とする。
function declaredFunctions(): DeclaredFunction[] {
  const config = readText(configPath);
  const sections = config.split(/^\[/m);
  const declared: DeclaredFunction[] = [];

  for (const section of sections) {
    const header = /^functions\.([A-Za-z0-9_-]+)\]/.exec(section);
    const name = header?.[1];
    if (name === undefined) continue;

    const verify = /^\s*verify_jwt\s*=\s*(true|false)\s*$/m.exec(section);
    declared.push({
      name,
      verifyJwt: verify === null ? null : verify[1] === 'true',
    });
  }

  return declared.sort((a, b) => a.name.localeCompare(b.name));
}

/// verify_jwt = false を許すのは次のいずれかだけ（指示書 §13）。
///   - 公開読み取り専用
///   - Provider 署名検証を Function 内で行う
///   - 専用 Cron / Admin Token で保護する
///
/// 利用者認証が必要な Function をここへ足してはいけない。
const JWT_OFF_ALLOWLIST = [
  // Provider 署名検証
  'admob-reward-ssv',
  'revenuecat-webhook',
  // 公開読み取り専用
  'get-public-faq-snapshot',
  'get-public-release-policy',
  'get-public-service-status',
  'log-event',
  // 専用 Cron Token
  'enqueue-notification-jobs',
  'maintain-ai-ops-data',
  'process-scheduled-incidents',
  'process-support-ticket-notifications',
  'publish-scheduled-faq',
  'send-notification-jobs',
  'update-trend-dictionary',
].sort();

describe('supabase/config.toml と Edge Function の一致', () => {
  it('Function ディレクトリがすべて config.toml に宣言されている', () => {
    const actual = actualFunctionNames();
    const declared = declaredFunctions().map((f) => f.name);

    expect(actual.length).toBeGreaterThan(0);

    const undeclared = actual.filter((name) => !declared.includes(name));
    expect(undeclared).toEqual([]);
  });

  it('config.toml に実体のない Function 宣言がない', () => {
    const actual = actualFunctionNames();
    const declared = declaredFunctions().map((f) => f.name);

    const orphaned = declared.filter((name) => !actual.includes(name));
    expect(orphaned).toEqual([]);
  });

  it('実 Function 数と宣言数が一致する', () => {
    expect(declaredFunctions()).toHaveLength(actualFunctionNames().length);
  });

  it('宣言が重複していない', () => {
    const declared = declaredFunctions().map((f) => f.name);
    expect(new Set(declared).size).toBe(declared.length);
  });

  it('すべての Function が verify_jwt を明示している', () => {
    const unset = declaredFunctions()
      .filter((f) => f.verifyJwt === null)
      .map((f) => f.name);
    expect(unset).toEqual([]);
  });

  it('verify_jwt = false が許可リストと完全一致する', () => {
    const off = declaredFunctions()
      .filter((f) => f.verifyJwt === false)
      .map((f) => f.name)
      .sort();

    // 増えても減っても落とす。「いつの間にか公開になっていた」も
    // 「保護したつもりが許可リストだけ残った」も検出する。
    expect(off).toEqual(JWT_OFF_ALLOWLIST);
  });

  it('許可リストの Function がすべて実在する', () => {
    const actual = actualFunctionNames();
    const missing = JWT_OFF_ALLOWLIST.filter((name) => !actual.includes(name));
    expect(missing).toEqual([]);
  });
});
