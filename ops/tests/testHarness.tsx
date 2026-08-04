import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { MemoryRouter } from 'react-router';
import { vi } from 'vitest';

import { AdminSessionContext, type AdminSession, type AdminSessionState } from '../src/features/auth/adminSession';
import type { AdminContext } from '../src/types/admin';

export function makeContext(overrides: Partial<AdminContext> = {}): AdminContext {
  return {
    userId: '11111111-2222-3333-4444-555555555555',
    displayName: 'Owner',
    role: 'owner',
    isActive: true,
    aal: 'aal2',
    mfaRequired: false,
    permissions: ['dashboard.read', 'audit.read', 'system.read'],
    serverTime: '2026-08-04T00:00:00Z',
    ...overrides,
  };
}

export function makeSession(
  state: AdminSessionState,
  overrides: Partial<AdminSession> = {},
): AdminSession {
  return {
    state,
    refresh: vi.fn(async () => undefined),
    signOut: vi.fn(async () => undefined),
    sessionStartedAt: '2026-08-04T00:00:00.000Z',
    lastRefreshedAt: '2026-08-04T00:00:10.000Z',
    ...overrides,
  };
}

export function makeQueryClient(): QueryClient {
  return new QueryClient({
    defaultOptions: { queries: { retry: false, gcTime: 0 } },
  });
}

/// テスト用のプロバイダ一式。
export function Harness({
  session,
  initialEntries = ['/'],
  queryClient,
  children,
}: {
  session: AdminSession;
  initialEntries?: string[];
  queryClient?: QueryClient;
  children: React.ReactNode;
}) {
  return (
    <QueryClientProvider client={queryClient ?? makeQueryClient()}>
      <MemoryRouter initialEntries={initialEntries}>
        <AdminSessionContext.Provider value={session}>
          {children}
        </AdminSessionContext.Provider>
      </MemoryRouter>
    </QueryClientProvider>
  );
}
