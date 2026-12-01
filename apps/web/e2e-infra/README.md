# E2E contra Supabase local (E00-S31 / SEC-006)

A suíte Playwright (`apps/web/e2e/`) **não roda contra produção**. Ela usa o Supabase local
(`supabase start`) com um seed fictício, e uma trava recusa a execução se a URL ou a chave
apontarem para o projeto de produção.

## Como rodar

```bash
# 1. Supabase local de pé (Docker). Use a mesma CLI do CI (2.114.0, ver ci.yml).
scripts/sl/run --nivel c -- supabase start   # aplica todas as migrations do zero (E00-S36: sempre pelo runner)
# 2. Suíte E2E (aplica e2e-infra/seed-e2e.sql e roda o Playwright)
apps/web/e2e-infra/rodar-e2e-local.sh                 # suíte inteira
apps/web/e2e-infra/rodar-e2e-local.sh e2e/kits.spec.ts   # um spec (args vão ao playwright)
```

Variáveis opcionais do script:

| Variável | Para quê |
|---|---|
| `SUPABASE_BIN` | caminho da CLI (padrão: `supabase` do PATH) |
| `SUPABASE_WORKDIR` | pasta com `supabase/config.toml` (padrão: raiz do repo). Útil para uma stack isolada com outro `project_id`/portas |
| `E2E_PORTA` | porta do dev server próprio da suíte (padrão 5179) |

O script lê `API_URL`/`ANON_KEY` de `supabase status`, confere a trava, aplica o seed com
`docker exec` no container `supabase_db_<project_id>` e chama `playwright test`.

## O que protege

1. **Trava na config** — `playwright.config.ts` chama `verificarBancoE2E` (`guarda-banco.ts`) ao
   carregar. URL ausente, URL ou chave anon com o ref de produção (`nudannsrfvjggoergvyn`), ou
   host que não seja local: o Playwright aborta antes do dev server e do primeiro teste.
   Projeto remoto de branch/preview só passa se listado em `E2E_SUPABASE_REFS_PERMITIDOS`
   (produção nunca passa, mesmo listada).
2. **Sem `.env.local`** — a config não lê mais o `.env.local` (que é de produção).
3. **Dev server próprio** — porta dedicada, `reuseExistingServer: false`; um `pnpm dev`
   aberto contra produção não é reaproveitado. As variáveis `VITE_SUPABASE_*` vão pelo
   ambiente do processo, que tem prioridade sobre os arquivos `.env` lidos pelo Vite.
4. **Navegador** — o Chromium da suíte não resolve `nudannsrfvjggoergvyn.supabase.co`.
5. **Login conferido** — `auth.setup.ts` exige que o login vá ao `VITE_SUPABASE_URL` da trava.
6. **Seed** — `seed-e2e.sql` recusa rodar sem `app.e2e_permitir_seed=sim` (só o script define)
   e só é aplicado via `docker exec` no container local.

## Flags de produção no dev server (E00-S32)

O dev server da suíte recebe as mesmas flags `VITE_*` que o build de produção liga em
`[build.environment]` do `netlify.toml` (`flags-producao.ts`). Sem isso ele subia com todas as
flags desligadas enquanto o banco local tem os gates ligados pelas migrations, e o teste provava um
app que não existe em produção. Só entram valores `"true"`/`"false"`; `VITE_SUPABASE_*` nunca
entra por aqui (URL e chave vêm sempre da trava).

## Seed fictício

`seed-e2e.sql`: usuário `e2e-superadmin@sinergica.invalid` (papel `superadmin`, senha só local
`e2e-local-somente`) com as concessões de capacidade que a suíte exercita, clientes fictícios
(dois ativos e um inativo) e funcionários fictícios (só cargos, sem Auvo); o resto cada teste cria. Não é migration nem `db.seed`: não entra no
pgTAP do CI nem em produção. Idempotente.

## Specs fora da suíte padrão

- `calendario-contratual`, `capacidades-sso`, `estrutura-tecnica`, `plano-manutencao`: têm
  fixture e config próprias (`playwright.s1NN-isolado.config.ts`); ficam em `testIgnore`.
- `pendentes.ts`: os 43 testes que a E00-S31 deixou de fora voltaram na E00-S32 (PRs #152, #164,
  #168, #175). Ficam lá só testes atualizados que falham por **defeito real do produto**
  (categoria `defeito`), com o motivo; voltam quando o defeito for corrigido — tire a linha e rode
  a suíte. Nunca afrouxe a asserção para tirá-los da lista.

## Backlog de escopo no ambiente isolado (E01-S193, fatia S1)

```bash
apps/web/e2e-infra/rodar-e2e-backlog.sh      # seed base + seed do Backlog + spec do Backlog
```

- `seed-backlog-e2e.sql` abre, **só no banco local**, os 6 gates do Backlog (ordem do
  `runbooks/backlog-aprovado-ativacao.md`) e a mediação da lista de Pendências. A cada execução cria
  um "Cliente A" novo com o quadro QD-01 e 4 Pendências técnicas de uma ocorrência preventiva Não
  OK (BKL-01), com as concessões `execucao.validar`, `backlog.promover` e `chamado.escopo.gerir` do
  superadmin fictício só nesse Cliente. O "Cliente B" é fixo, tem uma Pendência própria e nenhuma
  concessão.
- `playwright.backlog-isolado.config.ts` herda a config padrão (mesma trava, dev server e login) e
  liga as 6 flags do Backlog só nesse dev server. O spec `backlog-escopo-compor.spec.ts` fica fora
  da suíte padrão (`testIgnore`).
- `backlog-planejar-demanda.spec.ts` (S3): cria um Chamado em Demanda no Cliente A, move o card no
  Kanban para Planejamento e cria a OS pelo painel do Chamado; confere OS em Planejamento sem tarefa
  Auvo e nada no `auvo_sync_outbox`. O seed abre também `sso_criacao_os_mediada_gate`.
- Depois de rodar, o banco local fica com os gates do Backlog abertos. `supabase db reset` volta ao
  estado das migrations. Em produção nada muda: flags `"false"` no `netlify.toml`, gates fechados.
