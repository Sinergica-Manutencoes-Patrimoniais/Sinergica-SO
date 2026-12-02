import { defineConfig } from "@playwright/test";
import base from "./playwright.config";

// E01-S193 (fatia S1): Backlog de escopo ligado SÓ no ambiente E2E local. Mesma trava de produção,
// mesmo dev server e mesmo login da suíte padrão (`playwright.config.ts`); muda só que as flags do
// Backlog sobem ligadas e que roda apenas o spec do Backlog. Os gates do banco abrem pelo
// `e2e-infra/seed-backlog-e2e.sql`, aplicado por `e2e-infra/rodar-e2e-backlog.sh`.
// Em produção nada disso vale: flags fora do netlify.toml, gates fechados (runbook de ativação).
export const FLAGS_BACKLOG_E2E = {
  VITE_SSO_PENDENCIAS_TECNICAS_ENABLED: "true",
  VITE_SSO_BACKLOG_COMPOSICAO_ENABLED: "true",
  VITE_SSO_DIVIDIR_BACKLOG_ENABLED: "true",
  VITE_SSO_PROMOVER_BACKLOG_CHAMADO_ENABLED: "true",
  VITE_SSO_KANBAN_BACKLOG_ESCOPO_ENABLED: "true",
  VITE_SSO_CLIENTE360_BACKLOG_ESCOPO_ENABLED: "true",
  // S3: criar a OS a partir do Chamado em Demanda (1037/1861) — sem ela, o PCM arrasta o card para
  // Planejamento e o painel só diz "não ativado".
  VITE_SSO_CRIAR_OS_CHAMADO_ENABLED: "true",
  // S4a: devolver OS em Planejamento (sem Auvo) a Demanda.
  VITE_SSO_DEVOLVER_OS_DEMANDA_ENABLED: "true",
  // S4b: devolver ao Backlog o escopo do Chamado em Demanda (T6).
  VITE_SSO_DEVOLVER_DEMANDA_BACKLOG_ENABLED: "true",
  // S4b: a lista "Composições de Backlog" só carrega pelo ranking consistente (a RPC sem ranking,
  // sso_listar_composicoes_backlog/0377, não tem grant para authenticated). Sem ela, "Liberar
  // escopo" não é alcançável pela tela.
  VITE_SSO_RANKING_BACKLOG_CONSISTENTE_ENABLED: "true",
} as const;

if (!process.env.E2E_BACKLOG_CLIENTE_ID) {
  throw new Error(
    "[E2E] rode pelo e2e-infra/rodar-e2e-backlog.sh (E2E_BACKLOG_CLIENTE_ID ausente)",
  );
}

const servidor = Array.isArray(base.webServer) ? base.webServer[0] : base.webServer;
if (!servidor) throw new Error("[E2E] playwright.config.ts sem webServer");

export default defineConfig({
  ...base,
  testIgnore: [],
  testMatch:
    /backlog-(escopo-compor|planejar-demanda|devolver-os-demanda|devolver-demanda-backlog)\.spec\.ts/, // o projeto "setup" mantém o próprio testMatch
  webServer: { ...servidor, env: { ...servidor.env, ...FLAGS_BACKLOG_E2E } },
});
