---
name: adr-1718-reteste-rpcs-caderno
description: Corrige as consultas e os contratos de banco exercitados no reteste do caderno.
alwaysApply: false
---

# ADR-1718 — Entradas de banco no reteste do caderno

## Decisão

Complementar o ADR-1712. Liberar ao papel Postgres `authenticated` as cinco consultas de Backlog e Chamado chamadas pela interface. As consultas aplicam as capacidades vigentes e o escopo do Cliente da composição, do vínculo ou do Chamado, conforme o ADR-1713. Esses grants não são concedidos a `anon`, `PUBLIC` ou `service_role`. Os comandos de escrita continuam com os próprios controles de acesso e validação.

Corrigir referências ambíguas na definição vigente das funções, preservando assinatura, ACL, gates e pontos de bloqueio. Em T-24, a revisão da conferência é comparada com a revisão esperada calculada a partir do vínculo. As três chamadas mediadas de fotos, histórico do Plano e técnicos de Despesa propagavam a falha dos respectivos núcleos privados.

A entrada v1 `levantamento.criar_lote` usa a recepção manual vigente, com a origem do envelope como origem **declarada**. O JWT do operador continua sendo o do chamador da RPC. A recepção impõe `cadastro.gerir` no Cliente e mantém a idempotência e a auditoria do staging. A RPC legada continua privada.

O botão «Enviar para conferência» e a declaração do Financeiro acionam o mesmo comando de repasse. O ADR-0135 exige `despesa_visita.gerir` e `faturavel.efetivar` no Cliente da Despesa, com as elegibilidades de escrita dos respectivos módulos. A conferência posterior usa a capacidade Financeira vigente. Na massa fictícia, o Gestor recebe a concessão financeira somente no Cliente A e ambos os usuários de teste recebem a elegibilidade de módulo exigida. Concessões reais continuam sendo decididas e auditadas por Cliente, sem atribuição por migration.

## Reversão

Uma migration corretiva pode revogar as cinco ACLs de leitura. A massa fictícia é recriada pelo script local do caderno. Nenhum gate é aberto pela migration.
