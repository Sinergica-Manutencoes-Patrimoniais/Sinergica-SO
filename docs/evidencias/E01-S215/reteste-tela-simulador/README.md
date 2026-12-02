# Reteste do caderno · despesas, Backlog e Auvo

Chromium com massa fictícia e Edge Functions na pilha local do caderno, sobre a base `68acae85`. O cron ficou desligado e as chamadas Auvo foram para o simulador local.

- **DSP-01** · O Gestor informou `24,00`, habilitou o registro e gravou R$ 24,00. Com a ingestão mediada ativa, o botão chamou a rota unificada mesmo com a flag web de leitura unificada desligada. O PNG baixado tinha os mesmos 70 bytes do original. Financeiro e Síndico receberam HTTP 404 na mesma rota. [Valor informado](dsp-valor-decimal.png) · [Despesa realizada](dsp-realizado.png) · [Botão de download](dsp-download.png)
- **BKL-02** · “Cliente adiou sem data” devolveu uma Pendência ao mesmo Item de Backlog e cancelou o Chamado. A confirmação continuou no Kanban depois que o detalhe fechou. O histórico do Item mostrou o Chamado original e o motivo. [Recibo no Kanban](bkl-recibo.png) · [Histórico do Item](bkl-historico.png)
- **AUV-03** · A contingência do Gestor criou uma tarefa e registrou ator e motivo em auditoria. O Operador recebeu 403 e o pedido sem motivo, 422. A busca usou a resposta paginada padrão do simulador. [Tarefa criada](auv-contingencia.png) · [Contrato de tarefas do Auvo](https://developer.auvo.com.br/openapi/api-reference/tarefas)
- **AUV-01** · A Visita B confirmou o envio na primeira rodada e a Visita A confirmou depois de entrar na janela. Cada rodada produziu um POST, seguido de leitura coerente da tarefa, e a repetição não enviou de novo. O adiamento após a confirmação continuou exigindo reconciliação. [Visita B](auv-t24-b.png) · [Visita A](auv-t24-a.png)

O teste de contrato do simulador verifica também que o PATCH aparece na leitura por ID e na listagem por `externalId`. O teste do runner mantém um processo em background vivo e confere que as travas ficam livres após a saída do comando.
