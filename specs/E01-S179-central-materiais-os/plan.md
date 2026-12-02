# Implementation Plan: E01-S179 — Central de Materiais, parser determinístico e exceções de campo

**Branch de documentação:** `codex/handoff-plano-manutencao` | **Date:** 2026-10-26 | **Spec:** [spec.md](spec.md)
**Status:** design especificado; nenhuma implementação autorizada nesta sessão.

## Summary

persistir lista/texto original e parser determinístico com editor opcional de linhas e Central filtrável; registrar transições e exceção por lista/linha, suspensão da mesma OS e contrato de aquisição sem duplicar execução. Aproveitar base indicada abaixo antes de criar componente/adapters novos.

## Technical Context

TypeScript/React 19/Vite, Tailwind e packages/ui; Postgres/Supabase, Edge Functions Deno, TanStack Query e Zod existentes. Domain puro; application coordena, infrastructure concentra I/O. Testes Vitest, pgTAP para RPC/RLS e Playwright nas jornadas críticas. Web autenticada, listas paginadas por Cliente e período; não carregar histórico inteiro nem N+1. Medir consultas do piloto antes de índice adicional; não criar abstração ou serviço externo novo.

Dependências: E01-S167, E01-S171, E01-S170. Não condicionar teste de unidade ao ambiente real. Migração/contrato real são gates, fixtures não os comprovam.

## Constitution Check

Pré e pós-design: desenho exige RLS enable+FORCE, schemas por domínio, pgTAP permitido/negado e escopo Cliente, autorização por ação no servidor e audit append-only. Secrets/Vault servidor, HMAC constante para webhook, JWT/rate-limit/Zod/CORS na borda. Mudança aditiva, sem editar migration aplicada. Dinheiro em centavos/request_id único onde aplicável. TanStack Query em superfícies tocadas. Sem exceção constitucional proposta; verificação operacional está nas tasks futuras.

## Phase 0 — Research and Reuse

- `apps/web/src/features/comercial/domain/importacao-levantamento.ts`
- `apps/web/src/features/pcm/components/ChamadoPainel.tsx`
- `apps/web/src/features/pcm/pages/VisaoClientePage.tsx`

Ler [research.md](research.md), [contratos compartilhados](../../docs/planejamento/plano-manutencao/contratos-programa.md) e ADRs [0026](../../docs/adr/0026-programa-sso-objetos-planejamento-execucao.md), [0027](../../docs/adr/0027-orcamento-canonico-e-faturamento-operacional.md), [0028](../../docs/adr/0028-identidade-alias-e-levantamentos-aprovados.md). Revalidar os caminhos contra HEAD ao iniciar; são referências de reuso, não autorização para reescrever seu conteúdo inteiro.

## Phase 1 — Design and Contracts

### Project Structure

- `apps/web/src/features/pcm/domain/listas-materiais.ts`: regras/transições puras; teste adjacente por US.
- `apps/web/src/features/pcm/application/listas-materiais.ts` e `listas-materiais-gateway.ts`: comandos e fronteira.
- `apps/web/src/features/pcm/application/listas-materiais-queries.ts`: query-key factory inclui Cliente/filtro/versão, cancelamento e invalidação dos consumidores global/360.
- `apps/web/src/features/pcm/infrastructure/supabase-listas-materiais-adapter.ts`: RPCs/leituras de dados, sem regra paralela.
- `apps/web/src/features/pcm/interfaces/listas-materiais/Workspace.tsx`: superfície própria ou composição sobre componentes existentes listados; packages/ui e estados/foco/teclado.
- `supabase/tests/E01-S179_listas_materiais.test.sql`: testes de integridade, autorização positiva/negativa, concorrência e idempotência.
- `apps/web/e2e/listas-materiais.spec.ts`: jornada crítica com dois Clientes e dependências em fixtures.

Esses caminhos novos são destinos planejados, não arquivos já implementados. Manter integrações em componentes/pages existentes onde já forem consumidores. Não mover arquitetura inteira para atender a esta story.

### Data and Transaction Boundary

pcm.listas_materiais referencia OS e Cliente obrigatórios, responsável Cliente/Sinérgica, texto_original imutável, estado e informação de disponibilidade. Linhas opcionais mantêm trecho de origem, descrição, quantidade/unidade explícitas ou pendentes e exceção. Estados levantada/aguardando aquisição/informada disponível/parcial/indisponível/dispensada/concluída; evento de campo reabre exceção sem criar OS substituta.

Ver [data-model.md](data-model.md) e [commands.md](contracts/commands.md). No começo da implementação alocar próxima migration real conforme db/README.md; nome `NNNN_E01-S179_listas_materiais.sql` é convenção, não número reservado. Mudanças de regras herdadas usam expand/compatibilidade/backfill/verificação antes de retirar restrições. Story sem novo dado persistido reutiliza schema da dependência e altera apenas consulta/RPC necessária, sem tabela artificial.

### Contract and UI

registrar_lista_materiais, organizar_linhas_materiais, editar_linhas_materiais, informar_disponibilidade, registrar_excecao_material; parser sem IA divide linhas/bullets/quantidades inequívocas e preserva ambiguidade.

Servidor valida requestId, expectedRevision, sessão/escopo e payload. Mudança + auditoria + intenção externa na mesma transação. Integração cross-feature passa DTO em packages/shared existente, não import de feature. UI reutiliza navegação/detalhes do Cliente360 e módulos globais, com mesmo gateway e query keys. Atualização só invalida após sucesso; erro mantém edição/preview.

### Migration and Recovery

Inventariar contagens/referências legadas no ambiente de teste; mapear explicitamente novo vínculo. Não inferir execução de X, não recriar registro externo por ausência de mapping e não apagar histórico. Se algoritmo/contrato real divergir, registrar SPEC_DEVIATION e nova ADR antes de ampliar efeito; os ADRs anteriores permanecem preservados.

## Validation and Rollout

Por US: teste falho, domínio/transação, adapter, UI, teste de integração. Rodar quickstart com dois Clientes. CT relacionados: CT-022, CT-023. Cada um de AC-1, AC-2, AC-3, AC-4, AC-5, AC-6 precisa evidência, não só checkbox.
Futura implementação exige testes focados, `pnpm run eval:spec` (ver limitação no guia Terra), `pnpm run ci:local`, CI com db-tests não pulado e revisão adversarial antes de PASS arquitetural. Após código, graphify update. Só humano/@devops faz push/PR/deploy; Fabrício libera integração real. Nesta entrega não executar esse rollout.

## Complexity Tracking

Sem exceção à constituição. Estoque/ERP completo; conferir fisicamente material do cliente obrigatoriamente; inventar unidade/produto; tratar compra como despesa/reembolso.

## Continuação 25/11 — área única (owner Codex)
`MateriaisAquisicoesPage` no PCM reaproveita `CentralMateriais`, com seletor de Cliente pelos
contratos existentes. Menu legado e consolidado recebem a entrada; HomePage carrega página por
`lazy()` e Suspense local. Não cria schema de negócio nem regra de aquisição ou cobrança; ativação detalhada abaixo.
Caminho: Trabalho → Materiais e Aquisições → Cliente → OS/lista → Orçamento da OS.
AC-F5: menu acessível após deploy; consultas e escritas mantêm flags/gates/concessões já existentes.

### Ativação necessária para o alcance (ADR-1702)
Migration 1894 abre os cinco gates mediados de Central, listagem, criação, edição e eventos de
materiais. Cinco flags já registradas são declaradas true no Netlify e false no exemplo local.
A consulta por situação passa a aceitar os sete estados da 1843. Nenhuma concessão é alterada;
material.gerir continua obrigatório por Cliente. Não publica no Portal nem altera integração Auvo.
Retorno: fechar os cinco gates da migration e republicar com as cinco flags false.

## Continuação P-07/P-08

[ADR-1716](../../docs/adr/1716-situacao-materiais-por-item.md). Projeção por item em PCM com mapa de IDs para o snapshot vigente, marcador durável de adoção e gate separado. RPCs de leitura e comando por item reutilizam a revisão do agregado e recibos existentes. Guardas cobrem escritores legados, com declaração Portal geral explicitamente identificada. A interface usa TanStack Query e o editor existente, com seleção de itens e fluxo de aquisição de quantidade acumulada. As listas sem adoção seguem no fluxo legado. Validar com pgTAP e caderno local MAT-01/MAT-02.

## Portal do Síndico e solicitação direta

[ADR-1719](../../docs/adr/1719-portal-materiais-por-item.md). Lista adotada usa projeção pública de itens em RPC própria. O modelo conserva a versão de linhas já publicada e ganha registro de solicitação ligado ao item e ao snapshot. A declaração reutiliza a projeção e o histórico existentes. A solicitação acumula trilha própria e mantém o total comprado no contrato da migration 1936. Portal e PCM usam TanStack Query para consultar o recorte de cada papel.
