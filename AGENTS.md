---
name: AGENTS
description: Fluxo enxuto (Spec Kit) e autoridade de comando dos agentes Triviaiox opcionais no Sinérgica SO. Lido pelo Codex; o Claude Code usa CLAUDE.md.
alwaysApply: false
---

# AGENTS.md — Sinérgica SO

`CLAUDE.md` é a fonte de verdade do fluxo (leia-o). Resumo para agentes que só leem este arquivo:

## Fluxo (E00-S25)
1. **Início:** `CLAUDE.md`, `docs/STATE.md`, e **só a linha da sua story** no ROADMAP:
   `grep -n "E0N-S0N" docs/epics/ROADMAP.md`. Nunca leia o `ROADMAP.md` inteiro. Marque o **owner** antes de codar.
2. **Trivial/bug:** branch → teste que falha → fix → PR. **Feature:** `speckit-specify` (com
   `SPECIFY_FEATURE_DIRECTORY=specs/E0N-S0N-<nome>`) → `speckit-plan` → `speckit-tasks` → `speckit-implement`.
3. **Arquitetural** (schema em produção, integração externa, novo bounded context): ADR antes de implementar + `/revisao-adversarial` antes do PASS.
4. Regras que valem sempre: `.specify/memory/constitution.md` (segurança OS-grade, migrations, DDD, TanStack Query, AC-N).
5. **Fechar:** CI verde (`gh pr checks`, com `db-tests`), linha da story fora do ROADMAP. `Definition-of-Done.md`.
- **Antes do push (E00-S35):** o `pre-push` roda `node scripts/gates-estaticos.mjs` (gates estáticos da CI só nos afetados + numeração de migration e ID de story contra a `origin/main`, com fetch). Vermelho ali = vermelho na CI: corrija, não use `--no-verify`. Migration: pegue `max(origin/main)+1`; story: o próximo ID livre depois de `git fetch`. Fluxo completo no `README.md` ("Validação local antes do push").
- **Rodar local (E00-S36):** tudo que sobe Supabase/Postgres ou fala com ele na VM passa por `scripts/sl/run [--nivel b|c|d] -- <cmd>` (trava anti-produção, ferramentas fixadas de `.tool-versions`, fila da VM em `~/.cache/sl-locks/`). Ex.: `scripts/sl/run --nivel c -- supabase start`, `scripts/sl/run --nivel c -- supabase test db …`; os `rodar-e2e-*.sh` já se reexecutam pelo runner. **`/tmp/sinergica-supabase.lock` deixou de valer**: não use `flock` próprio nem `npx supabase@…` solto. Nunca contorne o shim `supabase`: comando remoto é só humano.
- **Banco local (E00-S37):** mexeu em migration/pgTAP? `pnpm db:b` (o pre-push já roda) valida branch + `origin/main` num Postgres na imagem de produção, em ~20–40 s. Antes de "pronto para merge", `pnpm db:b -- --completo` roda o pgTAP inteiro como a CI.
- **Pronto para merge (E00-S38):** o pre-push só checa o que o push afeta (`tsc --incremental` + `vitest related`, < 60 s). Rode `pnpm selo` diretamente, sem envolver com `scripts/sl/run`, pois o selo já chama o runner em cada etapa. Em seguida, use **`scripts/pr-pronto.sh`** para tirar de draft — nunca `gh pr ready` direto; ele recusa sem o selo do HEAD, com árvore suja ou HEAD não publicado. Teste de componente espera por **estado** (`esperarElemento`/`esperarAte` de `apps/web/src/test-utils/esperar.ts`), não por prazo de relógio: `findBy*`/`waitFor` estouram 1 s com a VM carregada.
- **Integração externa (E00-S40, ADR-1711):** URL base só por `_shared/integracao-url.ts` (nunca URL fixa nova no código). Na pilha local, `pnpm stub` + `INTEGRACOES_STUB_URL`; sem stub a chamada é recusada. Fixture nova em `scripts/sl/stub-fixtures/` sempre fictícia e com teste de contrato.
- **E2E local (E00-S41):** `pnpm e2e:sl subir` (pilha própria `sl-e2e-sinergica`, persistente) e `pnpm e2e:sl rodar -- <spec>` (reset de segundos + Playwright). Não derrube pilha de outro worker; a sua sai com `pnpm e2e:sl derrubar`.
- **Variável de ambiente nova (E00-S42):** Edge Function que lê `Deno.env` nova → entrada em `supabase/functions/env.manifest.json` (origem, descrição; `opcional`/`exigidaQuando` se couber). Flag `VITE_SSO_*` no `netlify.toml`/`.env.example` só se estiver no registro. O gate `env-manifesto` barra o resto.
- **Policy de leitura (E00-S43):** função chamada (direta ou indiretamente) por policy de SELECT/ALL não faz `FOR SHARE/UPDATE`: todo GET do PostgREST é read-only e quebraria com 25006. O gate `policy-readonly` e o pgTAP `E00-S43_leitura_read_only` barram.
- Não invoque skills de processo pesadas (brainstorming, planos longos, subagentes) em pedido comum. Rode teste focado; suíte cheia só no fim (`pnpm run ci:local`).

## Autoridade de comando (respeitar)
- **Só `@devops` ou humano:** `git push`, `git push --force`, `gh pr create/merge`, CI/CD, release. Nunca push em `main`: branch → PR.
- **`@dev`:** git **local** (`add/commit/status/branch/checkout/merge/stash/diff/log`); não altera AC/escopo da spec.
- **`@architect`:** decisões de arquitetura e ADR; delega DDL a `@data-engineer` (schema, migrations, RLS, query).

## Personas Triviaiox (opcionais, sob demanda)
Não fazem parte do caminho padrão. Use quando a tarefa pedir o especialista:
`@pm`, `@po`, `@sm`, `@analyst`, `@architect`, `@data-engineer`, `@dev`, `@qa`, `@security`,
`@reliability`, `@prompt-engineer` (feature com LLM: evals, injection, ver `ia/`), `@ux-design-expert`,
`@devops`, `@squad-creator`, `@triviaiox-master`.
Definições: `.claude/commands/TRIVIAIOX/agents/` (Claude Code) · `.codex/agents/` (Codex).
Ajustes da Trivia: `squads/trivia-os/`, nunca no core `.triviaiox-core/`.

## Skills (`.claude/skills/`)
`speckit-*` (fluxo de feature) · `/revisao-adversarial` · `/clarificar` (afiar spec ambígua) · `/handoff` (pausar/retomar via `docs/STATE.md`).
Skills antigas (`nova-feature`, `validar`, `revisar-pr`, `auditar`): `docs/_arquivo/skills/`.

## graphify
`graphify-out/graph.json` existe: para pergunta de código use `graphify query "<pergunta>"` (ou `path`/`explain`) antes de grep bruto. Após alterar código: `graphify update .`.
