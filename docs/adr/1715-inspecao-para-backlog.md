---
name: docs-adr-1715-inspecao-para-backlog
description: ADR-1715 sobre o destino das inconformidades de inspeção no Backlog
alwaysApply: false
---

# ADR-1715 — Inconformidade da inspeção entra no Backlog de escopo

**Status:** decidida no P-03 do caderno, desenho da fatia S5 de E01-S193. Complementa ADR-1709 e ADR-1710.

## Decisão

- A revisão pede o ativo cadastrado do Cliente para cada achado. A identificação livre da inspeção orienta a busca. Cada achado forma uma Pendência e uma composição, preservando o GUTD revisado de cada um.
- A Pendência tem uma origem exclusiva adicional por FK única ao item de inspeção. A descrição é congelada na criação. O vínculo mantém acesso à evidência original da inspeção e o resolvedor de descrição já usado na liberação atende a nova origem.
- A RPC transacional admite PCM com escrita e capacidade de cadastro no Cliente. Só pode compor Pendências recém-criadas dessa inspeção. As permissões de decisão sobre Pendências, composição geral, liberação e devolução continuam no PCM.
- A flag da UI e o gate fechado de banco governam a ativação. Com o gate aberto, o escritor PRE de inspeção fica congelado; o histórico fica disponível. A importação segue pela mesma revisão humana quando a jornada está ativa.
- A falha total ou parcial da IA preserva a classificação registrada por item e aplica os padrões só nos campos faltantes. A revisão segue editável.

## Provas

pgTAP cobre autorização no Cliente, gate, atomicidade, duplicidade, nova origem, liberação em Demanda e ausência de Chamado/OS na confirmação. O reteste INS-01 roda na pilha local do caderno com IA indisponível e captura a revisão e a composição.
