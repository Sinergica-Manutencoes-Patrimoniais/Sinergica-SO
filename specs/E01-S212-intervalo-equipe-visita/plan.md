# Plano de implementação

1. Acrescentar dois deslocamentos de tempo opcionais à Visita e impor o par completo e ordenado dentro da duração de sua janela.
2. Evoluir os contratos do ciclo de criação com compatibilidade retroativa. Usar uma única transação para inserir a Visita e acionar o comando existente de equipe para cada membro, registrando a revisão final no recibo.
3. Usar consulta paginada e autorizada de funcionários ativos na Nova Visita. Validar a programação no formulário e apresentar o intervalo persistido e as horas líquidas no detalhe.
4. Exercitar o contrato com pgTAP e Chromium isolado, incluindo permissão, entrada inválida, atomicidade, repetição e compatibilidade.

Decisões registradas no [ADR](../../docs/adr/1708-intervalo-equipe-criacao-visita.md).
