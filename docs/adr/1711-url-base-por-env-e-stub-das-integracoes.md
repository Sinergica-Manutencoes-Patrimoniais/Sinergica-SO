---
name: "docs-adr-1711-url-base-por-env-e-stub-das-integracoes-md"
description: "Documento Sinérgica SO: ADR-1711 — URL base das integrações externas por ambiente, só com Supabase local, e stub único (Auvo, Mercado Pago, Resend, OpenRouter, Meta) com registro de chamadas"
alwaysApply: false
---

# ADR-1711 — URL base das integrações por ambiente, só com Supabase local, e stub único

**Status:** decidida (01/12/2026), relatório shift-left fatia 8. Story: E00-S40. Não edita nenhum ADR.

## Contexto

As Edge Functions chamam Auvo, Mercado Pago, Resend, OpenRouter e Meta (Graph) com a URL de
produção **fixa no código** (9 pontos em `supabase/functions`). Na pilha local (caderno, E2E, nível
c) não há como exercitar esses caminhos sem falar com o serviço real: ou a chamada falha por falta
de credencial, ou, com credencial, manda dado fictício para um sistema real (tarefa no Auvo,
cobrança no Mercado Pago, e-mail de verdade). O defeito DEF-06 (`duracaoHoras` não numérico vindo do
Auvo) mostrou que o formato do dado externo também precisa de teste de contrato.

## Decisão

1. **Um ponto só** decide a URL base: `supabase/functions/_shared/integracao-url.ts`
   (`urlBaseIntegracao("auvo" | "mercadopago" | "resend" | "openrouter" | "meta")`). Os 9 pontos
   passam a usá-lo; o caminho de cada API não muda.
2. **Stub só com Supabase local.** `INTEGRACOES_STUB_URL` troca a URL base por
   `<stub>/<integração><caminho da API real>` (ex.: `<stub>/auvo/v2`). Só vale se `SUPABASE_URL` **e** a própria URL do stub forem locais
   (`127.0.0.1`, `localhost`, `::1`, `kong`, `host.docker.internal` ou nome de **uma parte só**,
   como o container do stub: nome sem ponto não existe no DNS público). Com `SUPABASE_URL` remoto
   (produção), a variável é **ignorada** e registrada como erro no log: o stub nunca desvia uma
   chamada de produção, e um segredo mal configurado também não derruba a integração real.
3. **Supabase local sem stub = sem integração externa.** Com `SUPABASE_URL` local e sem
   `INTEGRACOES_STUB_URL`, a chamada é **recusada** antes do `fetch`
   (`IntegracaoExternaBloqueada`), salvo `INTEGRACOES_REAIS_LOCAL=1`, decisão consciente de quem
   quer falar com um sandbox real. Dado fictício não sai da máquina por omissão.
4. **Stub único** (`scripts/sl/stub-integracoes.mjs`, `node:http`, roda em Node e em Deno):
   responde com fixtures **anonimizadas** (`scripts/sl/stub-fixtures/`), grava cada chamada
   (método, caminho, corpo, cabeçalhos com credencial mascarada) e expõe `GET/DELETE /__calls` e
   `POST /__programar` (resposta da próxima chamada a uma rota, para cenário de erro).
   Na VM, o UFW recusa conexão de container para porta do host; por isso, para o edge-runtime, o
   stub roda **como container na rede Docker da pilha** (`scripts/sl/stub-container.sh <project_id>`,
   deno fixado montado só-leitura na imagem do edge-runtime, 256 MB / 0,5 CPU) e é chamado por
   `http://sl-stub-<project_id>:57490`. Fora de container, o stub só escuta em loopback ou no IP de
   uma interface do Docker.
5. **Testes de contrato** (Deno): o cliente real de cada integração chama o stub e o teste confere
   (a) que a resposta da fixture é entendida pelo cliente e (b) que o pedido gravado em `/__calls`
   tem a forma que a API espera. Rodam no `deno test` da CI.

## Consequências

- Produção: comportamento idêntico (a URL padrão é a de hoje; a variável é ignorada fora do local).
- Pilha local: integração sem stub passa a falhar alto em vez de tentar a internet.
- Fixture desatualizada é risco conhecido: o contrato prova o acordo entre cliente e fixture, não
  com a API real. Mudança de formato vista em produção vira fixture nova + teste (como o DEF-06).
- Evolution API fica fora: já tem URL por canal/servidor configurável (ADR-1686/1687).
