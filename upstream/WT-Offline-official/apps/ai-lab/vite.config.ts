import react from '@vitejs/plugin-react';
import { defineConfig } from 'vite';
import { labApi } from './server/lab-api.ts';

export default defineConfig({
  plugins: [react(), labApi()],
  server: { host: '127.0.0.1', port: 47180, strictPort: false },
});
