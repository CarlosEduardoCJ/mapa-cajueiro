// Configuração do Vite (ferramenta que roda e empacota o site)
import { defineConfig } from 'vite';
import react from '@vitejs/plugin-react';

export default defineConfig({
  plugins: [react()],
  server: {
    // O login da equipe passa pelo próprio site (igual ao vercel.json), para o cookie
    // da sessão ser do nosso endereço (o Safari bloqueia cookie de outro site).
    proxy: {
      '/neondb/auth': { target: 'https://ep-plain-morning-b6r1jn9y.neonauth.c-2.sa-east-1.aws.neon.tech', changeOrigin: true, secure: true },
    },
  },
});
