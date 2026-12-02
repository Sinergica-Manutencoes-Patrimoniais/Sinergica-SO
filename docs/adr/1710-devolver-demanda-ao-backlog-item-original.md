---
name: "docs-adr-1710-devolver-demanda-ao-backlog-item-original-md"
description: "ADR-1710 — Devolver ao Backlog o escopo de um Chamado em Demanda (E01-S193 S4b/T6): Caminho A, Pendência volta ao Item original ou a uma sucessora dele; exclusividade de sso_backlog_parcelas ignora parcela devolvida"
alwaysApply: false
---

# ADR-1710 — Devolver o Chamado em Demanda ao Backlog: a Pendência volta ao Item original

**Status:** decidida (01/12/2026). Story E01-S193, fatia S4b (T6 da proposta de Backlog). Complementa
a `ADR-1709` e **não a edita**. Migration `1927_E01-S193_devolver_demanda_backlog.sql`.

## Contexto

O caso BKL-02 do caderno do Fabrício pede que o escopo liberado como Chamado em Demanda possa
voltar ao Backlog com motivo, sem duplicar a Pendência (invariante **I-3**: uma Pendência está em
no máximo um lugar ativo — uma composição ou uma parcela de Chamado). A `1830`/`1832` só devolvem
parcela de Chamado **suspenso ou cancelado** e criam composição nova (`origem='chamado_devolvido'`),
sem Pendência. O mecanismo de ciclos (`ADR-0952`/`0960`/`0973`) evita tocar `sso_backlog_parcelas`
e cria Chamado novo direto, sem voltar ao Item.

O obstáculo: `pcm.sso_backlog_parcelas.pendencia_id` era `UNIQUE` e todas as checagens de
disponibilidade tratavam "existe linha para a Pendência" como "Pendência indisponível para
sempre". A composição promovida também fica presa para sempre: `sso_backlog_chamado_vinculos` tem
PK em `composicao_id` e `sso_promocoes_backlog` tem `unique(composicao_id)` com trigger de
imutabilidade.

## Decisão

**Caminho A** (dono do produto via coordenação, 01/12/2026): a Pendência volta ao **Item de Backlog
original**, fiel ao BKL-02 e ao I-3.

1. **Liberação parcial** (`1923`): a composição liberada é o destino de uma divisão (`0895`); as
   Pendências voltam para a **origem** da divisão, se ela ainda estiver no Backlog (sem vínculo de
   Chamado nem parcela ativa).
2. **Liberação integral**, ou **origem já liberada** depois: as Pendências vão para uma composição
   **sucessora** do Item original — mesmo Cliente e ativo, GUTD copiado do original,
   `composicao_original_id` apontando a **raiz** do Item. A composição liberada fica histórica, com
   o vínculo ao Chamado cancelado (I-4). **Não** reabrimos a composição liberada nem mexemos nas
   chaves imutáveis de vínculo/promoção (decisão confirmada pela coordenação).
3. **A tela mostra a sucessora como o mesmo Item**: `pcm.sso_raiz_item_backlog` sobe pela linhagem
   (sucessora → raiz; destino de divisão → origem) e `pcm.sso_item_backlog_composicao` devolve o
   `itemBacklogId` e de que Chamado o escopo voltou. Composições do mesmo Item mostram o mesmo
   rótulo ("Item XXXXXXXX").
4. **O Chamado sai de Demanda para `cancelado`**, com `cancelamento_justificativa =
   'devolvido_backlog: <motivo>'` e evento `cancelado` com `origem='devolvido_backlog'`.
5. **Marca aditiva em `sso_backlog_parcelas`**: `devolvida_em`, `devolvida_por`,
   `devolucao_motivo`, `devolucao_request_id` (tudo-ou-nada). A exclusividade vira **índice único
   parcial** `(pendencia_id) where devolvida_em is null`. A FK de
   `sso_ciclos_backlog.legado_pendencia_id`, que dependia do `UNIQUE` total, vira **trigger** que exige
   vínculo **ativo**; e a linha de vínculo nunca é apagada e só muda uma vez (ativa → devolvida),
   por trigger — que também recusa devolver vínculo com ciclo (o "restrict" que a FK dava). O
   trigger de ciclos trava o vínculo ativo com `FOR SHARE` para não haver write-skew entre inserir
   ciclo e devolver. Não `FOR KEY SHARE` (o que a FK usava): a devolução é um `UPDATE` de
   `devolvida_em`, coluna que não é chave, e pega só `FOR NO KEY UPDATE`, que não conflita com
   `FOR KEY SHARE` — a trava não serializaria nada (achado da reverificação, 01/12/2026). Prova:
   `pgrowlocks` no pgTAP e `supabase/tests/manual_E01-S193_concorrencia_ciclo_devolucao.sh`.
6. **Devolução atômica** (`pcm.sso_devolver_demanda_backlog`): numa transação, trava Chamado →
   composição liberada → Item original → Pendências; marca as parcelas devolvidas; move as
   Pendências; cancela o Chamado; grava trilha imutável (`sso_devolucoes_demanda_backlog`) e
   `audit.events`. Idempotente por `request_id`. Recusa: Chamado fora de Demanda, OS não cancelada
   no Chamado (**regra da S4a** — quem tem OS em Planejamento usa antes "Devolver a Demanda"),
   escopo atendido, parcela sem origem no Backlog, ciclo de Backlog existente, Pendência que deixou
   de estar aberta ou cuja revisão mudou enquanto estava no Chamado (`pendencia_alterada`: não volta
   calada), revisão do Chamado diferente da que a tela viu (`revisao_obsoleta`, como 0623/1832).
   Gate próprio fechado (`sso_devolucao_demanda_backlog_gate`). Capacidades no Cliente:
   `execucao.validar` + `chamado.escopo.gerir` **+ `chamado.encerrar`** (a devolução cancela o
   Chamado: concessão individual, ADR-1690/`1857`, igual a 0623/1832) **+ `backlog.promover`** (a
   devolução desfaz a promoção: concessão individual, 0890). Achado da `/revisao-adversarial` de
   01/12/2026 — sem isso, quem só herda escopo por perfil cancelaria Chamado.
7. A composição liberada fica vazia e vinculada; a guarda da `0653` é satisfeita pela **exceção
   registrada** dela mesma (`sso_decisoes_ultima_pendencia`, motivo `devolvido_backlog: …`).

### Checagens reescritas (ignoram parcela devolvida)

`0444` (Pendências para vínculo), `0583` (diagnóstico de resolução), `0643` (Pendências sem
parcela), `0646` (retirar da composição), `0653` (guarda e exceção da última Pendência), `0895`
(dividir: composição vinculada e item indisponível), `0898` (histórico de vínculo), `1106`
(inicializar ciclo), `0656` (composições vazias vinculadas: a liberada e devolvida não é anomalia).
Achado no caminho: a `0444` falhava em toda chamada (`42702`, coluna de retorno `id` ambígua com a
tabela) — nunca tinha sido exercitada por teste; a reescrita leva `#variable_conflict use_column`.
`0441` não muda: o `insert` passa a valer pelo índice parcial. `0375` já olhava só
`sso_backlog_pendencias`. As prévias/candidatos de devolução por ciclo (`0446`, `0606`, `1125`)
também deixam de oferecer parcela devolvida (a `1106`/`1830` recusariam depois: beco de tela).

### Checagens que ficam como estão, de propósito

As que olham **`parcela_id`** (`0450`, `0453`, `0456`, `0458`, `0460`, `0639`, `1197`, `1216`, `1217`,
`1218`, `1219`, `1830`/`1832`): a parcela devolvida pertence a um Chamado **cancelado** e continua
consumida — `1830`/`1832` recusam devolvê-la de novo (`parcela_ja_devolvida`), `1197`/`1216`/`1217`
recusam OS direta nela. As leituras de histórico por composição ou Chamado (`0586`, `0666`, `0669`)
não mudam: a Pendência devolvida sai da composição liberada, então não há duas linhas para o mesmo
par composição × Pendência.

### Decisões registradas sem mudança de código (revisão adversarial, 01/12/2026)

- **Divisão manual conta como liberação parcial.** Todo destino de divisão (`0895`) cuja composição
  foi liberada devolve à origem, inclusive quando a divisão foi feita à mão
  (`DividirComposicao`) e o destino foi priorizado à parte: as Pendências voltam fundidas na
  origem, com o GUTD da origem, e a separação feita pelo operador se perde. É coerente com a raiz do
  Item (destino de divisão é parte do Item de origem). Se o PCM pedir para preservar a separação,
  distinguir pela trilha da `1923` (divisão derivada do `request_id` da liberação) numa fatia própria.
- **Deadlock teórico com a S4a.** A devolução trava Chamado → OS (como `1832`); a `1925` trava
  OS → Chamado. Só cruzam se existir Chamado em `demanda` com OS não cancelada, estado que a S4a não
  produz (ela só devolve a Demanda quando não sobra OS ativa) e que esta RPC recusa. Se ocorrer, o
  Postgres aborta uma das duas com `40P01`, sem estado parcial.
- **`ItemBacklogOrigem` faz uma leitura por composição** (N+1, mesmo padrão de `EscopoEvidencias`) e
  `sso_item_backlog_composicao` não tem gate (só leitura do mesmo Cliente, com
  `execucao.validar`). Leitura em lote junto da lista fica para a fatia de contagens (S6).

## Consequências

- pgTAP `supabase/tests/E01-S193_devolver_demanda_backlog.test.sql`: cada checagem reescrita com
  contraprova (em uso continua recusando; devolvida volta a ser componível, divisível, liberável e
  recomponível com outra Pendência); sucessora liberável de novo (sem beco) e agrupada pela raiz.
- e2e `apps/web/e2e/backlog-devolver-demanda-backlog.spec.ts` no ambiente isolado.
- Em produção nada muda até a S8: gate fechado, flag `VITE_SSO_DEVOLVER_DEMANDA_BACKLOG_ENABLED`
  `"false"`. Para a jornada ficar utilizável: abrir `sso_devolucao_demanda_backlog_gate` além dos
  gates da S8, e ligar a flag. Achado no e2e: a lista "Composições de Backlog" só carrega pelo
  ranking consistente (`sso_listar_composicoes_backlog`/0377 não tem grant), então a S8 também
  precisa de `sso_ranking_consistente_gate` + `VITE_SSO_RANKING_BACKLOG_CONSISTENTE_ENABLED` e de
  `sso_pendencias_sem_parcela_gate` (lista do "Liberar escopo").
- Reversão (migration) só é segura enquanto a trilha estiver vazia (gate nunca aberto em produção):
  procedimento no cabeçalho da `1927`.
- O "Item de Backlog" do operador passa a ser a **raiz** da linhagem; quem consumir composições para
  contar Itens deve agrupar por `pcm.sso_raiz_item_backlog` (registrado para a S6).
