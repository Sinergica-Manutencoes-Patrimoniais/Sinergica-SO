---
name: "docs-adr-1712-rpcs-ambiguas-grants-e-gate-plpgsql-check-md"
description: "Documento Sinérgica SO: ADR-1712 — Correção das RPCs com 42702 e das RPCs da UI sem GRANT achadas pelo caderno do Fabrício, e gate plpgsql_check + .rpc() × privilégio"
alwaysApply: false
---

# ADR-1712 — RPCs ambíguas, RPCs da UI sem GRANT e o gate da classe

**Status:** decidida (01/12/2026). Story: E00-S45. Migration 1928. **Substitui em parte** os ADRs
0218, 0232, 1050, 0147 e 0181, só no ponto "consulta revogada / sem acesso externo", caso a caso
na seção "ADRs substituídos em parte". Não edita nenhum ADR.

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

## ADRs substituídos em parte

Regra aplicada: a migration 1839 concedeu `execute` só a funções com `_gate` checado antes de
qualquer escrita e deixou de fora as **leituras sem gate**, "sem trava própria, decisão caso a
caso". Esta é a decisão para as 6 chamadas por telas vivas. Critério para conceder: (a) só leitura,
sem escrita nem efeito externo; (b) checagem da capacidade do ator no Cliente
(`config.sso_autorizar_acao`) antes de ler qualquer linha; (c) devolve só identificadores, rótulos
e revisões do próprio Cliente; (d) o comando que usa o resultado revalida tudo e segue com a trava
dele. Custo assumido: sem gate, a concessão não se desfaz por gate nem por flag; desfazer pede
`revoke` em migration nova. A interface continua atrás da flag dela.

| ADR | Função (migration de origem) | O que o ADR dizia | Por que concede agora |
|-----|------------------------------|-------------------|-----------------------|
| 0218 | `pcm.sso_contexto_vinculo_backlog` (0444) | "Funções revogadas e interface sob flag fechada" | Leitura sem gate; exige `execucao.validar` **e** `chamado.escopo.gerir` no Cliente da composição; devolve vínculo, número e revisões. As escritas 0438/0441 continuam revalidando sob lock. `sso_chamados_para_backlog` e `sso_itens_para_vinculo_backlog`, do mesmo ADR, **seguem privadas** (ver abaixo). |
| 0232 | `pcm.sso_os_para_atribuicao_parcela` (0458) | "consulta e escrita permanecem revogadas com flag desligada" | Leitura sem gate; exige `chamado.escopo.gerir` no Cliente da parcela; lista OS do mesmo Chamado e Cliente. O comando 0456 segue revalidando sob lock. (A primeira versão deste ADR atribuiu esta função ao 0218 por engano: ela é do 0232.) |
| 1050 | `pcm.sso_catalogo_tecnicos_agenda` (1201) | "não concede acesso externo nesta etapa" | É a única das 6 **com gate** (`sso_exigir_filtro_tecnico_agenda` → gates do filtro e da agenda de capacidade, antes da leitura) e é `SECURITY INVOKER`: a RLS de `pcm.funcionarios` continua valendo, sem política nova. Exige `capacidade.gerir`. O "rollout coordenado das duas consultas" **não** fica completo: `sso_listar_agenda_tecnico_filtrada` segue sem GRANT (ver abaixo). |
| 0147 | `pcm.sso_consultar_rateio_despesa` (0372) | "comandos revogados" | Consulta, não comando: lê as parcelas do rateio vigente da despesa com `despesa_visita.gerir` no Cliente da despesa. `sso_ratear_despesa_visita` (o comando) **segue revogado**. |
| 0181 | `financeiro.sso_estornos_para_conferencia` e `financeiro.sso_saidas_para_conferencia` (0407) | "Gate de faturamento e RPCs fechados até testes e revisão adversarial" | Leituras sem gate; exigem `faturavel.efetivar` no Cliente; listam estornos ainda não conferidos e saídas realizadas de mesmo valor. O comando `sso_conferir_estorno_faturavel` já tem `execute` desde a 1839, sob gate; sem as duas listas a tela não consegue montar o pedido para ele. |

## Telas que continuam com 42501 (fora do escopo, na baseline)

- `apps/web/src/features/pcm/interfaces/pendencias-tecnicas/VinculoChamado.tsx:32-34` —
  `sso_chamados_para_backlog` e `sso_itens_para_vinculo_backlog` (ADR-0218) seguem sem GRANT: o
  contexto do vínculo abre, mas escolher Chamado e itens ainda dá "permission denied".
- `apps/web/src/features/pcm/interfaces/capacidade-agenda/AgendaTecnicoContexto.tsx:42` —
  `sso_listar_agenda_tecnico_filtrada` (ADR-1050, rollout coordenado) segue sem GRANT: o catálogo
  de técnicos carrega, a agenda filtrada pelo técnico escolhido não.

Ambas ficam em `semGrant` na baseline do gate e pedem decisão própria pela mesma regra.

## Consequências

- As 53 ambíguas restantes e as 75 sem GRANT ficam visíveis e travadas; cada uma pede correção
  caso a caso (a de destinos mostrou que a correção mecânica pode inverter a semântica).
- O gate não vê `.rpc(variavel)`; só literais (inclusive os dois lados de ternário). Com
  `.schema("x")` literal antes, confere a função naquele schema; com schema variável ou ausente,
  basta existir executável em algum schema da aplicação.
- Na CI, a baseline do PR tem de ser subconjunto da baseline da `origin/main`: o
  `--atualizar-baseline` não absorve uma RPC quebrada nova.
- pgTAP das 19 RPCs com massa (positivo, contraprova sem concessão e anon):
  `supabase/tests/E00-S45_rpcs_ambiguas_e_grants.test.sql`.
