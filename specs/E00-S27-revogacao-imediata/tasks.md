---
name: tasks
description: Decomposição e gates de E00-S27. Puxe ao implementar.
alwaysApply: false
---

# Tasks — E00-S27 · Revogação imediata de acesso

Detalhe técnico em `plan.md`. **Tier arquitetural (segurança)**: ADR antes de implementar, `/revisao-adversarial` antes do PASS.

## Plano

| # | Task | Cobre AC | Gate (comando) | Status |
|---|------|----------|----------------|--------|
| 1 | Inventário: `jwt_version`/`versao_sessao` (zero ocorrência) + achar o precedente `0234`/E01-S184 | — | relatório na ADR | **done** — ADR-1691 |
| 2 | ADR do mecanismo (releitura ao vivo, não versão de sessão) | — | revisão humana | **done** — `docs/adr/1691-revogacao-imediata-generaliza-s184.md` |
| 3 | Migration: `config.sso_acesso_atual` (generaliza `0234`) + `sso_revogar_usuario`/`sso_reativar_usuario` auditados | AC-1, AC-3, AC-6 | `npx supabase@2.114.0 test db supabase/tests/E00-S27_*.test.sql` | **done** — `1859_E00-S27_revogacao_imediata.sql` |
| 4 | pgTAP: mesma sessão perde e recupera acesso, módulo e RPC sensível, sem novo login | AC-1, AC-4, AC-7 | idem | **done** — 13 assertions |
| 5 | Guarda de CI: policy nova sem releitura ao vivo | AC-8 | `node scripts/check-revogacao-coberta.mjs` | **done** — step novo em `ci.yml` |
| 6 | `/revisao-adversarial` | — | sem achado alto/médio | **done** — achado corrigido: autorrevogação travava `sso_reativar_usuario`; bloqueada (`nao_pode_revogar_a_si_mesmo`) |
| 7 | Alcance no front: UI de revogar/reativar | AC-F1→AC-F5 | `cd apps/web && pnpm vitest run src/features/pcm/interfaces/capacidades-sso` | **done** — seção nova em `CapacidadesWorkspace.tsx`, 24/24 testes verdes |

## Definition of Done

- pgTAP prova negado com token válido após revogação, e permitido antes (SC-001). **Feito.**
- Dois dispositivos perdem acesso no mesmo evento (SC-002). **Estrutural** — a checagem é por `usuario_id`, nunca por sessão; não há conceito de "dispositivo" a vazar.
- Nenhuma borda sensível nova sem verificação (SC-003). **Gate de CI criado**, escopado a partir desta migration — retrofit do histórico fica como dívida consciente (ver ADR).
- SEC-004 sai de `docs/SECURITY_DEBT.md` quando a dívida for considerada fechada — **pendente**, task 8.
- ADR escrita; `/revisao-adversarial` sem achado alto/médio aberto.

## Pendência explícita

- **Retrofit de RLS policy antiga** fora das 5 tabelas do `0234` — universo desconhecido, sem inventário próprio nesta story. Candidato a story dedicada se o Fabrício pedir auditoria completa.

| 8 | Atualizar `docs/SECURITY_DEBT.md` (SEC-004) | — | revisão humana | **done** |

## Parte 2 — sessão cai e JWT válido é negado (caso ADM-01, 01/12/2026)

Achado do caderno do Fabrício: a parte 1 não encerrava a sessão e a maioria das policies segue confiando em `auth.jwt()`. Decisão em `docs/adr/1707-revogacao-encerra-sessao-e-gate-por-request.md`.

| # | Task | Cobre AC | Gate (comando) | Status |
|---|------|----------|----------------|--------|
| 9 | ADR-1707 (gate pre-request + encerramento por trigger, não Admin API) | — | revisão humana | **done** |
| 10 | Migration `1922`: carimbo `sessoes_revogadas_em`, trigger apaga `auth.sessions`, trava de UPDATE cru, `public.sso_verificar_sessao` como `pgrst.db_pre_request` | AC-1, AC-2, AC-3, AC-6, AC-7 | `npx supabase@2.114.0 test db supabase/tests/E00-S27_encerra_sessao_gate_request.test.sql` | **done** — 20/20 |
| 11 | Front: `fetch` do client reconhece 401 `sessao_revogada`; `AuthProvider` derruba a sessão local, limpa cache e explica no login | AC-1, AC-5 | `cd apps/web && pnpm vitest run src/lib/sessao-revogada.test.ts src/app/auth-cache-seguranca.test.tsx` | **done** |
| 12 | Prova HTTP + Chromium em stack local, com contraprova (gate desligado → falha detectada) | AC-1, AC-2, AC-3, AC-7 | `node apps/web/e2e/e00-s27-revogacao/jornada.mjs` (variáveis no cabeçalho) | **done** — 21/21; sem gate: 15/21 |
| 13 | Revisão adversarial (PASS, sem alto/médio) — incorporados: pgTAP confere o `pgrst.db_pre_request` do `authenticator`; gate falha fechado para JWT com `user_role` sem linha em `config.usuarios`; login de desativado mostra a mensagem de revogado e encerra a sessão nova no servidor (`signOut` global); runbook `runbooks/revogacao-sessao.md` | AC-1, AC-7 | pgTAP acima (23) + `pnpm vitest run src/features/auth src/app/auth-cache-seguranca.test.tsx` | **done** |

Cliente-síndico: mesma regra, nada além. Síndico ativo não muda; síndico desativado perde a sessão.
Pendência que fica: Storage e Realtime fora do gate (SEC-004).

## Rastreabilidade AC→task (completa)

Todas as ACs desta story estão cobertas pelas tasks acima; lista literal pra ferramenta de auditoria (`eval:spec`), que não expande faixa ("AC-1 a AC-4"): AC-1, AC-2, AC-3, AC-4, AC-5, AC-6, AC-7, AC-8.
