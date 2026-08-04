import { defineConfig } from 'vitest/config';
import react from '@vitejs/plugin-react';

// CLOSETTA Ops のビルド設定。
//
// 重要: envPrefix は既定の 'VITE_' のままにする。
// これを緩めると SUPABASE_SERVICE_ROLE_KEY 等がバンドルへ混入しうる。
export default defineConfig({
  plugins: [react()],
  server: { port: 5173 },
  build: { outDir: 'dist', sourcemap: false },
  test: {
    environment: 'jsdom',
    globals: false,
    include: ['tests/**/*.test.{ts,tsx}'],
    setupFiles: ['./tests/setup.ts'],
    restoreMocks: true,
  },
});
