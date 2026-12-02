---
name: tasks-E00-S32-atualizar-specs-e2e-pendentes
description: Decomposição — atualizar os 43 testes E2E pendentes sem fixture de produção.
alwaysApply: false
---

# Tasks — Atualizar os testes E2E pendentes

> Story aberta em 2026-11-27 pela E00-S31; **concluída em 2026-12-01**. Lista viva:
> `apps/web/e2e-infra/pendentes.ts` (hoje só com itens `defeito`).
>
> PRs: #152 Comercial (7 testes + flags de produção no dev server + concessões/dados fictícios no
> seed), #164 Financeiro (10), #168 PCM operação e ferramentas (13), #175 ativos/360, inspeções e
> assessment (10). Suíte padrão: 45 → 87 testes, 0 falhas após `supabase db reset`.

## Plano
| #  | Task | Cobre AC | Depende de | Gate (comando) | Status |
|----|------|----------|------------|----------------|--------|
| T1 | Atualizar seletores/fluxo dos 28 `desatualizado` e tirá-los de `pendentes.ts` | AC-1, AC-4 | — | `apps/web/e2e-infra/rodar-e2e-local.sh` após `supabase db reset` | feito (#152, #164, #168, #175) |
| T2 | Trocar o dado de produção dos 4 `producao` por dado fictício (teste ou `seed-e2e.sql`) | AC-1, AC-2, AC-4 | — | idem + `grep` sem nome/número de produção nos specs | feito — só restam menções em comentários explicando a troca |
| T3 | Criar o dado fictício dos 3 `dado-local` | AC-1, AC-2, AC-4 | — | idem | feito |
| T4 | Apurar e reclassificar os 7 `a-confirmar`; apagar com justificativa o que for obsoleto | AC-3, AC-5 | — | idem | feito — "Editar identificador com confirmação" obsoleto pela E01-S165, trocado pela regra atual (#175) |
| T5 | Isolar a Edge Function/Auvo do `assessment` ou justificar a permanência como `ambiente` | AC-1, AC-4 | — | idem | feito — o teste cobre o erro tratado (sem credenciais Auvo no Vault local) |
| T6 | Defeito real de produto achado no caminho vira story/PR próprio | AC-5 | T1–T5 | PR separado linkado | feito — reportados ao coordenador; competência do dia 1º corrigida no #156 |

## Defeitos que ficaram em `pendentes.ts` (categoria `defeito`)
- `backlog-gut.spec.ts`: tooltip da fila do Backlog sem Observação/descrição (`resumoParaOrdem`
  zera os campos desde 705c0ae8, E01-S145).
- `clientes-marcacoes.spec.ts` › "marcação do cliente aparece na Visão 360": regressão da E01-S91
  no redesign da E01-S163 (f4a71152).
- `identificador-ativo.spec.ts` › "2º componente do mesmo prefixo recebe o NN seguinte": o 2º
  cadastro na mesma sessão volta a pedir as siglas já gravadas (prévia "—") até recarregar.

Voltam à suíte quando o item de defeitos for corrigido. Observação sem teste pendente: a
importação de questionário Auvo mostra a mensagem crua do SDK (`importarQuestionarioAuvo` não usa
`erroDetalhado`).
