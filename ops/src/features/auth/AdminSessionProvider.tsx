import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { useQueryClient } from '@tanstack/react-query';

import { fetchAdminContext } from '../../lib/adminApi';
import { getSupabase } from '../../lib/supabase';
import type { OpsErrorCode } from '../../lib/errors';
import {
  AdminSessionContext,
  type AdminSession,
  type AdminSessionState,
} from './adminSession';

export function AdminSessionProvider({
  children,
}: {
  children: React.ReactNode;
}) {
  const [state, setState] = useState<AdminSessionState>({ status: 'loading' });
  const [sessionStartedAt, setSessionStartedAt] = useState<string | null>(null);
  const [lastRefreshedAt, setLastRefreshedAt] = useState<string | null>(null);
  const queryClient = useQueryClient();
  const mounted = useRef(true);

  useEffect(() => {
    mounted.current = true;
    return () => {
      mounted.current = false;
    };
  }, []);

  const refresh = useCallback(async () => {
    const result = await fetchAdminContext();
    if (!mounted.current) return;
    setLastRefreshedAt(new Date().toISOString());
    switch (result.status) {
      case 'ok':
        setState({ status: 'admin', context: result.context });
        break;
      case 'unauthenticated':
        setState({ status: 'signed_out' });
        break;
      case 'forbidden':
        setState({ status: 'forbidden' });
        break;
      case 'error':
        setState({ status: 'error', code: result.code as OpsErrorCode });
        break;
    }
  }, []);

  const signOut = useCallback(async () => {
    const supabase = getSupabase();
    if (supabase !== null) {
      await supabase.auth.signOut();
    }
    // 全キャッシュ破棄（他管理者の端末で残像が出ないようにする）。
    queryClient.clear();
    if (!mounted.current) return;
    setSessionStartedAt(null);
    setLastRefreshedAt(null);
    setState({ status: 'signed_out' });
  }, [queryClient]);

  useEffect(() => {
    void refresh();
    const supabase = getSupabase();
    if (supabase === null) return;
    const { data } = supabase.auth.onAuthStateChange((_event, session) => {
      setSessionStartedAt(
        session ? new Date().toISOString() : null,
      );
      void refresh();
    });
    return () => data.subscription.unsubscribe();
  }, [refresh]);

  const value = useMemo<AdminSession>(
    () => ({ state, refresh, signOut, sessionStartedAt, lastRefreshedAt }),
    [state, refresh, signOut, sessionStartedAt, lastRefreshedAt],
  );

  return (
    <AdminSessionContext.Provider value={value}>
      {children}
    </AdminSessionContext.Provider>
  );
}
