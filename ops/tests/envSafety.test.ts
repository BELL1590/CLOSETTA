import { readdirSync, readFileSync, statSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { describe, expect, it } from 'vitest';

const testsDir = dirname(fileURLToPath(import.meta.url));
const opsRoot = join(testsDir, '..');

function normalize(source: string): string {
  return source.replace(/\r\n/g, '\n').replace(/\r/g, '\n');
}

function readText(path: string): string {
  return normalize(readFileSync(path, 'utf8'));
}

function collectSources(dir: string): { path: string; source: string }[] {
  const results: { path: string; source: string }[] = [];
  for (const entry of readdirSync(dir)) {
    if (entry === 'node_modules' || entry === 'dist') continue;
    const full = join(dir, entry);
    if (statSync(full).isDirectory()) {
      results.push(...collectSources(full));
      continue;
    }
    if (!/\.(ts|tsx|js|jsx|html|css)$/.test(entry)) continue;
    results.push({ path: full.replace(/\\/g, '/'), source: readText(full) });
  }
  return results;
}

/// ブラウザへ届いてはいけない Secret の名前。
const BANNED_SECRET_NAMES = [
  'SUPABASE_SERVICE_ROLE_KEY',
  'SERVICE_ROLE_KEY',
  'AI_API_KEY',
  'OPENAI_API_KEY',
  'GEMINI_API_KEY',
  'REVENUECAT_WEBHOOK_SECRET',
  'FCM_SERVICE_ACCOUNT',
  'APNS_PRIVATE_KEY',
  'WEATHER_API_KEY',
];

describe('.env.example', () => {
  const envExample = readText(join(opsRoot, '.env.example'));

  it('指示書 §14 の 5 変数を定義している', () => {
    for (const key of [
      'VITE_APP_ENV',
      'VITE_SUPABASE_URL',
      'VITE_SUPABASE_ANON_KEY',
      'VITE_OPS_API_BASE_URL',
      'VITE_BUILD_SHA',
    ]) {
      expect(envExample).toContain(`${key}=`);
    }
  });

  it('Secret を VITE_ 付きで定義していない', () => {
    for (const name of BANNED_SECRET_NAMES) {
      expect(envExample.includes(`VITE_${name}=`)).toBe(false);
      // 代入の形で現れないこと（禁止リストとしての言及は許す）。
      expect(new RegExp(`^\\s*${name}\\s*=`, 'm').test(envExample)).toBe(false);
    }
  });

  it('実値らしき文字列が入っていない', () => {
    expect(/https:\/\/[a-z0-9]{15,}\.supabase\.co/.test(envExample)).toBe(false);
    expect(/eyJ[A-Za-z0-9_-]{20,}/.test(envExample)).toBe(false);
  });
});

describe('ソースへの Secret 混入', () => {
  const sources = [
    ...collectSources(join(opsRoot, 'src')),
    ...collectSources(join(opsRoot, 'tests')),
  ];

  it('検査対象のソースが存在する', () => {
    expect(sources.length).toBeGreaterThan(10);
  });

  it('Secret 名を import.meta.env から読んでいない', () => {
    for (const { path, source } of sources) {
      for (const name of BANNED_SECRET_NAMES) {
        expect(
          source.includes(`import.meta.env.${name}`),
          `${path} が ${name} を読んでいる`,
        ).toBe(false);
        expect(
          source.includes(`import.meta.env.VITE_${name}`),
          `${path} が VITE_${name} を読んでいる`,
        ).toBe(false);
      }
    }
  });

  it('createClient に service_role を渡していない', () => {
    for (const { path, source } of sources) {
      if (!source.includes('createClient(')) continue;
      expect(
        /createClient\([^)]*service[_-]?role/i.test(source),
        `${path} が service_role で createClient している`,
      ).toBe(false);
    }
  });

  it('JWT / API キーらしきリテラルを含まない', () => {
    for (const { path, source } of sources) {
      expect(/eyJ[A-Za-z0-9_-]{20,}\./.test(source), `${path}`).toBe(false);
      expect(/sk-[A-Za-z0-9]{20,}/.test(source), `${path}`).toBe(false);
      expect(/AIza[A-Za-z0-9_-]{30,}/.test(source), `${path}`).toBe(false);
    }
  });
});

describe('vite の envPrefix', () => {
  const viteConfig = readText(join(opsRoot, 'vite.config.ts'));

  it('envPrefix を既定（VITE_）から緩めていない', () => {
    // 設定キーとして書かれていないこと（コメントでの言及は許す）。
    expect(/^\s*envPrefix\s*:/m.test(viteConfig)).toBe(false);
  });

  it('define で任意の環境変数をバンドルへ流し込んでいない', () => {
    expect(/^\s*define\s*:/m.test(viteConfig)).toBe(false);
    expect(viteConfig.includes('process.env')).toBe(false);
  });
});

describe('ops/.gitignore', () => {
  const gitignore = readText(join(opsRoot, '.gitignore'));

  it('.env を除外し .env.example だけ残す', () => {
    expect(gitignore).toContain('.env');
    expect(gitignore).toContain('!.env.example');
  });

  it('node_modules と dist を除外する', () => {
    expect(gitignore).toContain('node_modules/');
    expect(gitignore).toContain('dist/');
  });
});
