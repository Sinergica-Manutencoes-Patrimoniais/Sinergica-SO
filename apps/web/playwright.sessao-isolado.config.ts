import { fileURLToPath } from "node:url";
import { defineConfig, devices } from "@playwright/test";
import { lerFlagsDeProducao } from "./e2e-infra/flags-producao";
import { PROJECT_REF_PRODUCAO, verificarBancoE2E } from "./e2e-infra/guarda-banco";

// E00-S47 — sessão e CSP, ponta a ponta, SÓ contra Supabase LOCAL (mesma trava da suíte E2E).
// Diferente da suíte padrão (dev server do Vite, que precisa de script inline do React Refresh),
// aqui roda o BUILD de produção servido pelo `vite preview`; o spec aplica a CSP do netlify.toml
// em cada documento. Variáveis: VITE_SUPABASE_URL, VITE_SUPABASE_ANON_KEY,
// SESSAO_SERVICE_KEY (cria atores pela Admin API local) e SESSAO_DB_CONTAINER (psql local).
// Como rodar: apps/web/e2e-isolado/sessao-csp.spec.ts (cabeçalho).
verificarBancoE2E({
  url: process.env.VITE_SUPABASE_URL,
  chaveAnon: process.env.VITE_SUPABASE_ANON_KEY,
  refsPermitidos: undefined,
});

const PORTA = Number(process.env.E2E_PORTA ?? 56481);
const BASE_URL = `http://127.0.0.1:${PORTA}`;
const DIST = "node_modules/.cache/sessao-csp-dist";

export default defineConfig({
  testDir: "./e2e-isolado",
  testMatch: "sessao-csp.spec.ts",
  outputDir: "node_modules/.cache/sessao-csp-playwright",
  reporter: "list",
  workers: 1,
  timeout: 60_000,
  use: {
    ...devices["Desktop Chrome"],
    baseURL: BASE_URL,
    trace: "retain-on-failure",
    launchOptions: {
      args: [`--host-resolver-rules=MAP ${PROJECT_REF_PRODUCAO}.supabase.co ~NOTFOUND`],
    },
  },
  webServer: {
    command: `pnpm exec vite build --outDir ${DIST} --emptyOutDir && pnpm exec vite preview -c vite.sessao-isolado.config.ts --outDir ${DIST} --host 127.0.0.1 --port ${PORTA} --strictPort`,
    url: BASE_URL,
    reuseExistingServer: false,
    timeout: 300_000,
    env: {
      ...lerFlagsDeProducao(fileURLToPath(new URL("../../netlify.toml", import.meta.url))),
      VITE_SUPABASE_URL: process.env.VITE_SUPABASE_URL as string,
      VITE_SUPABASE_ANON_KEY: process.env.VITE_SUPABASE_ANON_KEY as string,
    },
  },
});
