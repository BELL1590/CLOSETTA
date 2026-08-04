import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { BrowserRouter } from 'react-router';

import { AdminSessionProvider } from '../features/auth/AdminSessionProvider';
import { AppRoutes } from '../routes/routes';

export function createOpsQueryClient(): QueryClient {
  return new QueryClient({
    defaultOptions: {
      queries: {
        retry: false,
        refetchOnWindowFocus: false,
        // 管理データを長く保持しない（ログアウト時は clear() でも破棄する）。
        gcTime: 5 * 60_000,
      },
    },
  });
}

export function App({ queryClient }: { queryClient?: QueryClient }) {
  const client = queryClient ?? createOpsQueryClient();
  return (
    <QueryClientProvider client={client}>
      <BrowserRouter>
        <AdminSessionProvider>
          <AppRoutes />
        </AdminSessionProvider>
      </BrowserRouter>
    </QueryClientProvider>
  );
}
