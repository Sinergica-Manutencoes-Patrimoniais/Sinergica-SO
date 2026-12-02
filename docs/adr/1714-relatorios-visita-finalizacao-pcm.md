---
name: adr-1714
description: Programação pela Visita e registro da transição de finalização para os relatórios PCM.
alwaysApply: false
---

# ADR-1714 — Visita e finalização nos relatórios PCM

## Contexto

REL-01 e REL-02 omitem a programação quando a OS é vinculada a uma Visita e o encerramento quando o PCM finaliza a OS sem check-out do Auvo.

## Decisão

- Usar o vínculo vigente e a data civil da Visita no fuso cadastrado para planejamento. Rascunhos e Visitas canceladas ficam fora. Os relatórios mantêm a agenda manual e o agendamento legado para OS sem vínculo vigente visível.
- Expor a projeção paginada sob as políticas de leitura de Visita, equipe e OS. Uma consulta do relatório não concede capacidade de confirmar ou editar Visita.
- Registrar `ordens_servico.finalizada_em` na transição de status no banco. Preservar o carimbo em outras edições e limpá-lo na reabertura. O check-out continua disponível para apontamento e como referência histórica de OS já finalizadas sem carimbo. Sem fonte histórica, não inferir a data por `updated_at`.
- No relatório do Cliente, mostrar Visitas programadas a partir do início selecionado e manter as fontes legadas do cronograma. Atendimento e programação permanecem entradas separadas.

## Implantação

A coluna é anulável e o trigger grava somente para novas transições. O código já publicado continua lendo as colunas anteriores. A reversão pode retornar os leitores ao modelo anterior e remover o RPC e o trigger. A coluna pode permanecer durante a reversão para preservar os carimbos.
