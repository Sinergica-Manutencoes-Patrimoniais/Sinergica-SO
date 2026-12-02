---
name: adr-1719-portal-materiais-por-item
description: Situação e solicitação de materiais por item no Portal do Síndico.
alwaysApply: false
---

# ADR-1719 — Materiais por item no Portal do Síndico

Aprovado pelo coordenador · E01-S179 · P-07 e P-12 · MAT-02 · Base `a8f82f2e`

O [ADR-1716](1716-situacao-materiais-por-item.md) mantém as declarações anteriores em seu escopo original. Com a nova jornada ativa, uma lista adotada e publicada mostra a situação de cada item vigente. Lista sem adoção usa a lista geral. Após editar as linhas, o Portal exige republicação conforme o contrato atual.

- O PCM confirma os campos públicos da lista adotada e o servidor vincula a publicação à revisão exata das linhas. Publicações anteriores em texto livre conservam a visão geral até essa confirmação. O snapshot público mantém apenas descrição, quantidade e unidade.
- A leitura retorna somente descrição, unidade, quantidades operacionais, situação e origem pública por item. A projeção separa declaração, conferência, compra e solicitação direta. O Portal recebe apenas o recorte publicado da própria OS, sem custos internos, observações de aquisição ou identidades de terceiros.
- O Síndico declara disponibilidade para um item vigente sob responsabilidade do Cliente. A declaração atualiza a projeção e registra autor, item, snapshot e revisão. A conferência de campo conserva sua precedência. O comando geral fica disponível para listas não adotadas e para o comportamento de retorno da jornada. O histórico anterior continua geral.
- Na lista publicada de responsabilidade da Sinérgica, o Síndico solicita o fornecimento do saldo de um item vigente. Cada item tem uma solicitação, vinculada à sua versão publicada, e a Central mostra a quantidade solicitada ao PCM. O PCM mantém a ação existente que registra aquisição acumulada. A solicitação é um registro operacional distinto de compra, orçamento, conferência, despacho e faturamento.
- As RPCs reutilizam o vínculo ativo de Síndico do Portal e verificam o escopo P-12, a OS ativa, a lista e a publicação vigente. A escrita revalida o vínculo e a publicação sob trava, compara a revisão e deduplica por ID de comando e ator. Registro, revisão, recibo e auditoria têm a mesma fronteira transacional. Os armazenamentos novos têm RLS FORCE e acesso via RPCs mediadas.
- A flag de UI e o gate do Portal por item começam fechados. Com o gate fechado, os novos comandos e a leitura por item ficam inacessíveis e o Portal retorna ao contrato geral. Os registros por item permanecem na Central. Habilitar apenas na pilha local para o reteste, incluindo autorização positiva e negativa, retirada de publicação, histórico e saldo de 10 de 11.
