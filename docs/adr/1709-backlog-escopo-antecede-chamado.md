---
name: "docs-adr-1709-backlog-escopo-antecede-chamado-md"
description: "Documento Sinérgica SO: ADR-1709 — Backlog é escopo que antecede o Chamado (caderno do Fabrício, dez/2026); fatias S0–S8 e por que planejar o Chamado em Demanda não ganhou RPC nova"
alwaysApply: false
---

# ADR-1709 — Backlog é o escopo que antecede o Chamado; planejar a Demanda reusa a 1861

**Status:** decidida (01/12/2026), pelo dono do produto, para o caderno de negócio do Fabrício
(casos INS-01, BKL-01, BKL-02, OS-01). Complementa a `ADR-1689` (reaproveitar o maquinário
Backlog→Chamado) e **não a edita**. Story: E01-S193.

## Contexto

O caderno do Fabrício descreve o Backlog como **escopo validado e priorizado do Cliente, ainda sem
compromisso de execução**: Pendências técnicas são compostas num Item de Backlog (por ativo), o PCM
libera escopo, todo ou parte, como Chamado em **Demanda**, e só ao planejar nasce a OS que vai ao
Auvo. O glossário (`docs/glossary.md`, Pacote Consolidado) já define Pendência técnica, Item de
Backlog e Demanda assim; o maquinário de banco existe desde 2026 com os gates fechados
(`0375`/`0377`/`0890`/`0895`/`1830`/`1860`, `ADR-1689`).

## Decisão

1. **P-01:** Backlog = escopo que antecede o Chamado. A fila "OS aberta sem data, técnico e tarefa
   Auvo" continua existindo, com o nome **"A planejar"** (renomeação de rótulo na fatia S6).
2. **P-03:** inconformidade de inspeção vira Pendência técnica **e** Item de Backlog na mesma ação
   (fatia S5). O pré-chamado (`PRE-`) vira legado congelado atrás da mesma flag.
3. **P-04:** adiamento sem nova data → o Chamado volta a Demanda e a OS que ainda não foi ao Auvo é
   cancelada com motivo, com histórico preservado (fatia S4). Com `auvo_task_id`, a devolução é
   recusada e exige reconciliação.
4. **Ambiente:** o Backlog novo é testado primeiro no **ambiente E2E isolado**
   (`apps/web/e2e-infra/rodar-e2e-backlog.sh`) e só vai à produção depois de
   `/revisao-adversarial` e do sign-off sobre `chamado_os_gate` (fatia S8,
   `runbooks/backlog-aprovado-ativacao.md`).
5. **Invariante I-2 (nada vai ao Auvo sem Chamado)** tem guarda no servidor (fatia S0, migration
   `1919`): OS sem Chamado vivo, ou com Chamado em `demanda`/`cancelado`, não entra em
   `planejamento`.

## Planejar o Chamado em Demanda: sem RPC nova

A proposta original previa `pcm.sso_planejar_chamado_demanda` + gate próprio
(`sso_planejar_demanda_gate`) para levar o Chamado de Demanda a uma OS em Planejamento. **Ficou
desnecessária**, porque o caminho já existe e é atômico:

- A `1861` (E01-S194) fez `pcm.sso_criar_os_chamado` aceitar Chamado em `demanda`: a OS nasce
  **direto em `planejamento`** e o Chamado vai a `convertido_os`, na mesma transação.
- A interface mediada `pcm.sso_criar_os_chamado_autorizado` (`1037`) já exige a concessão
  `chamado.os.criar` no Cliente e o gate `sso_criacao_os_mediada_gate`; o núcleo exige
  `chamado_os_gate`.
- No Kanban, mover o card sintético do Chamado de Demanda para Planejamento já é permitido
  (`transicaoManualOrdem`) e abre o painel do Chamado com "Criar OS do Chamado"
  (`CriarOsChamado.tsx`, flag `VITE_SSO_CRIAR_OS_CHAMADO_ENABLED`).
- A OS nasce por INSERT já com Chamado, então convive com a guarda I-2. Nada vai ao Auvo: o trigger
  `0011` foi removido pela `0168` (ADR-0015) e a abertura no Auvo é sob demanda.

Uma RPC nova duplicaria a regra de autorização e o lock da 1037/1861 e criaria mais um gate para
abrir em produção, sem ganho de atomicidade. A fatia S3 virou **prova**:
`supabase/tests/E01-S193_planejar_chamado_demanda.test.sql` (permitido + negados: gates fechados
`55000`, sem `chamado.os.criar` `42501`, Cliente errado `42501`) e o e2e
`apps/web/e2e/backlog-planejar-demanda.spec.ts` no ambiente isolado.

**Consequência a registrar para a S8:** em produção, planejar a Demanda exige ligar
`VITE_SSO_CRIAR_OS_CHAMADO_ENABLED` e abrir `sso_criacao_os_mediada_gate` além dos 6 gates do
runbook. Sem isso, o PCM move o card para Planejamento e o painel só diz "não ativado".

## Correções ao plano original (registradas para não se repetirem)

- O trigger `trg_auvo_create_task_on_planejamento` (`0011`) **não existe em produção** desde a
  `0168`; entrar em `planejamento` não abre tarefa no Auvo. A guarda I-2 é defesa em profundidade
  para quando o T−24 ou outra automação ligar.
- `demanda` deixou de ser beco sem saída com a `1861` (ver acima).
- Medição em produção (01/12/2026, só leitura): 0 OS em `planejamento` sem Chamado; 285 OS ativas
  sem Chamado importadas do Auvo (CH-/OS- com `auvo_task_id`), que a guarda I-2 também barra de
  entrar em Planejamento, como o front já fazia.

## Fatias

| # | Fatia | Estado |
|---|---|---|
| S0 | Guarda I-2 no servidor (`1919`) | mergeada (#160) |
| S1 | Ambiente E2E isolado + massa do BKL-01 | mergeada (#162) |
| S2 | Liberar escopo parcial em um passo (`1923`) | #163 |
| S3 | Planejar a Demanda (reuso da 1861; prova) | este ADR |
| S4 | Devolver ao Backlog / à Demanda (P-04) | a fazer |
| S5 | Inspeção → Pendência + Item de Backlog (P-03) | a fazer |
| S6 | Contagens: "A planejar" e "Backlog de escopo" | a fazer |
| S7 | Legado (`PRE-`, `status='backlog'`) | a fazer |
| S8 | Produção: revisão adversarial, sign-off, abertura dos gates | a fazer |
