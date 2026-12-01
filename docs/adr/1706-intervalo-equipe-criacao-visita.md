---
name: adr-1706
description: Intervalo e equipe inicial persistidos na criação da Visita.
alwaysApply: false
---

# ADR 1706 — Intervalo e equipe na criação da Visita

**Status** Aceita para E01-S212. **Data** 2026-12-01.

O caderno do Fabrício pede uma janela de nove horas com uma hora de intervalo. A janela continua definindo a programação da Visita. Um intervalo opcional tem início e fim estritamente internos a ela. Guardamos seus limites como deslocamentos decorridos desde o início da Visita. Assim, ao mover uma janela, seu intervalo é movido junto e o banco recusa reduzir a janela a ponto de excluir o intervalo registrado.

A criação com equipe chama o comando existente de adição de membro na mesma transação, com um pedido individual por membro e a revisão retornada pelo comando anterior. A falha de um membro reverte a criação inteira. A reserva, o recibo e o cancelamento vinculam a mesma janela, intervalo e equipe ao pedido. Os contratos anteriores continuam disponíveis e pedidos existentes sem os novos dados mantêm o mesmo payload persistido.

A seleção de equipe reutiliza a permissão `visita.confirmar` para o Cliente e retorna somente identificador e nome dos funcionários ativos. O detalhe exibe as horas da janela líquidas do intervalo. A migração acrescenta colunas opcionais sob a RLS vigente e preserva as jornadas de envio ao Auvo.
