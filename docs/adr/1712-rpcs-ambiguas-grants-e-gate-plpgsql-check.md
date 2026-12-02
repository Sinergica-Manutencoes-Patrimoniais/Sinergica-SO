---
name: "docs-adr-1712-rpcs-ambiguas-grants-e-gate-plpgsql-check-md"
description: "Documento Sinérgica SO: ADR-1712 — Correção das RPCs com 42702 e das RPCs da UI sem GRANT achadas pelo caderno do Fabrício, e gate plpgsql_check + .rpc() × privilégio"
alwaysApply: false
---

# ADR-1712 — RPCs ambíguas, RPCs da UI sem GRANT e o gate da classe

**Status:** decidida (01/12/2026). Story: E00-S45. Migration 1928. Altera em parte o ADR-0218
(as consultas `sso_contexto_vinculo_backlog` e `sso_os_para_atribuicao_parcela` deixam de ser
privadas); não edita nenhum ADR.

## Contexto

A execução local do caderno de teste do Fabrício (01/12) achou, só pela tela:

- **13 RPCs com 42702** ("column reference … is ambiguous"). Em PL/pgSQL as colunas de
  `returns table(id …)` são variáveis; `select habilitado from pcm.X_gate where id` (o padrão de
  gate do projeto) não compila. A função é criada sem erro e só falha quando o comando roda, por
  isso gate, pgTAP de privilégio e revisão passaram. Nenhuma das 13 tinha pgTAP que a chamasse.
- **5 RPCs chamadas pela UI sem `execute` para `authenticated`** (42501, "permission denied for
  function"), mais `sso_saidas_para_conferencia`, segundo passo da mesma tela.

Medição no banco da main: `plpgsql_check` acusa a classe A em **68** funções (as 14 corrigidas aqui
+ 54, das quais o #169 corrigiu 1 antes deste merge); a classe B, em **81** nomes chamados por `.rpc()` (os 6 daqui + 75).

## Decisão

1. **Correção função a função, qualificando a referência** (alias na tabela do gate, `pt.*` na
   leitura da Pendência, `l.cliente_id` no levantamento). **Não** `#variable_conflict use_column`
   em massa: em `sso_listar_destinos_chamado_campo` a intenção era a variável `origem` (o Chamado
   de origem), não a coluna `pcm.chamados.origem`; ela vira `v_origem`. O corpo é o
   `pg_get_functiondef` vigente salvo a qualificação; `create or replace` preserva dono e ACL.
2. **GRANT só a `authenticated`** nas 6 da classe B; todas checam a capacidade
   (`config.sso_autorizar_acao`) no corpo antes de ler. anon/public seguem revogados.
3. **Gate `scripts/check-rpcs-sso.mjs`** (CI `db-tests` e nível b): `plpgsql_check` em toda função
   plpgsql dos schemas da aplicação (42702) e `.rpc("…")` do front × `has_function_privilege`.
   Escolhido no lugar de "executar toda RPC com argumentos nulos": a execução para em
   `parametros_invalidos` ou no gate fechado antes do comando ambíguo, e não vê os ramos de
   `if`. O `plpgsql_check` compila tudo sem executar. Roda em transação desfeita (a extensão não
   fica instalada).
4. **Baseline que só encolhe** (`scripts/check-rpcs-sso.baseline.json`): as 53 + 75 conhecidas.
   Entrada nova reprova; entrada que deixou de falhar também (sai da lista no PR que corrige).

## Consequências

- As 53 ambíguas restantes e as 75 sem GRANT ficam visíveis e travadas; cada uma pede correção
  caso a caso (a de destinos mostrou que a correção mecânica pode inverter a semântica).
- O gate não vê `.rpc(variavel)`; só literais (inclusive os dois lados de ternário).
- pgTAP das 19 RPCs com massa (positivo, contraprova sem concessão e anon):
  `supabase/tests/E00-S45_rpcs_ambiguas_e_grants.test.sql`.
