# Sinérgica SO

Sistema operacional completo da **Sinérgica Manutenções Patrimoniais** (Campinas/SP) — empresa de
manutenção predial que atende condomínios residenciais e comerciais. Centraliza desde a captação
comercial até a execução técnica em campo, faturamento e prestação de contas ao cliente.

> Status: **casca (Mês 1)** · Desenvolvido pela **Trívia Studio** seguindo o **Padrão SO v3** (SDD + Triviaiox).
> Contexto completo em [`CLAUDE.md`](CLAUDE.md), [`docs/PROJECT.md`](docs/PROJECT.md) e [`docs/STATE.md`](docs/STATE.md).

## O que é

O **PCM** (Planejamento e Controle de Manutenção) é o núcleo operacional e o *system of record* da
operação. O **Auvo** é o braço de campo insubstituível (app móvel dos técnicos — check-in GPS,
fotos, checklist, assinatura offline). O Sinérgica SO integra os dois e adiciona os módulos de
comercial, financeiro, atendimento via IA, marketing, growth, gestão e portal do cliente.

## Bounded contexts (9 módulos)

| # | Contexto | Feature | Descrição | Schema Postgres |
|---|----------|---------|-----------|-----------------|
| 1 | PCM / Operação | `pcm` | Chamados, backlog GUT, visitas, preventivo, inspeções, relatórios diário/mensal, laudos SPDA | `pcm` |
| 2 | Atendimento (IA/Zé) | `atendimento` | Agente Zé no WhatsApp — porta única de chamados; fila + detecção determinística | `atendimento` |
| 3 | Comercial | `comercial` | CRM, funil de prospects, propostas, contratos mensais | `comercial` |
| 4 | Financeiro | `financeiro` | Faturamento, contas a receber, custo por OS, rentabilidade por contrato | `financeiro` |
| 5 | Operação & Estoque | `operacao` | Catálogo de materiais, estoque, custo de MO+materiais, Volante | `estoque` |
| 6 | Marketing | `marketing` | Conteúdo multicanal, automação de publicações | `marketing` |
| 7 | Growth | `growth` | Análise Meta Ads / Google Ads, atribuição de leads | `growth` |
| 8 | Gestão (Cockpit) | `gestao` | Dashboards, SLA, produtividade, rentabilidade — views sobre os outros schemas | (views) |
| 9 | Área do Cliente | `area-cliente` | Portal do síndico — chamados, relatórios, histórico | (views `pcm`) |

Detalhes de arquitetura e context-map em [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md).

## Papéis de usuário

| Papel | Acesso |
|-------|--------|
| `superadmin` | Acesso total; configura Agente Zé, integrações, usuários |
| `supervisor` | Operacional — clientes, chamados, backlog, visitas, propostas, relatórios, planos |
| `colaborador` | Restrito — leitura geral + escrita no próprio (OS onde é responsável, inspeções) |
| `cliente-sindico` | WhatsApp (Zé) + Portal (Área do Cliente) — só dados do próprio condomínio |

## Stack

| Camada | Tecnologia |
|--------|-----------|
| Frontend | React 19 · Vite 5 · TypeScript 5 (strict) · Tailwind CSS 3 · TanStack Router/Query |
| Backend | Supabase (Postgres + Edge Functions Deno + Storage) |
| Deploy | Netlify (SPA) |
| LLM | OpenRouter — Gemini 2.5 Flash (Agente Zé) · Claude (laudos, propostas) |
| WhatsApp | Evolution API (Cloudfy) |
| Campo | Auvo (app técnicos — integração bidirecional via API + webhooks) |
| Monorepo | pnpm workspaces + Turborepo |
| Qualidade | Biome (lint/format) · Vitest · dependency-cruiser · Squawk · Lefthook · Conventional Commits |

## Estrutura do repositório

```
apps/web/src/
  app/                  → bootstrap, rotas, layout
  features/<dominio>/   → domain/ · application/ · infrastructure/ por bounded context
  config/               → env, feature flags
  lib/                  → helpers (log, http/problem, etc.)
packages/
  config/ database/ shared/ ui/   → compartilhado entre features/domínios
supabase/
  migrations/, functions/          → schema por domínio, RLS FORCE, audit.* append-only
docs/                    → PROJECT.md, ARCHITECTURE.md, STATE.md, glossário, ADRs
docs/epics/ROADMAP.md    → épicos e stories, com owner de cada uma
specs/                   → spec.md + tasks.md por feature (fonte de verdade da implementação)
seguranca/               → baseline OS-grade, threat model
runbooks/, observabilidade/  → operação e monitoramento
```

## Como rodar localmente

```bash
pnpm install
cp .env.example .env.local   # preencha Supabase, Evolution API, OpenRouter, Auvo
pnpm dev                     # apps/web em modo desenvolvimento
```

Scripts úteis (raiz do monorepo):

```bash
pnpm build              # build de todos os apps/packages (Turborepo)
pnpm test                # testes (Vitest, via Turborepo)
pnpm typecheck            # checagem de tipos
pnpm lint                 # Biome check
pnpm format               # Biome format --write
pnpm audit:esteira        # audita integridade da esteira SDD (specs/docs)
pnpm eval:spec             # avalia fidelidade spec ↔ código
pnpm nova-story            # scaffold de nova story
pnpm gates                 # gates estáticos da CI, só os afetados pela branch (o mesmo do pre-push)
pnpm gates --tudo          # todos os gates estáticos
pnpm ci:local              # gate completo sob demanda (gates + biome + typecheck + build + testes)
```

### Validação local antes do push (E00-S35)

O `pre-push` (lefthook, instalado no `pnpm install`) roda em paralelo, antes de o código sair:

| Comando | O que pega | Quando |
|---|---|---|
| `biome check` | lint/format dos arquivos do push | sempre |
| `turbo typecheck test --filter=...[origin/main]` | tipos e testes dos pacotes afetados | sempre |
| `node scripts/gates-estaticos.mjs` | os gates estáticos da CI: 9 de design, data civil, flags `VITE_SSO_*`, esteira, fidelidade spec→código, Mermaid, revogação, `lint-migrations`, Edge Functions, API de domínio, MCP | só os que o diff da branch (desde a merge-base com a `origin/main`) afeta; cada um mostra o tempo, e o total sai no fim (meta < 60 s) |
| `check-migrations-numeracao` (dentro dos gates) | migration nova com número **duplicado** na `origin/main`, **≤ maior número da main** ou com **buraco** na própria branch; sai com o `git mv` sugerido | sempre (faz `git fetch` da `origin/main`) |
| `check-story-id` (dentro dos gates) | ID de story que a branch registrou e outra branch já registrou na `origin/main` desde a merge-base (ROADMAP, `specs/`, nome de migration) | sempre |
| `gitleaks` | segredo no histórico | se instalado |

Sem rede, os checks contra a main usam a cópia local da `origin/main` e avisam. A CI roda os
mesmos scripts (job `qualidade`), então o vermelho do push é o vermelho do PR. `db-tests` (pgTAP
com Docker) continua só na CI.

### Ferramentas fixadas e trava anti-produção (E00-S36)

```bash
pnpm ferramentas                       # baixa Supabase CLI, deno e gitleaks nas versões de .tool-versions
scripts/sl/run -- supabase status      # qualquer comando local passa pelo runner
scripts/sl/run --nivel b -- <comando>  # nível com container: entra na fila da VM
```

- **`.tool-versions`** fixa as versões da CI (Supabase CLI 2.114.0, gitleaks 8.18.4, deno 2.x). Os
  binários vão para `~/.cache/sl-tools/<ferramenta>/<versão>/`, baixados do release oficial com o
  SHA-256 conferido; nada é instalado no sistema. Com o deno instalado, o pre-push roda `deno check`
  e `deno test` **só das Edge Functions afetadas** (`_shared` ou `deno.json` mudou → todas); com o
  gitleaks, varre os commits do push.
- **`scripts/sl/run`** é a porta de entrada de tudo que roda local: (1) recusa o ambiente que tiver
  `SUPABASE_ACCESS_TOKEN`, `SUPABASE_DB_PASSWORD`, qualquer valor com o ref de produção (inclusive
  dentro da chave anon) ou URL de banco/API não local; (2) põe na frente do PATH as ferramentas fixadas
  e o **shim `supabase`**, que recusa `db push`, `functions deploy`, `secrets`, `migration repair`,
  `link`, `--linked`, `--db-url` remoto e os subcomandos que usam o projeto vinculado por padrão
  (`db dump`, `inspect`, `gen`… sem `--local`); só um humano num terminal libera, com
  `SL_PERMITIR_REMOTO=1`; (3) nos níveis com container (`--nivel b|c|d`), espera vaga no **semáforo
  global da VM** (2 por vez, todos os projetos, `~/.cache/sl-locks/`), na trava do projeto e em
  memória livre ≥ 3 GB, por até 15 min, e aborta com mensagem em vez de seguir sem trava; (4) roda
  com prioridade baixa (`nice`, `ionice`).
- **Trava única:** subir/derrubar a pilha (`supabase start/stop/db reset/test db`), E2E e o nível b
  passam todos pelo runner (`scripts/sl/run --nivel c -- supabase start`). A trava ad hoc
  `/tmp/sinergica-supabase.lock` deixou de valer.

### Integrações externas na pilha local: stub único (E00-S40, ADR-1711)

```bash
pnpm stub                                        # 127.0.0.1:57490; GET /__calls, POST /__programar
scripts/sl/stub-container.sh <project_id>        # para o edge-runtime: container na rede da pilha
                                                 # → INTEGRACOES_STUB_URL=http://sl-stub-<project_id>:57490
```

O edge-runtime não alcança um stub no host (o UFW da VM recusa conexão de container para o host);
por isso, com Edge Functions locais, use o `stub-container.sh`.

- As Edge Functions decidem a URL base de Auvo, Mercado Pago, Resend, OpenRouter e Meta num ponto só
  (`supabase/functions/_shared/integracao-url.ts`). Com Supabase **local**, `INTEGRACOES_STUB_URL`
  (ex.: `http://host.docker.internal:57490`) manda tudo para o stub; **sem ela a chamada é recusada**
  antes do `fetch` (dado fictício não sai da máquina), salvo `INTEGRACOES_REAIS_LOCAL=1`. Em
  produção a variável é ignorada.
- O stub responde com fixtures **fictícias** (`scripts/sl/stub-fixtures/<integração>.json`), grava
  cada chamada com a credencial mascarada (`GET/DELETE /__calls`) e aceita programar a próxima
  resposta de uma rota (`POST /__programar`, para cenário de erro ou JSON da IA).
- Testes de contrato (`supabase/functions/_shared/integracoes-contrato.test.ts`) passam o cliente
  real de cada integração pelo stub, no `deno test` da CI. Mudança de formato vista em produção vira
  fixture nova + teste.

### Pilha E2E enxuta e persistente — nível c (E00-S41)

```bash
pnpm e2e:sl subir                       # massa E2E (seed-e2e.sql); ~40 s com a referência do nível b em cache
pnpm e2e:sl subir --massa caderno --jornadas backlog,visita --edge   # massa do caderno + Edge Functions + stub
pnpm e2e:sl rodar -- e2e/chamados.spec.ts   # reset para o snapshot + suíte Playwright nesta pilha
pnpm e2e:sl reset                       # volta ao estado pós-massa (4–13 s)
pnpm e2e:sl auvo-retorno "Título" [chamado_id]   # simulador do Auvo do caderno, nesta pilha
pnpm e2e:sl chamadas                    # o que as Edge Functions mandaram para o stub (--edge)
pnpm e2e:sl status | derrubar [--tudo]
```

- Projeto `sl-e2e-sinergica`, portas 575xx: não colide com o caderno (`sso-caderno`, 574xx), com o
  nível b (573xx) nem com a pilha padrão. Só mexe no que tem o rótulo dele.
- Banco: clona a referência do nível b (migrations da `origin/main`, imagem de produção, `pg_cron`
  desligado) e aplica só as migrations novas da branch, sobre o merge sintético com a main.
- Enxuto: sem studio, realtime, imgproxy, logflare, vector, supavisor, postgres-meta; edge-runtime só
  com `--edge`, e aí com o stub das integrações (E00-S40) na rede da pilha e credenciais fictícias.
  Memória e CPU limitadas por container (`LIMITES` em `scripts/sl/e2e.mjs`); em uso, ~520 MiB.
- Persistente: `subir` com a pilha de pé não recria (`--recriar` força). Logo depois da massa, o
  volume do banco vira um **snapshot**; `reset` e `rodar` restauram dele, sem reaplicar migration nem massa.
- A massa, os gates e o simulador do Auvo vêm de `apps/web/e2e-infra/caderno/` (só leitura): o
  `subir-caderno-local.sh` continua sendo o do caderno.

### O que roda na CI, por PR e por agenda (E00-S44)

| Quando | O quê |
|---|---|
| todo PR | gates estáticos, Biome, typecheck/test/build **afetados**, `deno check`/`deno test` só das **Edge Functions afetadas** (`scripts/deno-afetadas.mjs`; `_shared`, `deno.*` ou arquivo de `apps/web/src` que uma função importa → todas), migrations, `db-tests` |
| PR que muda `pnpm-lock.yaml` | `pnpm audit --prod --audit-level=high` |
| todo dia, 06:00 (`auditoria-dependencias.yml`) | `pnpm audit` da main; advisory high/critical abre ou atualiza uma issue (e fecha quando some) |
| toda noite, 02:30 (`noturno.yml`) | migrations do zero na imagem do Postgres de produção + pgTAP inteiro + checks front × banco; suíte E2E inteira contra Supabase local. Vermelho abre ou atualiza uma issue |

### Pre-push rápido e selo antes do ready (E00-S38)

- **pre-push** (`scripts/pre-push-rapido.mjs`): `tsc --noEmit --incremental` só dos pacotes afetados
  (o `.tsbuildinfo` fica em `<pacote>/node_modules/.cache/` e tem cópia em `~/.cache/sl-tsc/` para
  semear worktree nova) + `vitest related` com os arquivos do push. Medido: `tsc` do `apps/web` 99 s
  do zero, 15 s incremental; `vitest related` de um arquivo 23 s. Mudança de dependência/config
  recompila tudo e deixa os testes para o selo.
- **selo** (`pnpm selo`): a bateria da CI na VM — gates `--tudo`, Biome com baseline, typecheck,
  testes e build afetados, arquitetura, prévia fora do bundle e, se a branch mexe em `supabase/`, o
  nível b com o pgTAP inteiro. Rode `pnpm selo` diretamente, sem envolver com `scripts/sl/run`.
  O selo já chama o runner em cada etapa e grava o SHA do HEAD em `.git/sinergica-selo`.
- **`scripts/pr-pronto.sh`** tira o PR de draft só com o selo do HEAD, árvore limpa e HEAD publicado.
- **Paralelismo pela carga**: `scripts/sl/run` exporta `SL_WORKERS` (núcleos livres / 2, mínimo 1);
  vitest e turbo usam esse valor. Com load ≥ núcleos, 1 worker e uma tarefa por vez.
- **Teste sob carga**: `findBy*`/`waitFor` desistem após 1 s de relógio; com a VM carregada a
  cadeia de dados mockados não termina a tempo e o teste falha sem defeito. Use
  `esperarElemento(() => screen.queryBy…)` / `esperarAte(cond)` de `apps/web/src/test-utils/esperar.ts`
  (avançam o loop de eventos até o estado valer, sem prazo de relógio). Não aumente timeout.
  Para reproduzir sem afetar a VM: `taskset -c 0 pnpm exec vitest run <arquivos> --maxWorkers=5`
  (5 workers num núcleo só). **Nunca** gere carga sintética na máquina inteira.

### Banco local incremental — nível b (E00-S37)

```bash
pnpm db:b                                   # = scripts/sl/run --nivel b -- node scripts/sl/db.mjs
pnpm db:b -- --completo                     # pgTAP inteiro (como o job db-tests da CI), ~80 s a mais
pnpm db:b -- --manter                       # deixa o banco de pé em 127.0.0.1:57322
pnpm db:b -- --do-zero                      # aplica a árvore mesclada inteira (migration renumerada)
```

O `pre-push` roda isso sozinho quando o push mexe em `supabase/migrations/**`, `supabase/tests/**`
ou em `capacidades-sso.ts`. Passos:

1. **merge sintético** (`git merge-tree --write-tree origin/main HEAD`): valida a branch **junto com a
   main**, que é onde as colisões aparecem. Conflito → para.
2. **referência**: volume Docker com todas as migrations da `origin/main` aplicadas na **imagem do
   Postgres de produção** (`supabase-postgres` em `.tool-versions`), com o `pg_cron` desligado,
   identificado pelo hash do conteúdo das migrations + CLI + imagem. Existe → reusa. A main só
   ganhou migrations → parte da referência anterior e aplica o delta (~17 s). Senão, do zero (~2 min).
   Ficam as 3 mais recentes em `~/.cache/sl-db/sinergica/`.
3. clona a referência (~1 s), sobe **só o Postgres** (projeto `sl-b-sinergica`, portas 573xx, não
   briga com a pilha padrão) e aplica **só as migrations novas da branch** com `supabase migration up`
   (a mesma regra de ordem da Integration). Branch que edita ou remove migration já aplicada é barrada.
4. `check-acoes-sso` e `check-jornadas-flags` contra esse banco (o `psql` vem da imagem fixada).
5. **pgTAP seletivo**: os testes que a branch tocou + os que citam um objeto criado/alterado/com GRANT
   nas migrations novas. A suíte inteira fica no `--completo` e na CI.
6. derruba o container e o volume de trabalho (a referência fica).

Tempos medidos na VM: referência do zero 97–131 s; incremental 17 s; validação de uma branch com a
referência em cache 18–40 s (pgTAP seletivo incluso); pgTAP inteiro 82 s.

## Como contribuir (processo obrigatório)

Este projeto segue **SDD (Spec-Driven Development)** com múltiplas sessões/pessoas trabalhando em
paralelo por épico. Antes de codar:

1. Leia [`docs/epics/ROADMAP.md`](docs/epics/ROADMAP.md) e marque o owner da story.
2. Crie `specs/E0N-S0N-<nome>/spec.md` + `tasks.md` antes de implementar (a spec é o contrato/AC).
3. Siga o ciclo de agentes Triviaiox: `@pm/@analyst` → `@architect` (se arquitetural) → `@sm` →
   `@dev` → `@qa` → `@devops` (único que faz merge/push/PR). Detalhes em [`AGENTS.md`](AGENTS.md).
4. Ao concluir, atualize o ROADMAP e o `docs/STATE.md`.

Convenções obrigatórias:
- **Commits:** Conventional Commits com escopo do épico/story, ex. `feat(E01-S02): descrição`.
- **Migrations:** `NNNN_E0N-S0N_descricao.sql`, sequência sempre crescente — ver [`db/README.md`](db/README.md).
- **Branches/PR:** nunca push direto em `main` — branch dedicada + `gh pr create` + merge após aprovação.

Regras completas em [`CLAUDE.md`](CLAUDE.md) e [`ANTI-PADROES.md`](ANTI-PADROES.md).

## Segurança

Projeto **OS-grade**: RLS FORCE em toda tabela, schemas isolados por domínio, `audit.*` append-only,
secrets em Vault, webhooks com HMAC, `service_role` nunca exposto ao client. Ver
[`seguranca/os-grade.md`](seguranca/os-grade.md) e [`docs/SECURITY_DEBT.md`](docs/SECURITY_DEBT.md).

## Documentação

| Assunto | Onde |
|---|---|
| Identidade e contexto do projeto | [`docs/PROJECT.md`](docs/PROJECT.md) |
| Arquitetura e context-map | [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) |
| Requirements por módulo | [`docs/blueprint/`](docs/blueprint/) |
| Glossário (linguagem ubíqua) | [`docs/glossary.md`](docs/glossary.md) |
| Banco de dados / RLS | [`db/README.md`](db/README.md), [`db/rls.template.sql`](db/rls.template.sql) |
| Definition of Done (gates) | [`Definition-of-Done.md`](Definition-of-Done.md) |
| Decisões duráveis (ADRs) | [`docs/adr/`](docs/adr/) |
| Estado atual do trabalho | [`docs/STATE.md`](docs/STATE.md) |
| Épicos e stories | [`docs/epics/ROADMAP.md`](docs/epics/ROADMAP.md) |

## Contrato / partes

- Contratada: Trívia Studio (CNPJ 41.429.534/0001-15)
- Contratante: Sinérgica Manutenções (CNPJ 37.502.245/0001-27)
- Product / dono da spec: Fabrício Barbosa Nunes Medeiros (Sinérgica)
