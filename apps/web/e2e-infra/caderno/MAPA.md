---
name: "apps-web-e2e-infra-caderno-mapa-md"
description: "Documento Sinérgica SO: mapa caso do caderno do Fabrício → massa fictícia local → perfil → situação (E00-S34)"
alwaysApply: false
---

# Mapa do caderno → massa local → perfil (E00-S34)

Caderno: *SSO - Caderno de Teste de Negócio - 2026-12-01* (Fabrício). 27 casos, 10 módulos.
Pilha: `subir-caderno-local.sh` (Supabase local `sso-caderno`, migrations da main, massa de
`seed-caderno.sql`). Main de referência: **b0415d91** (já inclui #150 a #167). Senha de todas as
contas: `caderno-local-somente`. Os e-mails estão em `README.md`.

**Legenda**
- **Coberto**: a massa e o perfil bastam; roda com o perfil padrão (`subir-caderno-local.sh`).
- **Coberto (jornada X)**: precisa subir com `--jornadas X`. Gates e flags abertos SÓ na pilha local.
  É o "ambiente isolado" que o caderno pede para casos Condicionais. Fora o `backlog`, essas
  jornadas estão abertas mas não foram exercitadas de ponta a ponta. Teste de tela pode revelar falta.
- **Parcial**: parte do roteiro roda; a outra parte está bloqueada (motivo na linha).
- **Bloqueado**: não dá para executar localmente hoje (motivo na linha).

Ids: todos começam com `cade0000-0000-4000-8000-`. Abaixo aparece só o sufixo (ex.: `…c00a` = Cliente A).

## Dados-base (valem para todos os casos)

| Item | Dado fictício | Id |
|---|---|---|
| Cliente A | Cliente A — Condomínio Fictício Aurora (Caderno), sigla CAA | `…c00a` |
| Cliente B | Cliente B — Condomínio Fictício Boreal (Caderno), sigla CAB (sem concessão ao Gestor) | `…c00b` |
| Cliente C | Cliente C — Cadastro vazio para EST-01 (Caderno) | `…c00c` |
| Estrutura A | Área Torre A → Local 6º andar → sub-local Hall; Locais Casa de Bombas e Cobertura | `…a0001`, `…b0001..4` |
| Sistemas A | QD-01 (Hall), Extintores Torre A (Hall; EXT-05, EXT-06), VRF Torre A (Cobertura; condensadora + 2 evaporadoras), Bombas de recalque (Casa de Bombas) | `…d0001..4`, `…e0005/6`, `…e0010..12` |
| Grupo | Luminárias do Hall, quantidade 3, sem etiqueta individual | `…f0001` |
| Quatro achados | Pendências técnicas do QD-01 vindas de preventiva Não OK: disjuntor, diagrama, identificação, aterramento | cadeia de `cadeia_pendencias` |
| Técnicos | Ana (líder) e Bruno (eletricista), 8 h/dia; `auvo_user_id` fictício 990100001/2 | `…f1001/2` |
| T | **próxima segunda-feira, 08:00 America/Sao_Paulo** (visita de 8 h úteis, 08–17 com intervalo 12–13) | visita `…a1001` |

OS e Chamados do Cliente A (criados como o Gestor PCM, fases pelo RPC do Kanban; números CH-XXXX da sequência local):

| OS | Status | Para |
|---|---|---|
| Troca de lâmpadas do Hall `…051001` | solicitacao | OS-01 (arrastar para Planejamento) |
| Regular mola da porta `…051002` | planejamento | OS-01, VIS-01 (corretiva) |
| Vazamento no barrilete `…051003` | em_execucao | OS-01 (adiar), MAT-01 (lista), REL-01 (em andamento) |
| Reparo de tomada `…051004` | validacao_pcm, evidência completa (check-in/out, 2 fotos, resposta) | OS-02 (finalizar) |
| Pintura de rodapé `…051005` | validacao_pcm, sem foto | OS-02 (devolver para execução) |
| Limpeza de calha `…051006` | finalizado | POR-01 (avaliar), REL-01 (concluída) |
| Preventiva mensal do QD-01 `…051007` | planejamento, categoria preventiva | OS-01 (fila do mês), VIS-01 |
| Levantamento de luminárias `…051008` | planejamento, categoria levantamento | VIS-01 (levantamento) |
| Troca de vedação `…051009` | planejamento, lista de material da Sinérgica | REL-01 (adiada por material), MAT-02 |
| Visita A do T−24 `…051010` / Visita B `…051011` | planejamento | AUV-01 |
| Falha de envio simulada `…051012` | planejamento + tentativa T−24 bloqueada | AUV-03 |
| Chamado aberto sem OS `…c1020` | Chamado `aberto` (origem portal) | OS-01 (Solicitações), AUV-02 (referência válida) |
| Cliente B `…05b001` | planejamento | isolamento (POR-01, ADM-01) |

Visitas do Cliente A: `…a1001` T (mista: preventiva + corretiva + levantamento, 9 h de estimativa numa janela de 8 h, equipe Ana + Bruno); `…a1002` agora+7 d (AUV-01 A); `…a1003` agora+12 h, `planejada` (AUV-01 B e "visita não confirmada" no Monitor); `…a1004` hoje 08–17 `em_execucao` (REL-01); `…a1005` T+2 d, natureza `extra` (VIS-02).

Retorno de campo simulado (pelo mesmo processador do webhook, sem Auvo): "Fixar placa no hall" sem referência → OS + Chamado provisório (Campo a conciliar, tarefa órfã); "Ruído na porta" com referência ao Chamado `…c1020` → OS vinculada. Para repetir ao vivo com referência válida, use o Chamado `…c1021` (aberto, sem OS): `simular-retorno-auvo.sh "Ruído na porta da garagem" cade0000-0000-4000-8000-0000000c1021`. Chamado que já tem OS recusa a segunda (`novo_vinculo_exige_comando_chamado_os`, regra do 1:N).

## Casos

| Caso | Tipo no caderno | Dados da massa | Perfil de login | Situação local |
|---|---|---|---|---|
| **EST-01** Cadastro e consulta por local | Rodada/evolução | Cliente C vazio (criar Torre A → 6º andar → Hall e buscar "Hall"); Cliente A já com QD-01, EXT-05/06 e grupo de 3 luminárias no Hall | Gestor PCM (ou Inspetor) | **Coberto** para cadastro e pesquisa. Visão consolidada por local: **Coberto (jornada estrutura)** |
| **EST-02** Identidade técnica e QR | Evolução | Extintores Torre A + EXT-05/06; grupo de luminárias; VRF com condensadora e 2 evaporadoras | Gestor PCM | **Parcial (jornada estrutura)**: política de Equipment e códigos/QR abrem localmente. O vínculo Auvo do sistema não existe aqui (sem Auvo), então registre como lacuna de integração. Sistema distribuído (E01-S176) não foi construído |
| **EST-03** Levantamento por planilha e campo | Condicional | Cliente A (árvore); planilha fictícia trazida pelo testador | Gestor PCM | **Coberto (jornada levantamento)**, não exercitado. Envio de fotos de campo pelo Auvo: **bloqueado** (sem Auvo; use upload na tela) |
| **INS-01** Diagnóstico Inicial e inconformidade | Rodada | "Diagnóstico Inicial — Cliente A (Caderno)" (item QD-01 com foto fictícia); "Inspeção Predial — Torre A (Caderno)" com 2 inconformidades | Inspetor (busca) → Gestor PCM (encaminhar) | **Coberto**. Foto: só o caminho; não há arquivo no Storage local, então a miniatura fica vazia |
| **BKL-01** Pendências por ativo e seleção parcial | Condicional | 4 Pendências do QD-01; Gestor com `backlog.promover` e `chamado.escopo.gerir` no A | Gestor PCM | **Coberto (jornada backlog)**: mesmo desenho do E2E `backlog-escopo-compor` (#162/#163) |
| **BKL-02** Backlog visível e retorno de escopo | Condicional | idem + Chamado em Demanda criado no BKL-01 | Gestor PCM | **Coberto (jornada backlog)** para painel e devolução OS→Demanda (#166). Retorno de escopo após adiamento pelo cliente: **parcial** (P-02 ainda aberta) |
| **PLN-01** Rotinas por visita e calendário | Condicional | Cliente A; plano aprovado fictício existe; o rascunho é criado no teste | Gestor PCM (`plano.gerir`) | **Coberto (jornada plano)**, não exercitado. Feriado é declarado no próprio teste |
| **PLN-02** Checklist e preventiva com falha | Condicional | Pendências do QD-01 (Não OK) já existem | Gestor PCM | **Parcial (jornadas retorno + backlog)**: SSO (validar execução, cartão de pendências) roda. Preenchimento do questionário "no Auvo": **bloqueado** (sem Auvo de teste); o simulador só cria OS, não responde questionário |
| **PMO-01** Plano manual a partir do contrato | Condicional | Imóvel + contrato PMOC do Cliente A sem Plano (`…a4001`, `…a4101`) | Gestor PCM (`plano.gerir`) | **Coberto (jornada plano)**, não exercitado. Flag `VITE_SSO_PLANO_PMOC_MANUAL_ENABLED` vem da pasta plano-manutencao |
| **OS-01** Entrada e movimentação do quadro | Rodada | OS em solicitacao/planejamento/em_execucao; preventiva do mês; Chamado aberto | Gestor PCM | **Coberto**. "Sem nova data, devolva a Demanda": só com `--jornadas backlog` (#166, P-04) |
| **OS-02** Retorno de campo e validação | Rodada | OS `…051004` completa e `…051005` incompleta em Validação PCM | Operador PCM (recusa: sem `execucao.validar`) → Gestor PCM | **Coberto** para a OS. "Chamado fica aberto com escopo restante": **Coberto (jornada chamado-1n)**, depende de OS-03 |
| **OS-03** Duas OS no mesmo Chamado | Condicional | Chamado aberto `…c1020` ou um Chamado novo | Gestor PCM (`chamado.os.criar`, `chamado.encerrar`) | **Coberto (jornada chamado-1n)**, não exercitado. ROADMAP: E01-S167 US2 pendente, então o encerramento integral pode falhar |
| **VIS-01** Visita mista e agenda projetada | Rodada | Visita `…a1001` em T com equipe, intervalo e 3 OS de naturezas diferentes | Gestor PCM | **Coberto** (intervalo e equipe na criação: #159). Vincular OS pela tela: **jornada visita**. Horário vindo do Auvo: **bloqueado** (sem Auvo; nenhuma OS tem horário externo) |
| **VIS-02** Reprogramação, visita extra e feriado | Condicional | `…a1001` (reprogramar), `…a1005` extra na mesma semana | Gestor PCM | **Coberto (jornadas visita + plano)**, não exercitado |
| **VIS-03** Capacidade e deslocamentos | Rodada/condicional | 9 h de estimativa em janela de 8 h na `…a1001`; disponibilidade de 8 h/semana por técnico | Gestor PCM | **Coberto** (trechos e Capacidade e Agenda: gates da rodada). Aviso por Visita: **jornada visita** |
| **AUV-01** Envio em T−24 | Condicional | Visitas `…a1002` (+7 d) e `…a1003` (+12 h) com OS | Gestor PCM (`visita.confirmar`) | **Parcial**: confirmar e ver elegibilidade/Monitor roda. Envio e "tarefa no Auvo": **bloqueado**. Precisa do Auvo de teste e das 4 travas do T−24 (Vault, `SSO_T24_DESPACHAR_ENABLED`, 2 provas SHA). Os gates `t24_produtor`/`t24_cancelamento` ficam fechados de propósito |
| **AUV-02** Tarefa de campo com e sem referência | Rodada | "Ruído na porta" (vinculada ao `…c1020`) e "Fixar placa no hall" (provisório) já processados; repetir com o simulador | Gestor PCM (`execucao.validar`) | **Coberto com simulador**. A evidência é "simulação", não "integração real" (o caderno pede para registrar isso) |
| **AUV-03** Monitor e contingência | Rodada/condicional | Falha de envio (3 tentativas, motivo HTTP 422), visita não confirmada (`…a1003`), tarefa órfã (provisório) | Gestor PCM (com `execucao.contingencia_auvo`) × Operador PCM (sem) | **Coberto** para o Monitor e a recusa por capacidade. Confirmar a contingência chama `pcm-auvo-open-task`: **bloqueado** localmente (edge desligado, sem Auvo). Registre "só conferência" |
| **MAT-01** Lista de texto e conferência por item | Rodada/condicional | Lista `…a3001` da OS `…051003`, responsabilidade Cliente, texto "2 pincéis / 4 lixas / 1 rolo" | Gestor PCM (`material.gerir`) | **Parcial**: texto íntegro e estruturação rodam. Estado por item e "informação do cliente × conferência em campo": **bloqueado** (situação é por lista; P-07/P-08) |
| **MAT-02** Compra Sinérgica e solicitação direta | Condicional | Lista `…a3002` da Sinérgica, 11 anéis de vedação, OS `…051009` | Gestor PCM; Síndico A para o recorte do portal | **Parcial**: registro e consulta na Central rodam. Quantidade parcial (10 de 11): **bloqueado** (não existe; P-07). Portal de materiais: flags desligadas também localmente (fora das jornadas) |
| **DSP-01** Despesa da visita pelo PCM | Condicional | Visita `…a1001` e OS vinculadas; despesa lançada no teste | Gestor PCM (`despesa_visita.gerir`) → Financeiro | **Coberto (jornada despesas)**, não exercitado. Comprovante: o bucket vem do `supabase/manual-rollout/E01-S180-storage-coordenado.sql`, que este script não aplica. Sem ele, o upload falha |
| **COM-01** Orçamento opcional e proteção de custos | Rodada/condicional | OS do Cliente A; Comercial e Gestor com `orcamento.*` e `custo.ler` | Comercial / Gestor PCM; Síndico A para a versão do cliente | **Coberto** no SO (valores em reais desde #157). Versão do cliente no portal: **bloqueado** (flags de portal de proposta desligadas, fora das jornadas) |
| **FIN-01** Faturável nasce da operação | Rodada/condicional | Origem gerada no DSP-01/MAT-02; fila "A Faturar" (#158) | Financeiro (`faturavel.efetivar`) | **Parcial**: a fila existe (#158). Depende de origem elegível criada no próprio teste (DSP-01 com a jornada despesas). Não há faturável pré-semeado |
| **REL-01** Planejamento e relatório da visita | Rodada/evolução | Visita de hoje `…a1004` com OS concluída, em andamento e adiada por material; extra de campo do simulador | Gestor PCM; Síndico A para abrir link de OS | **Coberto** para a tela. Formato desejado (status por item, motivo, links) é evolução |
| **REL-02** Mensal e indicadores | Evolução | OS e visitas do mês corrente no A | Gestor PCM | **Coberto** para o relatório por período. A massa não monta a carteira de 40 h de backlog (o indicador não existe; evolução) |
| **POR-01** Contagem e avaliação de OS | Rodada | OS aberta (várias) e finalizada `…051006` no A; OS do B para isolamento | Síndico A (e Síndico B na contraprova) | **Coberto** (#145, #146, #150, #154 na main) |
| **ADM-01** Permissões por cliente e revogação | Rodada | Gestor (A e C) × Operador (sem capacidade); Cliente B fora do escopo; conta `caderno-revogavel` | Administrador; Gestor; Operador; Conta a revogar | **Coberto** (revogação derruba a sessão no próximo request: #161). Escopo por Cliente em Chamado/OS/listas: jornada `escopo-cliente` (E00-S46) |
| **INT-01** API de levantamento e MCP | Condicional | Cliente A; Gestor com `cadastro.gerir` | Gestor PCM (JWT local) | **Parcial (jornada levantamento + `CADERNO_EDGE=1`)**: as funções `pcm-api-dominio`/`pcm-mcp` sobem no edge-runtime local, mas não foram exercitadas aqui |

## Placar

| Situação | Casos |
|---|---|
| Coberto (perfil padrão) | INS-01, OS-01, OS-02, VIS-01, VIS-03, AUV-02 (simulador), AUV-03 (monitor), COM-01 (SO), REL-01, REL-02, POR-01, ADM-01, EST-01 (cadastro) |
| Coberto com jornada local | BKL-01, BKL-02 (backlog, exercitado por E2E); EST-01 visão por local, EST-03, PLN-01, PMO-01, OS-03, VIS-02, DSP-01 (abertos, não exercitados) |
| Parcial | EST-02, PLN-02, AUV-01, MAT-01, MAT-02, FIN-01, INT-01 |
| Bloqueado por inteiro | nenhum |

O que bloqueia as partes "Parcial" é sempre um destes motivos:
1. **Sem Auvo de teste**: envio T−24, questionário de campo, horário externo, contingência efetiva, vínculo Equipment.
2. **Regra ainda não construída ou com decisão pendente**: estado por item e quantidade parcial de material (P-07/P-08), sistema distribuído (E01-S176), encerramento integral do Chamado 1:N (E01-S167 US2).
3. **Portal de proposta e de materiais**: flags fora das jornadas abertas.

## O que foi provado na pilha (01/12/2026, main 0b5452a1 via scripts/sl/run, CLI 2.114.0)

- `subir-caderno-local.sh --reset --jornadas todas --app`: migrations do zero, massa aplicada, gates
  abertos (rodada 4; estrutura 44, levantamento 60, backlog 63, plano 109, retorno 25, chamado-1n 12,
  visita 33, despesas 8; nenhum pulado), app em :5181 apontando para `127.0.0.1:57421` (sem o ref de
  produção) com as flags do `netlify.toml` + jornadas.
- Login pela API local: as 9 contas entram.
- Portal: Síndico A só vê OS do Cliente A (15); Síndico B só vê as do B (2).
- Monitor T−24 (Gestor, Cliente A): `falha_envio`, `tarefa_orfa` e `visita_nao_confirmada`. Gestor no
  Cliente B e Operador no A recebem `sem_acesso`. Campo a conciliar: "Fixar placa no hall".
- OS-02 (em transação desfeita): Operador finaliza → `sem_acesso`; Gestor finaliza a OS em Validação
  PCM; Gestor tenta Solicitação → Finalizado → "A OS só é finalizada depois da validação do PCM.";
  devolver Validação PCM → Em execução passa.
- Travas: seed sem `app.caderno_permitir_seed` recusa; banco com usuário fora de `.invalid` recusa;
  segunda execução não recria nada (idempotente). Simulador: sem referência → provisório; com o
  `…c1021` → `referencia_chamado`.
- Auvo morto por construção: cada cadastro gera `fn_auvo_enqueue: secrets do Vault ausentes — drain
  imediato pulado`. O outbox acumula (23 linhas) e nada sai.

Não provado aqui: as telas das jornadas condicionais (exceto o que o E2E do backlog já cobre) e o
roteiro de navegação em si, que é a fase seguinte.

## Integrações na pilha local

| Integração | Situação | Por quê |
|---|---|---|
| Auvo (saída) | desligada | Vault vazio: os gatilhos pg_net (`auvo_trigger_project_url`) não têm destino. Edge-runtime não sobe. O outbox pode ganhar linhas, mas nada drena. `t24_produtor`/`t24_cancelamento` fechados |
| Auvo (retorno) | simulada | `simular-retorno-auvo.sh` usa o processador real do webhook com envelope fictício (contrato `caderno-simulado-v1`) |
| WhatsApp / Atendimento (Evolution, Zé) | desligada | sem `config.integracoes` ativa, sem secret `ze_agent_project_url`, edge desligado |
| E-mail | simulado | Auth local manda para o Mailpit da pilha. `portal-notificar-email` não é chamado (Vault vazio) |
| Mercado Pago | desligada | integração inativa no banco local, sem credencial |
| LLM (OpenRouter) | desligada | edge desligado, sem chave |
