---
name: tasks
description: Decomposição e gates de E00-S47 (lacunas de sessão). Puxe ao implementar.
alwaysApply: false
---

# Tasks — E00-S47 · Lacunas de sessão

| # | Task | AC | Gate (comando) | PR | Status |
|---|------|----|----------------|----|--------|
| 1 | Migration 1947: gate com sessão viva e claims vigentes pelo hook; `sso_claims_vigentes()` com falha fechada | AC-1, AC-2, AC-3, AC-8 | pgTAP `E00-S47_gate_sessao_viva_claims` + `E00-S27_*` | A | done |
| 2 | Compatibilidade com o front da `origin/main` (sem código de erro novo) | AC-4 | Playwright `playwright.sessao-isolado.config.ts` com `SESSAO_APP_ANTIGO` | A | done |
| 3 | Front: encerramento preso à credencial (conta + sessão), sem retry; evento `storage` entre abas | AC-6 | vitest `sessao-revogada`, `auth-cache-seguranca`, `features/auth` | A | done |
| 4 | CSP gerada no build (`dist/_headers`, origem exata do Supabase), sem inline/eval | AC-7 | vitest `csp.test.ts` + Playwright isolado | A | done |
| 5 | `claimsVigentes(req)` nas 24 Edge Functions | AC-5 | Deno `auth.claims-vigentes.integration.test.ts` | B | done |
| 6 | Publicação em duas etapas com smoke entre elas (runbook `revogacao-sessao.md`) | AC-1, AC-5 | smoke do runbook em produção | A → B | em andamento |
