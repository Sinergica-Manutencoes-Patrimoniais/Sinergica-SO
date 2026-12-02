---
name: adr-1713-escopo-por-cliente-em-todo-o-sistema
description: Escopo por Cliente vale para tudo (leitura, criação e ação em Cliente, Chamado, OS, Visita, ativos e relatórios), não só para ações mediadas. Regra de concessão, RLS restritiva aditiva, guarda nas RPCs SECURITY DEFINER e plano em fatias.
alwaysApply: false
---

# ADR-1713 — Escopo por Cliente em todo o sistema (P-12)

**Status:** decidida (01/12/2026) — desenho aprovado pelo coordenador; perguntas 1–5 respondidas (técnicas pelo coordenador, de negócio pelo dono; ver *Decisões*). Story: E00-S46. Implementação: F0 (migration 1932) e F1 (migration 1933).
Não edita ADR-0029 nem ADR-1676: complementa (o que lá vale para a *ação mediada* passa a valer
também para *ver e escrever* o dado do Cliente).

## Contexto

Decisão do dono (01/12, P-12): o escopo por Cliente vale para **tudo**. Um usuário interno só vê e só
cria/age em Chamado, OS, listas e telas de Clientes em que tem concessão.

No caderno (ADM-01) o Gestor PCM (papel `supervisor`, concessões só nos Clientes A e C) viu o Cliente B
nas listas e criou o CH-0020 no B. Causa: hoje há dois mecanismos que não se falam.

| Mecanismo | Onde vale | Escopo por Cliente? |
|---|---|---|
| `config.sso_autorizar_acao(acao, cliente)` (ADR-0029) | ~765 RPCs mediadas (validar, Monitor, Visita, Plano, capacidades…) e 16 tabelas com policy de leitura por capacidade (`visitas`, `planos_manutencao`, `despesas_visita`…) | **Sim** |
| Claim `user_modulos` do JWT (`pcm:leitura/escrita`…) | Policies de acesso direto de ~45 tabelas por Cliente (`clientes`, `chamados`, `ordens_servico`, `areas`, `tickets`, `lancamentos`, `oportunidades`…) e ~105 RPCs SECURITY DEFINER que não chamam `sso_autorizar_acao` | **Não** — módulo vale para todos os Clientes |

### Inventário (banco local, migration 1908; números exatos saem do teste de catálogo da F0)

- **Tabelas com `cliente_id`/`client_id`:** pcm 261, financeiro 26, comercial 15, atendimento 5.
  Destas, **225 + 23 + 12 não têm policy** (FORCE RLS = negado; só RPC definer alcança) — o risco
  delas está nas RPCs, não no RLS.
- **Acesso direto só por módulo (sem escopo de Cliente) — corrigir com RLS:**
  - *Cliente/Chamado/OS:* `pcm.clientes`, `chamados`, `chamados_eventos`, `chamados_anotacoes`,
    `chamados_interacoes`, `ordens_servico`, `os_notas`, `os_status_eventos`, `os_equipamentos_auvo`,
    `auvo_task_snapshots`, `requisicoes_servico`, `tickets`, `cliente_responsaveis`, `marcacoes`
    (via `clientes`).
  - *Visita/agenda/preventiva:* `agenda_tecnico`, `planos_preventivos`, `ocorrencias_preventivas`,
    `avaliacoes_preventivas`, `achados_preventivos`, `plano_versoes`, `rotinas_manutencao`,
    `regras_visita_contratual` (estes quatro últimos via pai).
  - *Ativos/estrutura:* `areas`, `locais` (via `areas`), `local_tipos`, `sistemas`, `sistema_itens`,
    `equipamentos` (+ `equipamentos_cache`), `inspecoes`, `inspecao_itens`, `laudos_spda`,
    `laudo_spda_pontos`, `pmoc_properties` e filhos `pmoc_*`, `pcm_equipment`,
    `ferramenta_alocacoes_cliente`.
  - *Relatórios/Portal (lado interno):* `relatorios_cliente_publicados`, `portal_notificacoes`,
    `portal_satisfacao`, `orcamento_decisoes`, `orcamentos_servico`.
  - *Comercial:* `oportunidades` (+ `oportunidade_eventos`), `propostas` e filhos (via
    `oportunidades`), `proposta_decisoes`, `contratos`; view `propostas_sem_custos` (definer: filtrar).
  - *Financeiro:* `lancamentos` (+ `lancamentos_eventos`, `cobrancas`, `cobrancas_eventos`,
    `regua_envios`, `provisoes_imposto` via lançamento), `contratos`, `regras_classificacao`.
  - *Atendimento:* `conversas` (+ mensagens/eventos), `cliente_alma`, `cliente_memoria_resumo`,
    `config_ze`, `entrevista_sessao` — **fora** por decisão do dono (ver *Atendimento fica fora*).
- **Views:** quase todas `security_invoker` (herdam o RLS). Exceções definer: `pcm.portal_*`,
  `comercial.portal_*` (só síndico, fora daqui), `comercial.propostas_sem_custos` (interna — entra
  na F5), `pcm.auvo_sync_*` (saúde da integração, sem dado de Cliente — fora).
- **RPCs SECURITY DEFINER executáveis por `authenticated` que tocam Cliente sem `sso_autorizar_acao`:**
  235. 44 são do Portal (síndico, já presos a `config.usuario_cliente`), ~86 são wrappers
  `*_mediada/_seguro/_autorizada` que delegam a uma função que checa (a confirmar uma a uma) e
  **~105 restantes** a triar: listas (`config.sso_listar_clientes`, `sso_listar_fila_preventiva_pcm_v3`,
  `sso_listar_contratos_pmoc_sem_plano`…), relatórios/cockpit (`financeiro.fn_rentabilidade_cliente_mes`,
  `fn_custo_os_por_cliente_mes`), comandos (`fn_ativar_contrato`, `fn_criar_plano_faturamento`,
  `fn_criar_assessment_pre_venda`, `sso_receber_xlsx_atestado`…) e Atendimento
  (`fn_listar_clientes_para_vinculo`, `fn_vincular_conversa_cliente`).
- **Edge Functions com `service_role` acionadas por usuário** (contornam RLS): `pcm-api-dominio`,
  `pcm-mcp`, `pcm-auvo-open-task`, `pcm-auvo-create-task`, `pmoc-generate-pdf`, `pcm-os-gerar-titulo`,
  `*-seguro` (anexos/fotos/documentos) e `pcm-estrutura-xlsx-receber`/`pcm-cronograma-xlsx-receber`.

## Decisão

### 1. Regra de concessão (o que é "ter escopo no Cliente C")

O usuário interno ativo tem C no escopo se, e só se, **uma** destas vale, avaliada no estado atual
do banco a cada request (não no JWT — revogação tem efeito imediato, como em ADR-1707):

1. **Escopo global por papel:** `papel = 'superadmin'` (o "Administrador" do caderno). *Pergunta 1.*
2. **Concessão ativa em C:** existe `config.sso_concessoes` ativa com `cliente_id = C`, individual ou
   pelo perfil ativo do usuário, **de qualquer ação** (inclusive a nova ação de leitura
   `cliente.acessar`, para quem só precisa ver o Cliente sem nenhuma capacidade operacional).
3. **Concessão global:** concessão ativa com `cliente_id is null` (já é "todos os Clientes" em
   `sso_autorizar_acao`), de qualquer ação.

`cliente-sindico` não muda: o escopo dele é o vínculo de `config.usuario_cliente` (o mesmo do Portal),
o que permite à policy restritiva não ter ramo especial para o síndico. O escopo **não substitui** o
módulo: ver Chamado exige `pcm:leitura` **e** C no escopo; criar exige `pcm:escrita` **e** C no
escopo. Ação mediada continua exigindo a concessão da ação (inclusive para superadmin — papel não
basta, comportamento atual mantido).

Linha **sem Cliente** (`cliente_id is null`, p. ex. lançamento financeiro avulso, ticket/conversa
não identificada, equipamento sem cliente) não é dado de Cliente: segue só a regra de módulo.
Catálogos globais (funcionários, ferramentas, tipos de tarefa, questionários, contas bancárias,
marketing) ficam fora.

Criar **Cliente novo** exige escopo global (o criador não teria concessão no Cliente que ainda não
existe). Decidido pelo dono (Pergunta 3).

Os papéis com escopo global ficam em `config.sso_escopo_cliente_config.papeis_globais` (padrão
`{superadmin}`, decisão do dono na Pergunta 1). Mudar a resposta é um UPDATE auditado nessa linha, não
uma regra nova; `cliente-sindico` nunca entra (CHECK).

### 2. Funções centrais (schema `config`, SECURITY DEFINER, `search_path = ''`, STABLE)

- `config.sso_escopo_cliente_global() → boolean`
- `config.sso_clientes_no_escopo() → uuid[]` (vazio se nenhum; não usado quando global)
- `config.sso_cliente_no_escopo(p_cliente uuid) → boolean` (`null` → `true`: linha sem Cliente)
- `config.sso_exigir_cliente_no_escopo(p_cliente uuid)` → `raise 42501 'sem_acesso'` (mesmo código
  que as mediadas já devolvem, para a tela reaproveitar a mensagem)
- Gate `config.sso_escopo_cliente_config.habilitado` (linha única, como os gates do projeto, sem
  grant para a API, mudança auditada em `audit.events`): desligado → `sso_escopo_cliente_global()`
  devolve true e nada muda (comportamento de hoje). Ver Rollout.
- Sessão de sistema (GUC `role` diferente de `authenticated`/`anon`: migration, cron, trigger como
  dono, `service_role`) não é escopada; `authenticated` sem claims **não** conta como sistema.
- O papel do JWT tem de bater com o do banco (mesma regra de `sso_autorizar_acao`).
- `config.sso_relatorio_impacto_escopo_cliente()` (só superadmin, ignora o gate): por usuário interno
  ativo, módulos, escopo global e quantos Clientes ativos perderia se o gate ligasse.

### 3. RLS: policy **RESTRICTIVE** aditiva, sem reescrever as policies atuais

Em cada tabela do inventário entra uma policy `as restrictive for all to authenticated`:

```sql
using (cliente_id is null
       or (select config.sso_escopo_cliente_global())
       or cliente_id = any ((select config.sso_clientes_no_escopo())::uuid[]))
with check (mesma expressão)
```

- Restritiva soma com AND às permissivas existentes: módulo continua valendo, nada é afrouxado,
  migration só aditiva (constitution).
- `(select …)` vira initplan: uma avaliação por query, não por linha (uuid[] pequeno).
- Nome da policy: `escopo_cliente*` (o lint procura por ele). `pcm.clientes` tem quatro: leitura,
  alteração e exclusão pelo escopo; **criação só com escopo global**.
- **Filhos sem `cliente_id`** (eventos, anotações, `locais`, `pmoc_*`, `proposta_*`…): restritiva
  `exists (select 1 from <pai> p where p.id = <fk>)` — o RLS do pai (já restrito) decide.
- `WITH CHECK` cobre criar Chamado/OS no Cliente fora do escopo (o CH-0020) e *mover* linha para
  Cliente fora do escopo via UPDATE.

### 4. RPCs SECURITY DEFINER (contornam RLS — o ponto mais arriscado)

- Comando com Cliente explícito ou derivável (OS → `client_id`, Chamado → `cliente_id`, Visita…):
  `perform config.sso_exigir_cliente_no_escopo(v_cliente)` **depois** de resolver o Cliente pela
  linha travada (não pelo parâmetro do cliente, para não aceitar id forjado).
- Listas/relatórios/cockpit: filtrar `where cliente_id = any(config.sso_clientes_no_escopo()) or
  global` — agregado conta só Clientes do escopo (Gestor não vê total de B no cockpit).
- RPC que já chama `sso_autorizar_acao(acao, C)` **não muda**: concessão da ação em C implica C no
  escopo.
- Mudança de corpo de RPC = `create or replace` em migration nova (nunca editar migration aplicada).
- **Lint de catálogo (pgTAP, F0, `E00-S46_escopo_cliente_lint.test.sql`):** lista toda função
  SECURITY DEFINER (não trigger) executável por `authenticated` em pcm/comercial/financeiro/config/
  public que lê Cliente, Chamado ou OS e não chama — **direta ou transitivamente** (fecho por nome
  `schema.funcao(`) — `sso_autorizar_acao`, `sso_exigir_cliente_no_escopo`/`sso_clientes_no_escopo`
  nem uma função do Portal presa a `usuario_cliente`. Na main + F1 o resíduo é de 18: 9 isentas com
  motivo escrito (só superadmin, que é global; Portal do síndico; a própria guarda) e 9 pendentes
  (F2, F4, F5). Nenhuma de Chamado/OS: o caminho do CH-0020 era RLS de tabela, não RPC. Começa com uma **baseline** (lista nominal) que cada fatia
  só pode **encolher**; função nova fora da regra quebra a CI. Mesmo para policies: lint que exige a
  restritiva em toda tabela com `cliente_id` (ou filha por FK de uma) e policy permissiva para
  `authenticated` que não seja só por capacidade. Baseline depois da F1: 48 tabelas (F2–F5).

### 5. Edge Functions com `service_role`

Antes de qualquer leitura/escrita com o cliente de serviço, a função chama, **com o JWT do
usuário**, `config.sso_exigir_cliente_no_escopo` (ou uma RPC mediada que já checa). Teste Deno por
função: usuário fora do escopo → 403 `sem_acesso`.

### 6. Tela

Nada de regra nova na interface: listas e seletores de Cliente passam a vir filtrados pelo servidor.
A tela só precisa (a) mostrar `sem_acesso` como mensagem legível onde hoje vaza o código cru
(OS-02/AUV-03) e (b) invalidar as chaves de query de Cliente quando a concessão muda.

### Rollout (dado em produção)

Ligar o escopo **tira acesso** de quem hoje opera só por módulo e não tem nenhuma concessão (ex.:
equipe de Atendimento, Financeiro/Comercial sem concessão por Cliente). Por isso:

1. Fatias entram com o gate **desligado em produção** e ligado na pilha local/CI/caderno.
2. A F0 entrega `config.sso_relatorio_impacto_escopo_cliente()` (só superadmin): usuário ativo ×
   módulo × Clientes que perderia.
3. O dono decide as concessões (`cliente.acessar` ou ações) a dar antes de ligar — *Pergunta 2*.
4. Ligar o gate em produção é passo do `@devops` após homologação, reversível (desligar o gate).

## Plano em fatias (cada uma: migration(s) própria(s), pgTAP positivo e negativo por tabela/RPC,
e2e na pilha do caderno com os perfis Administrador/Gestor/Operador/Financeiro/Comercial/síndico,
revisão adversarial independente antes do merge)

| Fatia | Conteúdo | Fecha |
|---|---|---|
| **F0** Fundação | Funções centrais, gate, ação `cliente.acessar`, relatório de impacto, lints de catálogo com baseline, glossário ("Escopo do usuário") | — |
| **F1** Cliente/Chamado/OS | Restritivas em `clientes`, `chamados*`, `ordens_servico`, `os_*`, `requisicoes_servico`, `tickets`, `cliente_responsaveis`; RPCs de lista/criação/Kanban/Visão 360 da baseline; e2e ADM-01 (Gestor não vê B nas listas, não cria Chamado/OS em B, recebe `sem_acesso` por API) | **ADM-01 / CH-0020** |
| **F2** Visita/Agenda/Preventiva/Plano | `agenda_tecnico`, `planos_preventivos`, ocorrências/avaliações/achados, filhos de plano; RPCs de fila preventiva, reservas, calendário da baseline | |
| **F3** Ativos e estrutura | `areas`, `locais`, `local_tipos`, `sistemas`, `sistema_itens`, `equipamentos*`, inspeções, laudos, `pmoc_*`; RPCs de staging/xlsx/grupos da baseline | |
| **F4** Relatórios, Cockpit e Portal (lado interno) | `relatorios_cliente_publicados`, `portal_notificacoes/satisfacao`, `orcamento_decisoes`, `orcamentos_servico`; agregados de Gestão/Cockpit e relatórios do Cliente/Dia/Planejamento | |
| **F5** Comercial e Financeiro por Cliente | `oportunidades`, `propostas*` (via oportunidade), `contratos` (2), `lancamentos*`, `cobrancas*`, `regras_classificacao`; view `propostas_sem_custos`; RPCs `fn_ativar_contrato`, `fn_rentabilidade_cliente_mes`… | |
| **F6** Edge Functions | Checagem com JWT do usuário nas funções `service_role` listadas; testes Deno | |
| **F8** Ativação | Baseline do lint zerada, relatório de impacto revisado com o dono, gate ligado em produção pelo `@devops` | P-12 |

## Consequências

- Positivo: uma regra só (concessão) para ver, criar e agir; isolamento entre Clientes testado no
  banco; lint impede regressão em RPC/tabela nova.
- Custo: subconsulta (initplan) por query nas tabelas de acesso direto; ~105 RPCs a triar e
  regravar em migrations novas; testes pgTAP crescem (2 por tabela/RPC no mínimo).
- Risco: perda de acesso em produção se o gate ligar antes das concessões — mitigado pelo gate e
  pelo relatório de impacto.
- Conflito de numeração: outras sessões criando migrations/ADRs; cada fatia confere PRs abertos
  antes de numerar.

## Atendimento fica fora

Decisão do dono (01/12, Pergunta 4): Atendimento (Zé, conversas, memória do Cliente, configuração do
Zé, entrevista) **não** entra no escopo por Cliente. O Zé fala com todos os Clientes, a conversa nasce
sem Cliente identificado e a caixa é compartilhada pela equipe; escopar por concessão cortaria o
atendimento. A F7 saiu do plano; o lint não olha o schema `atendimento`.

## Revisão adversarial do #192 (02/12/2026)

- **MÉDIO-1 (corrigido na 1933):** filhas com `cliente_id` próprio e pai Chamado/OS (`os_notas`,
  `chamados_interacoes`, `requisicoes_servico`, `sso_devolucoes_os_demanda`) conferiam só o
  `cliente_id` da linha. Um Gestor com escopo no A gravava nota na OS do B declarando
  `cliente_id = A`. A restritiva passou a exigir também `exists` no pai **com o mesmo Cliente**
  (pai visível pelo RLS dele); `requisicoes_servico.chamado_id` nulo continua aceito. pgTAP com
  `cliente_id = A` e pai do B no insert e no update.
- **Baixo 1 (corrigido no lint):** a restritiva só conta como escopo se a expressão tiver
  `sso_clientes_no_escopo` ou `exists` no pai; `sso_escopo_cliente_global` sozinho não basta.
- **Baixo 2 (F2, feito):** `sso_exigir_cliente_no_escopo(null)` passa, porque nulo é "linha sem Cliente".
  Em RPC de comando, Cliente nulo tem de ser recusado antes (ou por uma variante estrita da guarda)
  para um id inexistente não virar "sem Cliente". Toda RPC que adotar a guarda a partir da F2
  segue essa regra.
- **Baixo 3 (F8):** com o gate ligado, a equipe de Atendimento sem concessão perde a leitura de
  Cliente/Chamado/OS (as tabelas de `atendimento` ficam fora, as de `pcm` não). Decidir na F8, com o
  relatório de impacto: dar `cliente.acessar` global à equipe ou outro caminho.

## F2 (02/12/2026, migration 1937) — Preventiva e Agenda

- Restritivas em `agenda_tecnico` e `planos_preventivos` (coluna) e em `ocorrencias_preventivas` →
  `avaliacoes_preventivas` → `achados_preventivos` (filhas, pelo pai; achado com `backlog_os_id` só
  com a OS visível). Ativo de outro Cliente num plano já é recusado pelo trigger
  `trg_plano_preventivo_validar_alvo`, então não precisou de conferência extra na policy.
- **Guarda estrita** (baixo 2): `sso_exigir_cliente_no_escopo(null)` passa a recusar (42501
  `sem_acesso`). `sso_cliente_no_escopo(null)` segue true: semântica de linha, usada só em policy.
- `sso_estados_legadas_inertes` passa pela guarda (saiu da baseline).
- Lint de RPC: `sso_escopo_cliente_global` sozinho não conta mais como guarda (nit da reverificação).
- Visita, ciência, confirmação, equipe, Plano de Manutenção e calendário já tinham leitura só por
  capacidade (`sso_autorizar_acao` por Cliente) e não entram na baseline.
- Baseline depois da F2: 43 tabelas e 8 RPCs (F3–F5).
- `pcm.sso_listar_excecoes_materiais_os`: recriada na própria F2 sobre o corpo do #207 (P-07,
  1936_E01-S179), com a guarda de escopo antes da checagem de `material.gerir`. A ação já implicava
  o Cliente no escopo; a guarda explícita é defesa em profundidade.

## F3 (02/12/2026, migration 1938) — Ativos e estrutura

- Restritivas `escopo_cliente` nas 20 tabelas da baseline F3:
  - coluna do Cliente: `areas`, `local_tipos`, `ferramenta_alocacoes_cliente`, `inspecoes`, `laudos_spda`, `pmoc_properties` (nulo = sem Cliente);
  - `sistemas` e `equipamentos`: leitura pelo escopo; escrita também exige área e local do mesmo Cliente
    (os triggers `sso_validar_posicao_fisica` e de integridade já recusavam; a policy fica como segunda barreira);
  - Cliente próprio + pai: `inspecao_itens` (mesmo Cliente da inspeção);
  - só pelo pai: `locais`, `laudo_spda_pontos`, `sistema_itens` (sistema e item), `pcm_equipment` e `pmoc_*`;
  - `equipamentos_cache` pelo `clientes.auvo_id` (a chave do espelho do Auvo é bigint).
- `pmoc_records` e `pmoc_schedules` se referenciam mutuamente; a FK cruzada não entra na policy, para não haver
  recursão (contrato e imóvel já decidem o escopo).
- As leituras de ativos já tinham a restritiva por capacidade de cadastro, com gate próprio; as duas somam. Com a
  F3, o trigger de alvo da Preventiva também deixa de enxergar ativo de outro Cliente.
- Consultas de consistência para a revisão (só leitura): `specs/E00-S46-escopo-cliente/consistencia-f3.sql`.
- Baseline depois da F3: 23 tabelas e 8 RPCs (F4 e F5).
- Revisão adversarial do #209 (PASS, só baixos). Consultas de consistência em produção (02/12/2026, só
  leitura, (a)–(f) no `consistencia-f3.sql`): (a) pcm_equipment × pmoc_equipment, (b) não conformidade ×
  contrato/equipamento/registro, (c) registro × agenda do PMOC, (d) local × local pai, (e) local × tipo de
  local: 0 em todas. (f) filhos de pai apagado: registros e agendas do PMOC 0; **4 itens de inspeção sob
  inspeção apagada**, que o síndico deixa de ver (coerente com a 1917; o Portal já esconde a inspeção
  apagada). WITH CHECK nas referências de (c), (d) e (e) fica para a F4.
- BAIXO-2 da revisão: a coerência de área/local na policy de `sistemas`/`equipamentos` não é redundante
  com os triggers — um UPDATE que não toca nas colunas que eles observam (só `nome`) numa linha legada já
  incoerente é recusado pela policy (pgTAP).

## F4 (02/12/2026, migration 1940) — Relatórios, cockpit e Portal (lado interno)

- Restritivas `escopo_cliente`: `relatorios_cliente_publicados`, `portal_notificacoes`,
  `orcamento_decisoes` (pelo Cliente); `orcamentos_servico` (requisição e OS do mesmo Cliente) e
  `portal_satisfacao` (OS do mesmo Cliente), com a coerência com o pai **só no WITH CHECK**. As leituras de
  orçamento/decisão já têm as restritivas de custo do E01-S184, e um `exists` no pai mudaria quem lê hoje.
- `orcamentos_servico` e `sso_auditoria_anexos_publicados` hoje só abrem para superadmin
  (`s184_pode_ver_custos`), que tem escopo global: o escopo ali é defesa se `papeis_globais` mudar. O pgTAP
  prova isso tirando o superadmin de `papeis_globais` dentro da transação.
- RPCs: `fn_custo_os_por_cliente_mes` (guarda no Cliente pedido; Cliente nulo continua sem linha),
  `fn_rentabilidade_cliente_mes` (agregado só com Clientes no escopo) e `sso_auditoria_anexos_publicados`
  (só publicações do escopo).
- Referências da revisão da F3, no WITH CHECK: (c) agenda do PMOC do mesmo contrato do registro; (d) local pai
  na mesma área, por helper SECURITY DEFINER **volátil** (`config.sso_local_pai_mesma_area`), porque uma policy
  de `locais` lendo `locais` recursaria e uma função STABLE não enxerga o pai inserido no mesmo comando; (e) tipo
  de local do mesmo Cliente da área. (c) só do lado de `pmoc_records`, para não haver recursão com a agenda.
- Consultas de consistência (só leitura): `specs/E00-S46-escopo-cliente/consistencia-f4.sql` (0 no local).
- Baseline depois da F4: 18 tabelas e 5 RPCs (F5: Comercial e Financeiro).
- Revisão adversarial do #212 (PASS). Em produção (02/12/2026, só leitura), o `consistencia-f4.sql` e as 3
  consultas sugeridas pelo revisor — agenda × registro do PMOC (contrato), orçamento × requisição × OS (Chamado)
  e local × tipo apagado — deram 0 em todas.
- `config.sso_local_pai_mesma_area` é um oráculo booleano aceito: precisa de EXECUTE para `authenticated`
  (a policy roda com o papel do usuário) e só confirma se um local de id conhecido pertence a uma área de id
  conhecido; não devolve nome, Cliente nem linha.
- `pmoc_schedules.record_id` segue sem conferência na policy (a referência cruzada com `pmoc_records`
  recursaria); a consulta de consistência cobre e deu 0 em produção.

## F5 (02/12/2026, migration 1941) — Comercial e Financeiro (baseline zerada)

- **Regra desta fatia: com o gate desligado ninguém vê menos.** Por isso as filhas sem `cliente_id` não usam
  `exists` no pai (o RLS do pai pode ser de outro módulo: um lançamento ligado a OS sumiria para quem só lê o
  Financeiro). Usam `config.sso_linha_no_escopo(tipo, id)`, SECURITY DEFINER, que resolve o Cliente do pai sem
  RLS e só é avaliado com o gate ligado. id nulo → true; linha inexistente → false (sem oráculo de existência);
  pai sem Cliente → true (só módulo). O pgTAP prova com um usuário só do Financeiro (sem PCM).
- Restritivas nas 18 tabelas: pela coluna (`oportunidades`, `proposta_decisoes`, `comercial.contratos`,
  `financeiro.contratos`, `lancamentos`, `regras_classificacao`; nulo = sem Cliente); pelo pai via helper
  (`oportunidade_eventos`, `propostas` — oportunidade **e** assessment —, `proposta_itens/versoes/forcos_piso`,
  `cobrancas`, `cobrancas_eventos`, `lancamentos_eventos`, `provisoes_imposto`, `regua_envios`,
  `extrato_transacoes`, `transferencias` — as duas pernas).
- `financeiro.lancamentos` confere contrato e OS **também na leitura**: um lançamento sem Cliente ligado a OS ou
  contrato de outro Cliente não vaza (achado da consulta informativa da própria F5).
- Escrita também confere: `comercial.contratos` → proposta; `financeiro.contratos` → contrato comercial.
- RPCs: `comercial.fn_ativar_contrato` (Cliente da linha travada), `financeiro.fn_criar_plano_faturamento`,
  `pcm.fn_criar_assessment_pre_venda`, `pcm.fn_listar_assessments_conta`, `pcm.fn_listar_itens_assessment`
  (Cliente informado; nulo segue sem linha ou falha no NOT NULL, como antes).
- Propostas e custos hoje só abrem para superadmin (`s184_pode_ver_custos`); o pgTAP prova o escopo tirando o
  superadmin de `papeis_globais`. Propostas com oportunidade × assessment de Clientes diferentes já são
  barradas por três triggers (`sso_assessment_cliente_*`, `s181_assessment_cliente`); a policy é a segunda
  barreira e cobre legado anterior a eles.
- **Baseline do lint zerada** (0 tabelas, 0 RPCs). O lint de tabela aceita como escopo `sso_clientes_no_escopo`,
  `sso_linha_no_escopo` ou `exists` no pai; o global sozinho não conta.
- Consultas de consistência (só leitura): `specs/E00-S46-escopo-cliente/consistencia-f5.sql` — divergências
  (0 no local) e contagens informativas de linhas sem Cliente.
- **Revisão adversarial do #214 (FAIL, 3 médios — corrigidos no mesmo PR):**
  - MÉDIO-1: `comercial.fn_encerrar_contrato` e `financeiro.fn_encerrar_plano_faturamento` só checavam módulo;
    agora exigem o escopo pelo Cliente da linha travada (no plano, resolvido e travado antes do update).
  - MÉDIO-2: `financeiro.sso_comprovante_autorizado` (download do comprovante) exige o Cliente do lançamento no
    escopo (sem Cliente = só módulo), com a mesma mensagem de "não encontrado".
  - MÉDIO-3 (causa raiz): o lint de RPC só via corpos com `cliente_id`/`client_id`/`pcm.clientes|chamados|ordens_servico`.
    Agora considera dado de Cliente também **qualquer tabela que já tem policy `escopo_cliente`** (conjunto lido do
    catálogo) e cobre os schemas `marketing` e `growth`. Apareceram e foram guardadas também
    `pcm.materializar_ocorrencias_preventivas`, `pcm.fn_recalcular_totais_inspecao` (que nem checava módulo) e
    `marketing.fn_vincular_oportunidade` (escreve referência a oportunidade do Comercial). Isentas com motivo:
    `financeiro.fn_aliquota_efetiva_atual` (só a alíquota da empresa), `marketing.fn_receita_por_campanha` (ver
    pergunta abaixo) e os helpers booleanos `config.sso_local_pai_mesma_area` e `config.sso_linha_do_cliente`.
  - Baixo (c): os WITH CHECK de `comercial.contratos` × proposta e `financeiro.contratos` × contrato comercial
    exigem o **mesmo** Cliente (`config.sso_linha_do_cliente`, só com o gate ligado).
  - Baixos (a) e (d), oráculos booleanos: `sso_linha_no_escopo`, `sso_linha_do_cliente` e
    `sso_local_pai_mesma_area` precisam de EXECUTE para `authenticated` (a policy roda com o papel do usuário) e
    respondem só sim/não para ids que a pessoa já tem; não devolvem nome, Cliente nem linha. Documentado, não
    reduzido (reduzir exigiria tirar o helper da policy, o que traria de volta o RLS de outro módulo).
- **Pergunta ao dono para a F8 — Marketing:** `marketing.fn_receita_por_campanha` soma receita de todos os
  Clientes por campanha. O Marketing fica fora do escopo por Cliente, como o Atendimento (a campanha é da
  empresa), ou entra (cada usuário só vê receita dos Clientes do seu escopo)? Até a decisão, a função está isenta
  no lint com esse motivo. `fn_vincular_oportunidade` já respeita o escopo, porque grava em dado do Comercial.
- Próximo: F6 (Edge Functions com `service_role`, feita — ver abaixo) e F8 (ligar o gate em produção).

## F6 (02/12/2026, migration 1942) — Edge Functions com service_role

- **Inventário** (`scripts/check-escopo-edge.mjs`, na CI e no gate estático): toda Edge Function que autentica um
  usuário **e** usa a chave de serviço precisa chamar `exigirEscopoCliente` (`_shared/escopo-cliente.ts`) antes do
  primeiro acesso a dado, com o `userId` do `requireAuth`, ou estar classificada com motivo. Função nova sem uma das
  duas quebra a CI. Hoje são 44: 8 com guarda e 36 classificadas.
  - **Com guarda:** `pmoc-generate-pdf` (registro PMOC), `pcm-preventivas-confirmar` (ocorrência),
    `pcm-preventivas-enviar-backlog` (avaliação), `pcm-preventivas-validar-auvo` (Cliente), `financeiro-cobranca-emitir`
    (lançamento), `pcm-auvo-open-task` (OS), `config-gerenciar-usuario` (Cliente do síndico criado) e `pcm-auvo-sync-all`
    (exige escopo global: a sincronização toca todos os Clientes).
  - **Classificadas:** autorizam por RPC chamada com o JWT do usuário (já escopada no banco); personificam o usuário numa
    RPC `*_servico` que autoriza por capacidade no Cliente; Portal do síndico (preso a `usuario_cliente`); não tocam dado
    de Cliente (ferramentas, funcionários, título de OS); fora por decisão do dono (Atendimento, Zé); Marketing (pergunta
    para a F8).
- **O Cliente nunca vem do corpo.** `config.sso_registro_no_escopo_do_usuario(usuario, tipo, id)` (só `service_role`)
  resolve o Cliente a partir do registro. Gate desligado → true; registro inexistente → true (a Edge segue e responde o
  404 de sempre, sem oráculo); registro sem Cliente → true; usuário inativo ou síndico → false.
- **Personificação deixa de ser "sistema".** As RPCs `*_servico` gravam `request.jwt.claims` com `sub` e `user_role`
  do usuário e chamam a função interna. O papel da conexão continua `service_role`, e a F0 tratava isso como sessão de
  sistema (escopo global), o que anularia qualquer guarda de escopo alcançada por esse caminho. Agora só é sistema
  quem não tem `sub` nas claims (migration, cron, trigger como dono, `service_role` sem personificação).
- **Com o gate desligado nada muda, e isso está provado:**
  - a função do banco devolve true para todos os tipos (pgTAP, contraprova por tipo e para síndico/inativo);
  - `sso_escopo_cliente_global()` continua true na personificação;
  - o helper Deno só lança quando o banco responde `false` (teste com o banco falso respondendo true: nenhuma
    mudança, mesma chamada);
  - se a migration 1942 ainda não estiver aplicada quando as funções subirem (`PGRST202`/`42883`), o helper segue
    como antes (o gate não existe ligado sem ela); qualquer outro erro do banco vira 503, em vez de seguir sem
    verificar.
- Os testes de todas as RPCs `*_servico` e de personificação (193 arquivos pgTAP) seguem verdes com a nova regra de
  sistema.

## Revisão adversarial do #215 e nits do #214 (02/12/2026, migration 1943)

- **BAIXO-1:** o `check-escopo-edge` agora segue os imports relativos (`./x`, `../_shared/...`) a partir do `index.ts`.
  Ignora só o `_shared/auth.ts`, que apenas define `requireAuth`/`getSupabaseServiceKey`. Além disso, **toda** pasta de
  função tem de estar em `GUARDADAS`, `CLASSIFICADAS` ou `SEM_USUARIO`: função nova nunca passa sem decisão escrita.
  Seguindo os imports, apareceram e foram classificadas:
  - `pcm-cronograma-xlsx-receber`, `pcm-estrutura-xlsx-receber` e `pcm-receber-levantamento-estruturado`: autorizam com
    o JWT do usuário e usam `service_role` só no rate limit;
  - `importar-relatorio-pdf` e `pcm-classificar-itens-gutd`: `service_role` só na configuração e no custo do OpenRouter.

  Hoje são 84 pastas: 8 com guarda, 47 classificadas e 29 sem usuário final (cron, integração interna, webhooks).
- **BAIXO-2 (mantido):** qualquer erro do banco na verificação de escopo vira 503 na Edge Function. Fica assim de
  propósito, porque falha fechado: a função não segue sem verificar. A única exceção é a função do banco ainda não
  publicada (`PGRST202`/`42883`), que mantém o comportamento anterior durante a janela de deploy.
- **BAIXO-3:** com o gate ligado, `config.sso_registro_no_escopo_do_usuario` devolve false também para registro
  inexistente, e o helper responde o mesmo `404 nao_encontrado_ou_sem_acesso` para inexistente e outro Cliente. Fecha o
  oráculo 403/404. Com escopo global, ou com o gate desligado, segue para o 404 da própria função, como antes.
- **Nits do #214:**
  - pgTAP do baixo (c) com um usuário que tem escopo em A **e** C: o contrato do A com proposta do C é recusado pela
    policy (mesmo Cliente), com o trigger de origem desligado no teste para isolar a policy;
  - `marketing.fn_vincular_oportunidade` dá o mesmo `sem_acesso` para oportunidade inexistente e fora do escopo. Com
    escopo global, inclusive com o gate desligado, mantém `oportunidade_inexistente`.

## Para a F8 (nota da reverificação do #216)

- Com a regra ligada, a recusa por escopo nas 8 Edge Functions guardadas muda de **403 para
  `404 nao_encontrado_ou_sem_acesso`**, de propósito, para não virar oráculo de existência (BAIXO-3 do #215).
  Antes de ligar, conferir a mensagem que cada tela mostra nesse caso, para não aparecer código cru nem
  "não encontrado" sem contexto. As 8 são `pmoc-generate-pdf`, `pcm-preventivas-confirmar`,
  `pcm-preventivas-enviar-backlog`, `pcm-preventivas-validar-auvo`, `financeiro-cobranca-emitir`,
  `pcm-auvo-open-task`, `config-gerenciar-usuario` e `pcm-auvo-sync-all`.
- Atenção especial a `pcm-auvo-sync-all`: com a regra ligada, ela exige escopo global. Quem tem escopo parcial passa a
  receber o 404 ao disparar a sincronização inteira, e a tela precisa dizer que a sincronização é só para quem
  enxerga todos os Clientes.
- Nada disso muda com a regra desligada, que é o estado atual de produção.

## Decisões (01/12/2026)

1. Escopo global por papel: **só `superadmin`**. Gestor/`supervisor` e demais sempre por concessão
   (dono). Fica em `papeis_globais`, padrão `{superadmin}`.
2. "Tem concessão" = qualquer concessão ativa no Cliente (individual ou por perfil ativo; `cliente_id`
   nulo = global) + ação nova `cliente.acessar` só leitura (coordenador).
3. Cliente novo: só quem tem escopo global cria (dono).
4. Atendimento fora (dono) — ver acima.
5. Gate desligado em produção até o relatório de impacto e as concessões definidas pelo dono
   (coordenador).

## Perguntas originais

1. **Escopo global:** só `superadmin` (Administrador) tem escopo global por papel? `supervisor`
   (Gestor) fica sempre por concessão? *Recomendo: sim; demais papéis globais só por concessão com
   Cliente vazio.*
2. **Contar como "tem concessão":** qualquer concessão ativa no Cliente (de qualquer ação) +
   nova ação `cliente.acessar` para quem só precisa ver? Ou exigir sempre a ação específica
   `cliente.acessar`? *Recomendo: qualquer concessão (não exige recadastro do Gestor) + `cliente.acessar`.*
3. **Cliente novo:** só escopo global cria Cliente? *Recomendo: sim.*
4. **Atendimento (Zé/conversas)** entra no escopo por Cliente (F7) ou fica por módulo, já que a
   conversa nasce sem Cliente identificado e a caixa é compartilhada? *Recomendo: fora agora, F7
   depois de decisão da operação.*
5. **Ativação em produção:** confirmar que liga só depois do relatório de impacto e das concessões
   definidas pelo dono (F8).
