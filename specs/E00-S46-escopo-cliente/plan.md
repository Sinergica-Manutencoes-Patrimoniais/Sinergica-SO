# Plan — E00-S46 · Escopo por Cliente (F0 + F1)

Desenho completo: `docs/adr/1713-escopo-por-cliente-em-todo-o-sistema.md`.

## Migration 1932 — fundação (F0)

- `config.sso_escopo_cliente_config` (linha única: `habilitado` = gate, `papeis_globais`), FORCE RLS,
  sem grant; trigger grava `escopo_cliente.config_alterada` em `audit.events`.
- Ação `cliente.acessar` (`pcm`, leitura) em `config.sso_acoes`; espelhada em `ACOES_SSO` (front) e no
  rótulo da tela de Capacidades.
- `config.sso_escopo_cliente_calcular(uuid)` (interno, sem grant): `(escopo_global, clientes uuid[])`.
- API: `sso_escopo_cliente_global()`, `sso_clientes_no_escopo()`, `sso_cliente_no_escopo(uuid)`,
  `sso_exigir_cliente_no_escopo(uuid)` (42501 `sem_acesso`), `sso_relatorio_impacto_escopo_cliente()`.
- Sessão de sistema = GUC `role` fora de `authenticated`/`anon`.

## Migration 1933 — Cliente, Chamado, OS (F1)

Policies RESTRICTIVE `escopo_cliente*` (initplan `(select …)`):
- `pcm.clientes`: leitura/alteração/exclusão pelo escopo; criação só global.
- Com coluna: `chamados`, `ordens_servico`, `chamados_interacoes`, `os_notas`, `requisicoes_servico`,
  `tickets`, `cliente_responsaveis`, `sso_devolucoes_os_demanda`.
- Filhos (`exists` no pai): `chamados_eventos`, `chamados_anotacoes`, `os_status_eventos`,
  `os_equipamentos_auvo`, `auvo_task_snapshots`.

Riscos conferidos: numeração do Chamado é sequence (sem agregado sob RLS); triggers de
`chamados`/`ordens_servico` são SECURITY DEFINER; `pcm.operacao_itens` (Kanban) é `security_invoker`
e herda o escopo. Nenhuma RPC SECURITY DEFINER de Chamado/OS ficou fora da guarda (lint).

## Testes

- `supabase/tests/E00-S46_escopo_cliente_fundacao.test.sql` (40)
- `supabase/tests/E00-S46_escopo_cliente_chamado_os.test.sql` (55)
- `supabase/tests/E00-S46_escopo_cliente_lint.test.sql` (5)
- `apps/web/e2e/e00-s46-escopo-cliente/jornada.mjs` na pilha do caderno (`--jornadas escopo-cliente --app`)

## Migration 1937 — Preventiva e Agenda (F2)

Restritivas `escopo_cliente` em `agenda_tecnico`, `planos_preventivos`, `ocorrencias_preventivas`,
`avaliacoes_preventivas`, `achados_preventivos`; guarda estrita contra Cliente nulo; guarda em
`pcm.sso_estados_legadas_inertes` e em `pcm.sso_listar_excecoes_materiais_os` (corpo do #207). Teste: `supabase/tests/E00-S46_escopo_cliente_preventiva.test.sql` (32).

## Migration 1938 — Ativos e estrutura (F3)

Restritivas `escopo_cliente` em 20 tabelas (detalhe no ADR-1713, seção F3). Teste:
`supabase/tests/E00-S46_escopo_cliente_estrutura.test.sql` (81). Consistência (só leitura):
`specs/E00-S46-escopo-cliente/consistencia-f3.sql`.

## Migration 1940 — Relatórios, cockpit e Portal (F4)

Detalhe no ADR-1713, seção F4. Teste: `supabase/tests/E00-S46_escopo_cliente_relatorios_portal.test.sql` (34).
Consistência (só leitura): `specs/E00-S46-escopo-cliente/consistencia-f4.sql`.

## Migration 1941 — Comercial e Financeiro (F5)

Detalhe no ADR-1713, seção F5. Teste: `supabase/tests/E00-S46_escopo_cliente_comercial_financeiro.test.sql` (92).
Consistência (só leitura): `specs/E00-S46-escopo-cliente/consistencia-f5.sql`.

## Migration 1942 — Edge Functions com service_role (F6)

Detalhe no ADR-1713, seção F6. Testes: `supabase/tests/E00-S46_escopo_cliente_edge.test.sql` (34),
`supabase/functions/_shared/escopo-cliente.test.ts` e `scripts/check-escopo-edge.test.mjs`.
