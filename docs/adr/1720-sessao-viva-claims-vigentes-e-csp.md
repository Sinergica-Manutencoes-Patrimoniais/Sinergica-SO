---
name: "docs-adr-1720-sessao-viva-claims-vigentes-e-csp-md"
description: "Documento Sinérgica SO: ADR-1720 — E00-S47: o gate por request nega token de sessão encerrada e aplica os claims vigentes (sem erro novo); Edge Functions autorizam pelos claims vigentes; CSP gerada no build"
alwaysApply: false
---

# ADR-1720 — Sessão viva, claims vigentes e CSP (E00-S47)

**Status:** proposta (06/12/2026), revisada após a revisão independente NO-GO do mesmo dia;
implementada só localmente, publicação pelo @devops. Complementa a ADR-1707; não a substitui.

## Contexto

A avaliação de arquitetura de 06/12/2026 apontou duas lacunas:

1. **S1 — JWT no `localStorage` sem CSP.** Um XSS copiaria access e refresh token.
2. **S2 — Token válido até 1 h depois de sair ou de trocar de papel.** O gate da ADR-1707
   (`public.sso_verificar_sessao`) só olhava `ativo`/`sessoes_revogadas_em`. "Sair" apagava
   `auth.sessions`, mas o access token seguia aceito; `user_role`, `user_modulos` e `cliente_id`
   carimbados pelo `custom_access_token_hook` valiam até `exp`.

A primeira versão (commit `cd76ee4f`) devolvia 401 `sessao_desatualizada` e o front renovava e
repetia o pedido. A revisão independente deu NO-GO: o retry podia executar a operação de uma
conta com a credencial de outra; o merge aplica a migration antes de o front novo estar em todas
as abas (a ordem "front primeiro" não é garantida); havia risco de laço de refresh. Decisão
revisada abaixo.

## Decisão

1. **Sessão viva no gate.** Todo JWT `authenticated` precisa de `sub` e `session_id` válidos e
   da linha em `auth.sessions` (mesmo usuário, `not_after` no futuro). Senão: 401
   `sessao_revogada` — o código que o front publicado já trata desde a ADR-1707. Token sem
   `session_id` é recusado (falha fechada): o GoTrue sempre o emite; o único emissor conhecido
   sem ele é um script manual local fora da CI. Identificador malformado vira 401, não erro.
2. **Claims vigentes sem erro novo** (o hook tem de preservar `sub`/`role`/`session_id`/`iat`/`exp`/`aud`; se não, o gate interrompe com `sso_gate_contrato_hook`). O gate roda o próprio `config.custom_access_token_hook`
   sobre os claims recebidos e, se o resultado difere, troca `request.jwt.claims` da transação
   (`set_config(..., true)`). Policies e funções que leem `auth.jwt()` decidem pelo papel,
   módulos e Cliente atuais no mesmo request, com o token antigo.
   - **Compatível com o front já publicado:** nenhum código de erro novo. A ordem de publicação
     não importa; abas antigas abertas seguem funcionando.
   - **Sem retry no cliente:** some a troca de identidade e o laço de refresh.
   - **Sem drift:** usa o hook, não uma cópia; o pgTAP monta os tokens com o hook real e falha se
     ele passar a carimbar outro claim de autorização.
3. **Edge Functions autorizam pelos claims vigentes.** As 24 funções que liam `user_role`/
   `user_modulos` do payload do JWT — para autorizar ou para repassar `p_user_role` a RPCs de
   serviço — passam a usar `claimsVigentes(req)` (`_shared/auth.ts`), que chama
   `public.sso_claims_vigentes()` pelo PostgREST com o Bearer do usuário: passa pelo gate (sessão
   encerrada → 401) e devolve os claims já atualizados. A RPC **falha fechada** se o gate da 1947
   não rodou no mesmo request (marca `sso.claims_vigentes`): com o corpo da 1924 de volta, as
   Edges respondem 503 em vez de autorizar pelo papel antigo. Por isso as Edges vão num **PR separado (B)**, mergeado só
   depois do smoke da 1947 em produção, e descem antes dela no rollback: a integração Supabase ↔
   GitHub aplica migrations e republica Edges no mesmo merge, sem pausa (runbook). Funções: as 11 de autorização por papel/módulo
   (`pcm-auvo-*`, `pmoc-generate-pdf`, `importar-relatorio-pdf`, `pcm-os-gerar-titulo`,
   `pcm-classificar-itens-gutd`, `financeiro-cobranca-emitir`), as 3 de preventivas
   (`pcm-preventivas-enviar-backlog`, `-confirmar`, `-validar-auvo`, que escrevem com service
   role) e as 10 de mídia mediada que repassam o papel a RPCs de serviço (`pcm-foto-*`,
   `pcm-documento-localizacao-atualizada-seguro`, `pcm-evidencia-resposta-segura`,
   `pcm-ingestao-foto-cadastral-grupo`, `faturavel-comprovante-seguro`).
4. **Revogação no front presa à credencial até a execução.** O aviso de `sessao_revogada` leva
   `sub`, `session_id` e o próprio Bearer que recebeu o 401. Na fila de login/logout da aba, o
   encerramento remove a sessão local só se ela ainda for essa credencial (comparação e remoção
   no mesmo trecho síncrono) e encerra no servidor SÓ essa sessão (`/logout?scope=local` com o
   próprio token). Se outra aba já removeu a mesma sessão, a tela também sai. A tela só sai
   depois dessa confirmação e se a geração da sessão na aba não mudou no meio (login/troca de
   conta durante o logout remoto não é limpo). **Entre abas:** a remoção da chave dispara o
   evento `storage` nas outras abas da origem; elas saem na hora se o usuário na tela for o da
   sessão removida. Mensagem neutra ("Sua sessão foi encerrada…").
5. **CSP gerada no build.** `apps/web/src/config/csp.ts` é a fonte única; um plugin do Vite grava
   `dist/_headers` com a origem EXATA do Supabase do ambiente (`VITE_SUPABASE_URL` do build).
   `script-src 'self'` + dois pacotes fixados do jsDelivr (pdf.js, SheetJS), sem inline/eval;
   `media-src` só o Storage do mesmo Supabase (áudio do Atendimento por URL assinada) e `blob:`.
   O script de tema e o `onload=` das fontes saíram do `index.html`; pdf.js via `import()`;
   zod `jitless`. `img-src https:` e `style-src 'unsafe-inline'` ficam como dívida declarada.
6. **O token continua no `localStorage`** e **o `jwt_expiry` não muda.** A CSP reduz a chance de
   script injetado rodar, mas não é contenção completa: um script permitido comprometido ainda
   leria o token, e `img-src https:` é canal de saída. Ver SEC-014.

## Consequências

- "Sair" derruba access e refresh token no próximo request, em todos os dispositivos.
- Troca de papel/módulos/grupo/Cliente vale no próximo request, sem erro e sem novo login. A
  sessão e o refresh token sobrevivem à troca (por desenho); a UI (menu) só atualiza quando o
  token renova ou a página recarrega — a autorização no servidor já é a nova.
- Custo medido localmente (VM com carga): ~155–170 µs por request autenticado, contra ~21 µs do
  gate da 1924. O gate segue ponto único: a migration valida o DONO efetivo da função (USAGE em
  `auth`, SELECT em `auth.sessions`, EXECUTE no hook, RLS) e recusa aplicar se faltar.
- Fora do gate (sem mudança): Storage, Realtime e URLs assinadas já emitidas (SEC-004).
  `atendimento-evolution` devolve 502 quando o PostgREST recusa a sessão: o pedido é negado,
  só o código HTTP não é o 401 (não alterado aqui; módulo Atendimento fora do escopo).
- Rollback do gate: recriar o corpo da 1924 (o front não depende deste corpo). Nunca resetar
  `pgrst.db_pre_request` (isso tira também a proteção da 1924). Rollback da CSP: tirar o plugin.
