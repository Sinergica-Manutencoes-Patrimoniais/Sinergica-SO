# Pilha local do caderno de teste de negócio (E00-S34)

Decisão do dono (01/12/2026): o teste de navegação do caderno do Fabrício roda **localmente**, numa
pilha Supabase local com massa **fictícia**. Só no fim há uma conferência de leitura em produção,
sem gravar. Produção não é usada para testar.

## Uso

```bash
# da raiz do repo, numa árvore na main
apps/web/e2e-infra/caderno/subir-caderno-local.sh                      # casos de Rodada
apps/web/e2e-infra/caderno/subir-caderno-local.sh --jornadas todas --app  # + casos Condicionais, app em :5181
apps/web/e2e-infra/caderno/subir-caderno-local.sh --reset               # massa limpa (zera o banco)
apps/web/e2e-infra/caderno/simular-retorno-auvo.sh "Ruído na porta" <chamado_id>   # AUV-02
apps/web/e2e-infra/caderno/subir-caderno-local.sh --derrubar            # ao terminar
```

O script se reexecuta por `scripts/sl/run --nivel c` (E00-S36), como os `rodar-e2e-*.sh`. O runner
aplica a trava anti-produção do ambiente, fixa o CLI Supabase na 2.114.0 do CI pelo shim (que recusa
comando remoto), entra na fila da VM e na trava do projeto e exige memória mínima. A 3.x do sistema
recusaria o `config.toml` do repo. Wrapper que injeta `SUPABASE_ACCESS_TOKEN` é recusado.

O script, em ordem:
1. Recusa se a carga de 1 min estiver ≥ 12 ou a memória disponível ≤ 4 GB. Outras pilhas (E2E,
   shift-left) podem estar de pé: esta tem project_id, portas e volumes próprios e nunca toca nelas.
   O app (`--app`) não herda as travas do runner: depois que o script sai, a fila fica livre.
2. Monta `.caderno-local/supabase/` (fora do git) com `project_id = "sso-caderno"`, portas 574xx e
   links para `supabase/migrations` e `supabase/functions` da árvore. Sobe a pilha mínima (sem studio,
   imgproxy, logflare, vector, supavisor, postgres-meta, realtime nem edge-runtime). O `supabase start`
   aplica **todas as migrations da árvore do zero**. Se HEAD não for `origin/main`, o script avisa.
   Sem realtime, telas que escutam mudanças ao vivo só atualizam ao recarregar. `CADERNO_REALTIME=1`
   sobe o realtime e `CADERNO_EDGE=1` sobe o edge-runtime (INT-01).
3. Passa pela trava anti-produção (`guarda-banco.ts`, a mesma da suíte E2E) e confere o rótulo do container.
4. Aplica `seed-caderno.sql`, abre os gates de `jornadas/rodada.gates` e os das jornadas pedidas.
5. Gera `.caderno-local/app.env` (URL e chave locais + flags do `netlify.toml` + flags das jornadas)
   e, com `--app`, sobe o Vite com esse ambiente (o `.env.local` de produção não vale ali).
6. Imprime as credenciais.

## Contas (senha `caderno-local-somente`, só nesta pilha)

| Perfil | E-mail | Papel e concessões |
|---|---|---|
| Administrador | `caderno-admin@sinergica.invalid` | superadmin; todas as capacidades no Cliente A |
| Gestor PCM | `caderno-gestor-pcm@sinergica.invalid` | supervisor; capacidades do PCM e do Comercial no A e no C; nada no B |
| Operador PCM | `caderno-operador-pcm@sinergica.invalid` | colaborador PCM escrita; só `cadastro.ler` (é a conta "sem a capacidade em teste") |
| Inspetor | `caderno-inspetor@sinergica.invalid` | colaborador PCM; `cadastro.ler`/`cadastro.gerir` no A |
| Financeiro | `caderno-financeiro@sinergica.invalid` | colaborador Financeiro; `faturavel.efetivar`, `custo.ler`, `despesa_visita.gerir` no A |
| Comercial | `caderno-comercial@sinergica.invalid` | colaborador Comercial; `orcamento.*`, `custo.ler` no A |
| Conta a revogar | `caderno-revogavel@sinergica.invalid` | colaborador PCM leitura (ADM-01) |
| Síndico A | `caderno-sindico-a@condominio-a.invalid` | cliente-síndico do Cliente A |
| Síndico B | `caderno-sindico-b@condominio-b.invalid` | cliente-síndico do Cliente B |

## Travas anti-produção

| Camada | Trava |
|---|---|
| Processo | o script remove `SUPABASE_ACCESS_TOKEN`, `SUPABASE_DB_URL`, `PG*` e `VITE_SUPABASE_*` do ambiente. Só fala com o container `supabase_db_sso-caderno` via `docker exec` |
| URL/chave | `verificarBancoE2E`: recusa o ref de produção e qualquer host não local |
| Container | o rótulo `com.supabase.cli.project` precisa ser `sso-caderno` |
| SQL (seed, gates, simulador) | exige `app.caderno_permitir_seed=sim` (só o script define). Recusa se houver usuário fora de `.invalid`, secret no Vault, integração ativa ou servidor fora de IP local |
| App | o Vite recebe URL e chave pelo ambiente do processo, com prioridade sobre os `.env` |

## Integrações

Auvo, WhatsApp/Atendimento, e-mail, Mercado Pago e LLM ficam desligados ou simulados (tabela no fim
de `MAPA.md`). O retorno de campo do Auvo é simulado por `simular-retorno-auvo.sh`, que usa o
processador real do webhook com envelope fictício.

## Arquivos

- `seed-caderno.sql`: massa (usuários, clientes, estrutura, inspeções, pendências, OS, visitas,
  monitor T−24, retornos simulados, materiais, capacidade, PMOC). Idempotente.
- `fixtures/est03-campo.json`: payload de um segundo levantamento fictício para
  `levantamento.criar_lote` na Edge Function local `pcm-api-dominio`. Envie as fotos ao lote
  retornado antes da conferência PCM.
- `fixtures/pln02-checklist.json`: quatro respostas distintas para a tarefa fictícia `990200003`;
  complemente com o horário da execução antes de entregar ao simulador.
- `fixtures/vis01-auvo.json`: envelope da OS de levantamento na Visita mista. Preencha
  `dataAgendada` com data civil do contrato, sem offset. A projeção usa o instante UTC equivalente.
- `abrir-gates.sql` + `jornadas/*.gates|*.flags`: jornadas condicionais (ver `jornadas/LEIAME.md`).
- `simular-retorno-auvo.sh|.sql`: simulador de retorno de campo.
- `MAPA.md`: caso do caderno → dados → perfil → situação local (coberto, parcial, bloqueado e por quê).

## Reteste INS-01

Suba massa limpa com `--jornadas estrutura,backlog --app`. Rode:

```sh
scripts/sl/run --nivel c -- pnpm -C apps/web exec playwright test --config=e2e-infra/caderno/playwright.config.ts
```

O teste consome o achado QD-01 do Diagnóstico Inicial. Use `--reset` na pilha descartável para repetir. A falha do classificador é simulada com HTTP 503. As capturas ficam em `apps/web/test-results/caderno`.
