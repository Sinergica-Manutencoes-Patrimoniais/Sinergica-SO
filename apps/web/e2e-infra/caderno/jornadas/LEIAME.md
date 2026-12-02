---
name: "apps-web-e2e-infra-caderno-jornadas-leiame-md"
description: "Documento Sinérgica SO: jornadas condicionais da pilha local do caderno (gates e flags só locais, E00-S34)"
alwaysApply: false
---

# Jornadas condicionais da pilha do caderno

Cada jornada tem dois arquivos, aplicados só na pilha local `sso-caderno`:

- `<nome>.gates`: gates de banco abertos (`update … set habilitado = true`).
- `<nome>.flags`: flags `VITE_*` ligadas no app local (somam-se às do `netlify.toml`).

`rodada.gates` entra sempre (gates que produção já abriu fora de migration).

Como as listas foram geradas (01/12/2026, main b0415d91): para cada pasta de tela
(`apps/web/src/features/pcm/interfaces/<pasta>`), as flags são todas as `VITE_SSO_*` citadas na pasta, e
os gates são todos os `*_gate` citados no código das RPCs que a pasta chama, com fecho transitivo de
até 4 níveis por nome de função (catálogo `pg_proc` de um banco com as migrations da main). Ficam
de fora os gates que produzem efeito externo: `t24_produtor`, `t24_cancelamento`, `outbox`,
`reserva_equipment`, `_sync_`. Mesmo os que entraram não alcançam integração: Vault vazio, sem
credenciais, edge-runtime desligado.

| Jornada | Pastas de origem | Casos |
|---|---|---|
| estrutura | estrutura-tecnica, codigos-publicos | EST-01 (visão por local), EST-02 (QR, códigos) |
| levantamento | levantamentos, importacao-plano | EST-03, INT-01 |
| backlog | pendencias-tecnicas + os 9 gates do E2E isolado (seed-backlog-e2e.sql) | BKL-01, BKL-02, PLN-02 (cartão) |
| plano | plano-manutencao, calendario-contratual | PLN-01, PMO-01 |
| retorno | retorno-campo | PLN-02 |
| chamado-1n | chamados-os + jornada `chamado-multiplas-os` | OS-02 (Chamado com escopo restante), OS-03 |
| visita | visitas, capacidade-agenda | VIS-01, VIS-02, VIS-03 |
| despesas | despesas-visita | DSP-01 |
| comercial | orcamento-operacional e Portal | COM-01 (parcelas, publicação local e leitura pelo Síndico) |
| auvo-t24 | livro de tentativas e despacho | AUV-01 (exige `scripts/sl/e2e subir --edge` com contrato fictício) |
| origem-campo | origem-campo (triagem do Campo a conciliar; `VITE_SSO_TRIAGEM_CHAMADO_CAMPO_ENABLED` não está no `netlify.toml`) | AUV-02 |
| escopo-cliente | (servidor: `config.sso_escopo_cliente_config`, E00-S46/ADR-1713) | ADM-01 (Gestor não vê nem cria no Cliente B) |

Abrir uma jornada aqui **não** é decisão de ativação em produção: é o "ambiente isolado" que o
caderno pede para os casos Condicionais. Só a jornada `backlog` foi exercitada por E2E; as demais
estão abertas, não provadas (ver MAPA.md).

O despacho T−24 fica fora de `--jornadas todas`. Para exercitá-lo, use a jornada `visita` com
`auvo-t24`, a Edge Function apontando ao simulador local e o cron desativado. O contrato de leitura
e as duas impressões digitais usados nesse ensaio são fictícios e valem apenas para o simulador.

A jornada `estrutura` liga a consulta por código para o QR. A listagem de aliases segue a etapa
privada do ADR-0992 e depende de concessão operacional própria.

## Gates acrescentados na execução de 01/12/2026

A geração varre só as pastas de tela. RPCs chamadas por adapters de `infrastructure/` ficaram de fora.
Acrescentados à mão depois da execução do caderno: `pcm.sso_aprovacao_versao_esperada_gate` (plano: aprovar
Plano) e `pcm.sso_reserva_criacao_visita_gate` (visita: criar Visita). Ainda faltam, para revisar o lote do
levantamento, os gates de conferência e classificação (`conferencia_desabilitada`, `classificacao_desabilitada`).
Relatório: `~/.orca/bots/devinho/reports/sinergica-caderno-fabricio-2026-12/execucao-local/relatorio.md`.
