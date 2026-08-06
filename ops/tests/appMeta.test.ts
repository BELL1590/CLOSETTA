import { readdirSync, readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { describe, expect, it } from 'vitest';

import {
  EXTERNAL_SETUP_ITEMS,
  FLUTTER_APP_VERSION,
  LATEST_MIGRATION_FILE,
  LATEST_MIGRATION_NUMBER,
  OPS_FEATURES,
  OPS_VERSION,
} from '../src/lib/appMeta';

const testsDir = dirname(fileURLToPath(import.meta.url));
const opsRoot = join(testsDir, '..');
const repoRoot = join(opsRoot, '..');

function readText(path: string): string {
  return readFileSync(path, 'utf8').replace(/\r\n/g, '\n').replace(/\r/g, '\n');
}

/// Dashboard / System に「モックの数字」を出さないための検査。
/// 定数がリポジトリの実態とずれたら失敗する。
describe('appMeta とリポジトリの一致', () => {
  it('FLUTTER_APP_VERSION が pubspec.yaml と一致する', () => {
    const pubspec = readText(join(repoRoot, 'pubspec.yaml'));
    const match = /^version:\s*([0-9]+\.[0-9]+\.[0-9]+)\+/m.exec(pubspec);
    expect(match).not.toBeNull();
    expect(FLUTTER_APP_VERSION).toBe(match?.[1]);
  });

  it('LATEST_MIGRATION_NUMBER が supabase/migrations の最大連番と一致する', () => {
    const files = readdirSync(join(repoRoot, 'supabase', 'migrations')).filter(
      (name) => /^\d{4}_.*\.sql$/.test(name),
    );
    expect(files.length).toBeGreaterThan(0);
    const latest = files.sort().at(-1) ?? '';
    expect(LATEST_MIGRATION_FILE).toBe(latest);
    expect(LATEST_MIGRATION_NUMBER).toBe(latest.slice(0, 4));
  });

  it('OPS_VERSION が package.json と一致する', () => {
    const pkg = JSON.parse(readText(join(opsRoot, 'package.json'))) as {
      version: string;
    };
    expect(OPS_VERSION).toBe(pkg.version);
  });
});

describe('後続 Phase の扱い', () => {
  it('実装済み画面（OPS-1 の3画面 + 通知 + FAQ + 問い合わせ + 障害 + 課金 + AI + リリース + 管理者設定）だけが available', () => {
    const available = OPS_FEATURES.filter((f) => f.status === 'available').map(
      (f) => f.key,
    );
    expect(available.sort()).toEqual([
      'ai',
      'audit',
      'billing',
      'dashboard',
      'faq',
      'incidents',
      'notifications',
      'releases',
      'settings',
      'system',
      'tickets',
    ]);
  });

  it('未実装として残っている画面はない', () => {
    const notImplemented = OPS_FEATURES.filter(
      (f) => f.status === 'not_implemented',
    );
    expect(notImplemented).toEqual([]);
  });
});

describe('外部設定の未確認項目', () => {
  it('Cloudflare Access と本番 migration 適用を未確認として持つ', () => {
    const joined = EXTERNAL_SETUP_ITEMS.join('\n');
    expect(joined).toContain('Cloudflare Access');
    expect(joined).toContain('migration');
    expect(joined).toContain('TOTP');
  });

  it('空にしていない（未確認を消して完了扱いにしない）', () => {
    expect(EXTERNAL_SETUP_ITEMS.length).toBeGreaterThanOrEqual(4);
  });

  it('Phase OPS-5 の未実施項目を持つ', () => {
    const joined = EXTERNAL_SETUP_ITEMS.join('\n');
    expect(joined).toContain('RevenueCat');
    expect(joined).toContain('Sandbox');
    // 自動返金は実装しないことを消さない。
    expect(joined).toContain('自動返金は未実装');
  });

  it('Phase OPS-4 の未実施項目を持つ', () => {
    const joined = EXTERNAL_SETUP_ITEMS.join('\n');
    expect(joined).toContain('INCIDENT_CRON_TOKEN');
    expect(joined).toContain('Remote Status');
  });

  it('Phase OPS-3.1 の未実施項目を持つ', () => {
    const joined = EXTERNAL_SETUP_ITEMS.join('\n');
    expect(joined).toContain('SUPPORT_NOTIFICATION_CRON_TOKEN');
    expect(joined).toContain('process-support-ticket-notifications');
    // Guest へのメール通知は未実装であることを消さない。
    expect(joined).toContain('未実装');
  });
});
