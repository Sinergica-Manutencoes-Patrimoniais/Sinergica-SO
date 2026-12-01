---
name: "docs-adr-1707-revogacao-encerra-sessao-e-gate-por-request-md"
description: "Documento Sinérgica SO: ADR-1707 — E00-S27 parte 2: desativar encerra as sessões e um gate por request (pre-request do PostgREST) nega JWT ainda válido"
alwaysApply: false
---

# ADR-1707 — Desativar encerra a sessão e o banco nega no próximo request (E00-S27, parte 2)

**Status:** decidida (01/12/2026). Complementa a ADR-1691; não a substitui.

## Contexto

A ADR-1691 entregou `sso_revogar_usuario`/`sso_reativar_usuario` (motivo + auditoria) e a releitura
ao vivo `config.sso_acesso_atual`. O caso ADM-01 do caderno do Fabrício (01/12/2026) mostrou o que
ficou aberto:

1. **A sessão não cai.** O refresh token do usuário desativado continua vivo; o app segue renovando.
2. **A maior parte das policies confia só em `auth.jwt()`.** A ADR-1691 deixou o retrofit fora de
   escopo; com o access token carimbado (`jwt_expiry` = 3600 s), o usuário desativado continua
   lendo e escrevendo nessas tabelas por até 1 hora.
3. **`ativo` muda por UPDATE cru via API** (grant `update` + policy `usuarios_update`), sem motivo e
   sem auditoria.

## Decisão

1. **Gate por request no PostgREST** (`pgrst.db_pre_request = public.sso_verificar_sessao`). Roda
   antes de todo request da API de dados (tabela, view, RPC), relê `config.usuarios` e recusa com
   HTTP 401 `{"code":"sessao_revogada"}` quando o usuário do JWT está inativo ou quando o JWT foi
   emitido (`iat`) antes do último encerramento (`config.usuarios.sessoes_revogadas_em`). Cobre o
   histórico inteiro de policies **sem reescrever nenhuma** — é o retrofit que a ADR-1691 deixou como
   dívida, feito num ponto só. Custo: uma leitura por chave primária por request de usuário.
2. **Encerramento de sessões no banco, por trigger.** Quando `ativo` passa de true para false (por
   qualquer caminho), um trigger carimba `sessoes_revogadas_em` e apaga `auth.sessions` do usuário;
   os refresh tokens caem em cascata. Todos os dispositivos caem no mesmo evento. O GoTrue passa a
   recusar `getUser()` dessa sessão, o que derruba também as Edge Functions que usam `requireAuth`.
   - **Por que não a Admin API na Edge Function `config-gerenciar-usuario`:** o GoTrue não tem
     "logout por user_id" na Admin API (`auth.admin.signOut` exige o JWT do próprio usuário), e uma
     chamada HTTP fora da transação deixaria revogação auditada e sessão viva desencontradas se uma
     das duas falhasse. O trigger roda na mesma transação do comando auditado. Se o banco não tiver
     permissão em `auth.sessions`, a desativação não trava: grava `usuario.sessoes_nao_encerradas`
     em `audit.events` e o gate do item 1 continua negando.
3. **`ativo` só muda pelo comando.** Trigger recusa UPDATE de `ativo`/`sessoes_revogadas_em` vindo
   dos papéis `authenticated`/`anon` (`use_sso_revogar_usuario`). Motivo obrigatório e auditoria
   passam a valer para todo caminho pela API.
4. **Reativar exige login novo.** O JWT emitido antes do encerramento continua negado; só sessão nova
   (iat posterior) passa. Isso muda a leitura de AC-6 da ADR-1691 ("mesma sessão recupera"): a
   sessão antiga foi encerrada, então não há "mesma sessão" para recuperar.
5. **Front cai na próxima ação.** O client Supabase recebe um `fetch` que reconhece 401
   `sessao_revogada` e o `AuthProvider` encerra a sessão local, limpa o cache do TanStack Query e
   mostra o motivo na tela de login. Não há push em tempo real (fora de escopo da spec).

### Cliente-síndico

Mesma regra, nada além dela: síndico **ativo** não muda em nada (o gate só olha `ativo` e o
carimbo). Síndico **desativado** perde a sessão — as views/funções do Portal já exigiam `u.ativo`;
agora vale também nas policies que confiavam no JWT. Não há regra nova para o Portal.

## Consequências

- Usuário desativado: próximo request à API de dados → 401; refresh → falha; Edge Function com
  `requireAuth` → 401. Provado por pgTAP, teste HTTP e Chromium (ver `specs/E00-S27-*/tasks.md`).
- **Fora do gate (dívida registrada):** Storage (`storage.objects` usa RLS com `auth.jwt()` e não
  passa pelo PostgREST) e Realtime aceitam o access token até expirar (≤ 1 h), sem renovação possível.
  Registrado em `docs/SECURITY_DEBT.md` (SEC-004).
- `service_role` e `anon` nunca são afetados (integrações não caem por engano).
- Reverso no cabeçalho de `1924_E00-S27_encerra_sessao_e_gate_por_request.sql`.
