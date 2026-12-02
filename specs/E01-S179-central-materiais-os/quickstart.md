# Quickstart — E01-S179

**Estado:** roteiro para implementação futura; não executado como aceite nesta entrega.

## Prerequisites

Dependências E01-S167, E01-S171, E01-S170, banco local descartável com migrations compatíveis, dois Clientes de teste e usuários com/sem capacidades. Nenhuma credencial real em fixture. Auvo usa double; financeiro não emite documento real.

## Commands (from repository root)

```sh
rtk proxy pnpm --filter @sinergica/web exec vitest run src/features/pcm/domain/listas-materiais-us1.test.ts src/features/pcm/domain/listas-materiais-us2.test.ts src/features/pcm/infrastructure/supabase-listas-materiais-adapter.test.ts
rtk proxy supabase test db
rtk proxy pnpm --filter @sinergica/web exec playwright test e2e/listas-materiais.spec.ts
```

Arquivos de teste serão criados pelas tasks; ausência hoje é esperada. Não interpretar saída verde de eval:spec global como cobertura destas stories se script ainda selecionar só specs antigas. Validador documental do programa deve selecionar este pacote explicitamente.

## Journeys and Expected Results

### US1

Importar bullets com quantidades, linha vazia e prosa ambígua; juntar/dividir e comparar original preservado.

Esperado: AC-1, AC-2, AC-3 atendidos; demonstrar casos negados, concorrência e retorno ao contexto.

### US2

Cliente informa lista disponível, técnico aponta dois faltantes; PCM suspende/reprograma a mesma OS e consulta histórico.

Esperado: AC-4, AC-5, AC-6 atendidos; demonstrar casos negados, concorrência e retorno ao contexto.

## Evidence

Registrar em PR/artefato do piloto versão, ambiente, executor, data, comando, resultado, IDs e ressalvas para AC-1, AC-2, AC-3, AC-4, AC-5, AC-6. CT: CT-022, CT-023. CI e db-tests não pulados e revisão adversarial antecedem PASS. Nenhuma evidência é marcada aprovada antecipadamente.

## Reteste local P-07/P-08

O pgTAP cobre adoção, escopo com P-12 ligado, escritores legados, revisão, reordenação, aquisição parcial, correção, Portal e efeitos sobre OS e faturamento.

```sh
scripts/sl/run --nivel b -- node scripts/sl/db.mjs
```

Na massa local do caderno, MAT-01 usa o CH-0003 e MAT-02 usa o CH-0009. O perfil Gestor PCM registra os dois casos com a flag ligada somente para a execução do navegador.

```sh
scripts/sl/run --nivel c -- node scripts/sl/e2e.mjs subir --massa caderno \
  --jornadas materiais-por-item,escopo-cliente --edge --recriar
VITE_SSO_MATERIAIS_POR_ITEM_ENABLED=true \
  SUPABASE_TEST_EMAIL=caderno-gestor-pcm@sinergica.invalid \
  SUPABASE_TEST_PASSWORD=caderno-local-somente \
  scripts/sl/run --nivel c -- node scripts/sl/e2e.mjs rodar -- materiais-por-item.spec.ts
```

Em 02/12/2026, na base `bdc11cc5` com a migration de materiais (originalmente 1935, renumerada para 1936 após o PR #206), o pgTAP seletivo passou em três arquivos. O caderno passou em MAT-01 e MAT-02 com P-12 ativo e Gestor PCM. O rolo preservou a disponibilidade informada, a lista ficou Parcial e a aquisição de 10 de 11 deixou saldo 1. O stub de integrações registrou zero chamadas nessa rodada.

## Reteste local do Portal por item

Suba a pilha local do Caderno com as jornadas de escopo, PCM e Portal. Use o Gestor PCM e os dois Síndicos fictícios do Caderno.

```sh
scripts/sl/run --nivel c -- apps/web/e2e-infra/caderno/subir-caderno-local.sh \
  --jornadas escopo-cliente,materiais-por-item,portal-materiais-por-item
scripts/sl/run --nivel c -- bash -c '
  set -a
  . .caderno-local/app.env
  set +a
  export SUPABASE_TEST_EMAIL=caderno-gestor-pcm@sinergica.invalid
  export SUPABASE_TEST_PASSWORD=caderno-local-somente
  pnpm --filter @sinergica/web exec playwright test e2e/materiais-por-item.spec.ts
'
```

No MAT-01, o Síndico declara um item que já tem conferência em campo. O Portal mostra as duas informações e conserva a situação dos demais itens. No MAT-02, o Síndico solicita 11 anéis. O Gestor vê a solicitação na Central e registra 10 adquiridos. O Síndico vê saldo de 1. A nota de compra fica no PCM e o Síndico de outro Cliente consulta apenas a própria OS.

O pgTAP `E01-S179_portal_materiais_por_item.test.sql` cobre as mesmas transições no banco, incluindo retirada da publicação, item aposentado, replay, lista geral, vínculo revogado e gate fechado. Execute na pilha de teste com os gates novos em seus valores iniciais.

Em 02/12/2026, o reteste usou uma pilha isolada do script do Caderno, com a migration 1944, P-12 ativo e perfis fictícios. O pgTAP do Portal e o da Central passaram em 106 asserções. O Playwright passou no login e em MAT-01 e MAT-02. O Portal exibiu a declaração e a conferência de campo do pincel, sem mudar o rolo. O PCM recebeu a solicitação de 11 anéis e registrou 10 adquiridos. O Síndico A viu saldo 1 e o Síndico B consultou a própria OS. As flags e os gates da jornada foram abertos somente nessa pilha.

O PR #219 levou a main à migration 1944. A migration do Portal recebeu o número 1945 com o mesmo SQL exercitado no reteste.
