---
name: adr-1714-origens-operacionais-e-leitura-a-faturar
description: Origens operacionais e autorização do relatório de despesas e faturáveis.
alwaysApply: false
---

# ADR-1714 — Origens operacionais e leitura do relatório A Faturar

## Contexto

FIN-01 do Caderno exige encontrar a origem pelo Cliente e pela OS, conferir a proposta aceita e informar a competência. O relatório fecha com `sem_acesso` quando o Financeiro tem acesso aos custos do Cliente, mas carece de escrita no PCM.

## Decisão

- A consulta do relatório exige `faturavel.efetivar` e, no mesmo Cliente, `custo.ler` ou a permissão legada `despesa_visita.gerir`. O mediador mantém os gates, o vínculo com a sessão e as travas. Os comandos de despesa e faturamento conservam suas autorizações.
- Um catálogo paginado resolve a origem operacional a partir da OS e da versão aceita. Ele devolve somente o mínimo para a ação correspondente. A declaração por linha exige também `orcamento.emitir`. O reconhecimento integral lê o valor publicado para aquela versão.
- Os dois leitores de declarações qualificam a coluna dos respectivos gates para que a consulta execute com as ACLs já vigentes.
- A interface usa as RPCs de escrita vigentes. Elas continuam verificando versão, valor, escopo, modo de faturamento, competência e idempotência no momento da gravação.

## Reversão

Reverter o consumidor antes de revogar o catálogo em uma nova migration. Restaurar os predicados anteriores nas duas funções do relatório para reverter a mudança de permissão.
