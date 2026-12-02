---
name: adr-1716-situacao-materiais-por-item
description: Situação da lista de materiais derivada dos itens no PCM, com adoção explícita.
alwaysApply: false
---

# ADR-1716 — Situação de materiais por item

**Aprovado pelo coordenador** · E01-S179 · P-07 (decisão de 01/12/2026), P-08 · Base `24126d18`

MAT-01 mostrou que uma exceção para pincéis e lixas devolve a lista inteira a Levantada. MAT-02 mostrou que a aquisição de 10 de 11 anéis fica registrada apenas em observação. Cada item passa a ter situação própria. A situação da lista continua disponível para filtro e resumo.

## Inventário na main

| Superfície | Contrato atual |
|---|---|
| PCM · dado canônico | `listas_materiais` guarda texto original, OS/Cliente, responsável, estado e revisão. `sso_lista_materiais_versoes` guarda snapshots JSON de linhas. `sso_lista_materiais_eventos` guarda disponibilidade, exceção, aquisição, dispensa e conclusão por revisão. `sso_lista_materiais_comandos` guarda recibos idempotentes. Exceção por linha já aceita revisão do snapshot e posição, mas altera o estado global (0322–0331, 1843). |
| PCM · leitura e escrita | `sso_registrar_lista_materiais_mediada`, `sso_salvar_linhas_materiais_mediada`, `sso_informar_material_mediado`; leitura por `sso_listar_listas_materiais_mediada`, `sso_consultar_central_materiais_mediada`, `sso_consultar_central_materiais_situacao`, `sso_buscar_os_central_materiais`, `sso_obter_*linhas_materiais*`, `sso_listar_versoes_materiais` e `sso_listar_eventos_materiais`. |
| PCM · evidência e campo | `sso_material_observacoes`, `sso_material_evidencias`, `sso_listar_excecoes_materiais_os` e RPCs de anotar/vincular/ler evidência referenciam lista e revisão de evento. `sso_intencao_material_origens` e `sso_impedimento_material_os_eventos` encadeiam exceção, intenção e impedimento (0431/0436, 1319–1324, 1354–1356, 1554–1558). |
| Portal | `sso_portal_materiais_publicacoes`, `sso_portal_materiais_comandos` e `portal_material_visibilidade_eventos`; RPCs `sso_portal_publicar_materiais*`, `sso_portal_listar_materiais*`, `sso_portal_informar_material*` e histórico/recibo. A declaração atual também escreve a situação da lista (0568). |
| Telas | Trabalho → Materiais e Aquisições (`MateriaisAquisicoesPage`, `Central`); detalhe da OS (`MateriaisDaOrdem`, `Workspace`, editor, disponibilidade, exceções, histórico e impedimento); Área do Cliente (`MateriaisOsPortal`, histórico e recuperação); origens em Orçamento Operacional e A Faturar. |

## Modelo e regras

- O item tem UUID estável dentro da lista, referência ao snapshot e posição para rastreio e vínculo estrutural com o Cliente da lista. A versão textual continua imutável. Reordenar preserva UUID e situação. Juntar, dividir ou trocar material/unidade aposenta os itens anteriores com vínculo de origem. Aposentar item com situação registrada exige motivo auditado. Alterar a quantidade do mesmo item exige novo levantamento quando houver situação registrada.
- A projeção guarda separadamente a última **informação de disponibilidade**, a **conferência de campo** (recebido, faltante, parcial ou errado) e a **aquisição pela Sinérgica**. Cada evento registra fonte, autor, data e os itens envolvidos, com motivo e evidência quando aplicável. Uma declaração posterior do Cliente conserva a conferência anterior. Exceção corrige apenas os itens selecionados. A ação em lote enumera os itens vigentes e registra tudo em uma revisão.
- Aquisição registra quantidade acumulada na unidade do item. Para quantidade requerida conhecida, o saldo é requerida menos adquirida. Um registro de 10 de 11 produz saldo 1. Use decimal exato, positivo para a quantidade requerida e entre zero e o requerido para a adquirida, com correção explícita e auditada. Havendo quantidade indefinida ou ambígua, aceite situação qualitativa e peça normalização antes de lançar saldo numérico. Preserve o texto original e ofereça confirmação manual para casos como “2 pincéis”. Compra e conferência são medidas distintas.
- Registre os alvos e o contexto (item, snapshot, revisão e fonte) em `sso_lista_materiais_eventos`; mantenha o tipo `excecao` e seu motivo para os consumidores existentes. A RPC mediada bloqueia a lista, verifica OS ativa, Cliente, capacidade, revisão e a vigência dos itens. Registra eventos, auditoria, recibo e projeções na mesma transação. Repetição do mesmo comando devolve o recibo após reautorizar. Uma lista ou um item de outro Cliente, item aposentado, payload divergente ou revisão antiga recusa a operação inteira.

### Situação da lista

Calcular no banco, após cada alteração de itens, e publicar a projeção em `listas_materiais.estado` para as consultas e filtros atuais. Para cada item, a última conferência aplicável decide a situação de campo. Na ausência dela, usar aquisição e informação de disponibilidade conforme o responsável. Uma aquisição integral fica disponível operacionalmente com origem Compra, sem registrar conferência. Uma exceção em campo prevalece sobre a informação prévia do Cliente até nova conferência. Aplicar a primeira condição válida:

| Condição entre itens vigentes | Situação da lista |
|---|---|
| Todos dispensados com motivo | Dispensada |
| Todos concluídos ou dispensados, com pelo menos um concluído | Concluída |
| Todos os itens ainda em aberto estão integralmente disponíveis e não houve dispensa parcial | Disponibilidade informada |
| Há quantidade parcial ou mistura de itens disponíveis, concluídos ou dispensados com itens em aberto | Parcial |
| Há aquisição aberta e nenhum item disponível | Aguardando aquisição |
| Todos os itens em aberto têm falta ou indisponibilidade registrada | Indisponível |
| Restam itens pendentes sem informação suficiente, ou a lista permanece sem itens | Levantada |

Dispensa exige motivo. Conclusão é explícita por item disponível integralmente. Lista concluída continua terminal. Lista totalmente dispensada reabre por novo levantamento de todos os itens. A UI exibe a fonte da situação por item. Assim, em MAT-01 a lista fica Parcial, o rolo conserva a declaração do Cliente e a falta dos outros itens aparece separadamente.

## Migração e retorno

- DDL aditivo com gate fechado e flag desligada. Listas existentes mantêm o modo legado até adoção explícita na própria lista. Sob bloqueio e revisão, inicializar UUIDs e estados pendentes a partir do último snapshot confirmado, ou organizar o texto com revisão humana quando não houver linhas. Preservar e exibir as declarações, exceções e quantidades textuais antigas em seu escopo original. Não inferir disponibilidade, conferência, dispensa ou compra de itens pelo estado da lista ou por texto livre. Listas terminais permanecem no histórico legado.
- Depois de adotada, a lista usa somente o escritor novo para editar linhas e projetar situação. Guardar também os caminhos legados, inclusive a escrita do Portal. Neste recorte o Portal mantém publicação/histórico e declarações no nível da lista, com autoria e revisão, e a declaração fica consultável como informação geral sem reclassificar itens. Portal por item e nova solicitação direta pelo síndico ficam para outra entrega. Fechar o gate congela os comandos por item, mantém leituras e impede que escritores antigos alterem a projeção de listas convertidas. Lista legada continua operando no contrato atual.
- Prever validação de integridade e integridade de retries antes da ativação. Comandos SQL dependentes de atomicidade ficam em um único bloco quando o executor de migrations não oferece transação. Após a atualização da main com o PR #199, o maior número da base passou a 1934. A primeira migration recebe `max(main)+1`, conferido novamente antes do pedido de merge.

## Auvo, faturamento e P-12

- **Auvo/Visitas.** Um evento de exceção por item continua endereçável por lista/revisão. O impedimento é uma decisão explícita do PCM com registro local e guardas separadas para T−24, confirmação de Visita e reserva de envio legado. Preserve a mesma OS e seu vínculo Auvo. Os novos comandos de materiais não despacham, suspendem ou cancelam tarefas no Auvo.
- **Comercial/Financeiro.** Preserve IDs e revisões já referenciados por `comercial.proposta_origens_operacionais`, `sso_fontes_custo_aquisicao` e `financeiro.sso_material_declaracoes`/`sso_material_proposta_vinculos` (0336, 0520/0523, 1255, 1929/1930). Quantidade adquirida é informação operacional de fornecimento. Gasto, despesa de Visita, proposta e A Faturar continuam dependendo dos eventos e autorizações próprios. O comando por item não cria candidato faturável.
- **Escopo por Cliente.** Na base, P-12 agrega fundação e restritivas em Cliente, Chamado e OS (1932/1933). Mantenha `material.gerir` derivada da lista/OS no servidor, e envolva as RPCs novas no mesmo controle de concessão vigente das mediadas. Tabelas novas com RLS ENABLE/FORCE, sem grants diretos. `cliente.acessar` sozinho não concede operação de materiais. O Portal segue o vínculo ativo `config.usuario_cliente` e publicação vigente. Testar com P-12 ativo, Cliente A permitido, Cliente B negado e concessão revogada.

## Fatias da entrega

1. **Fundação:** modelagem, adoção segura, proteção contra escritores antigos, projeção e autorização. pgTAP cobre gate, dados legados, isolamento, revisão e idempotência.
2. **MAT-01:** editor confirmado, informação e conferência por item, exceção e histórico. pgTAP e caderno local com pincéis e lixas faltantes, rolo preservado e lista Parcial. Cobrir troca de Cliente e reordenação/edição concorrente.
3. **MAT-02:** aquisição parcial, saldo, correções e filtros. pgTAP e caderno local com 10/11, rejeição de excesso e de aquisição em lista do Cliente. Regressões do Portal, impedimento/Auvo com stub e A Faturar cobrem os limites dos novos comandos.

Rodar as fatias via `scripts/sl/run` somente na pilha local. Usar pre-push, `pnpm selo` no semáforo e `scripts/pr-pronto.sh` conforme o fluxo da branch. Fazer revisão adversarial antes do merge e manter gate/flag fechados em produção até homologação.
