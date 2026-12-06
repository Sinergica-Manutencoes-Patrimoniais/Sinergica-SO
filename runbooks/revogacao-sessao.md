---
name: runbook-revogacao-sessao
description: Runbook E00-S27 — sessão de usuário desativado não encerrada, ou gate por request derrubando/travando a API. Puxe em incidente de login/401 em massa.
alwaysApply: false
---

# Runbook — Revogação de sessão (E00-S27, ADR-1707)

## Cenário
Três situações previsíveis do mecanismo da migration `1924_E00-S27_encerra_sessao_e_gate_por_request.sql`:

1. **Sessão não encerrada.** A desativação gravou `usuario.sessoes_nao_encerradas` em `audit.events`
   (o banco não teve privilégio para apagar `auth.sessions`). O usuário segue negado em toda
   request da API de dados (o gate `public.sso_verificar_sessao` continua valendo), mas **só o gate
   o segura**: o refresh token vive, o GoTrue aceita `/user` e Storage/Realtime aceitam o token.
2. **401 `sessao_revogada` em massa**, ou a API inteira devolvendo erro: o gate pre-request quebrou
   ou o `config.usuarios` está inconsistente.
3. **API inteira travada.** O gate lê `config.usuarios` em **todo** request de usuário. Um
   `ALTER TABLE config.usuarios` (ou qualquer DDL que pegue `ACCESS EXCLUSIVE` nela) bloqueia
   todos os requests até o fim da transação — com `lock_timeout` de 8 s, vira erro em cascata.

## Sintomas
- (1) Linha `usuario.sessoes_nao_encerradas` em `audit.events`.
- (2) Muitos usuários ativos caindo para o login com "Seu acesso foi revogado…"; ou 5xx em toda
  chamada `/rest/v1`.
- (3) Toda a API lenta/parada logo depois de uma migration que toca `config.usuarios`.

## Diagnóstico rápido
1. `select created_at, entity_id, payload from audit.events where action = 'usuario.sessoes_nao_encerradas' order by created_at desc limit 20;`
2. `select rolconfig from pg_roles where rolname = 'authenticator';` — confere se o gate está ligado.
3. `select pid, mode, granted, query from pg_locks l join pg_stat_activity a using (pid) where relation = 'config.usuarios'::regclass;`

## Procedimento
1. **(1) Sessão não encerrada:** como `postgres` no SQL editor, `delete from auth.sessions where user_id = '<entity_id>';`
   e confirme `select count(*) from auth.sessions where user_id = '<entity_id>'` = 0. Abra dívida se repetir
   (privilégio do dono da função em `auth.sessions` mudou).
2. **(2) Gate derrubando usuários ativos:** desligue o gate (retorno abaixo), investigue a função e religue.
3. **(3) API travada por DDL:** cancele a transação que segura o lock (`select pg_cancel_backend(<pid>)`).
   Migrations que alteram `config.usuarios` devem rodar fora do horário de uso e com `lock_timeout` curto.

## Validação (resolvido?)
- [ ] (1) Zero sessões do usuário; refresh do token dele devolve 400.
- [ ] (2)/(3) Login e navegação de um usuário ativo funcionando; `/rest/v1` sem 5xx.

## Rollback / mitigação
- Desligar o gate sem tocar dado: `alter role authenticator reset pgrst.db_pre_request; notify pgrst, 'reload config';`
  (o pgTAP `E00-S27_encerra_sessao_gate_request.test.sql` passa a falhar de propósito enquanto ele estiver desligado).
- Religar: `alter role authenticator set pgrst.db_pre_request to 'public.sso_verificar_sessao'; notify pgrst, 'reload config';`

## E00-S47 (ADR-1720): logout e troca de papel
- O gate nega token de sessão apagada/vencida ou sem `session_id` (401 `sessao_revogada`) e
  aplica ao request os claims vigentes (papel/módulos/Cliente), sem erro. "Volto para o login ao
  clicar" logo depois de "Sair" em outro dispositivo é esperado (o `signOut()` é global).

### Ordem de publicação: dois PRs, dois merges
A integração Supabase ↔ GitHub aplica as migrations **e** republica as Edge Functions no mesmo
merge na `main`, sem pausa entre os dois. Por isso a E00-S47 vai em **dois PRs**:

| PR | Branch | Conteúdo | Compatível com |
|---|---|---|---|
| **A** | `feat/E00-S47-a-gate-front` | front (CSP, encerramento de sessão por credencial e entre abas), migration 1947 (gate + `sso_claims_vigentes()`), testes, docs | as Edges **atuais** (nenhuma Edge muda; elas não usam a RPC nova) e o front antigo |
| **B** | `feat/E00-S47-b-edges-claims-vigentes` (em cima de A) | `_shared/auth.ts` com `claimsVigentes(req)` + as 24 Edges que passam a usá-lo + teste de integração | só funciona com a 1947 aplicada |

1. Merge do **PR A**. A integração aplica a 1947 (e republica o front pelo Netlify).
2. **Smoke da 1947 em produção** (abaixo). Só segue se os três itens passarem.
3. Merge do **PR B** (rebase na `main` antes). A integração republica as 24 Edges.
4. Smoke das Edges (abaixo).

Se o smoke da 1947 falhar: **não** mergear o PR B; voltar o gate (rollback, passo 2) e abrir
incidente. O PR A sozinho já fecha o logout e a troca de papel no PostgREST; o PR B fecha as Edges.

### Smoke da 1947 (entre o PR A e o PR B; só leitura)
1. `select r.rolconfig from pg_roles r where r.rolname = 'authenticator';` contém
   `pgrst.db_pre_request=public.sso_verificar_sessao`;
2. `select p.proowner::regrole, p.provolatile, position('sso.claims_vigentes' in p.prosrc) > 0 as gate_novo
   from pg_proc p where p.oid = 'public.sso_verificar_sessao()'::regprocedure;` → dono esperado, `v`, `true`;
3. com uma conta de teste (não um usuário real): entrar no app e abrir uma tela de leitura (200);
   `POST /rest/v1/rpc/sso_claims_vigentes` com o token dela → **200** com o papel e os módulos
   atuais (é a RPC de que o PR B depende); "Sair" e repetir a leitura com o token copiado antes
   → 401 `sessao_revogada`.

### Smoke das Edges (depois do PR B)
- Com a mesma conta de teste, uma ação de leitura que passe por uma Edge de mídia (ex.: abrir uma
  foto mediada) → 200. Logs da Edge sem `sso_claims_vigentes_sem_gate`.
- Se o gate estiver ausente ou voltado à 1924, as Edges **falham fechado**, mas com códigos
  diferentes: as de autorização por papel/módulo e as de preventivas devolvem **503**
  ("Não foi possível confirmar as permissões atuais"); as de mídia mediada (`pcm-foto-*`,
  `pcm-documento-*`, `pcm-evidencia-*`, `pcm-ingestao-foto-*`, `faturavel-comprovante-seguro`)
  capturam qualquer falha de identidade e devolvem **401**. Para diagnosticar, olhe o log da Edge
  (erro da RPC), não só o código HTTP.

### Rollback (ordem inversa)
1. **Edges primeiro:** reverter o PR B (revert na `main` republica as 24 Edges anteriores).
2. **Depois o gate:** recriar `public.sso_verificar_sessao()` com o corpo da migration `1924` e
   `notify pgrst, 'reload config';` (o front funciona com os dois corpos).
3. Por último (opcional), `drop function if exists public.sso_claims_vigentes();`.
- Se o gate voltar à 1924 com as Edges do PR B ainda no ar (rollback parcial), elas falham
  fechado (503/401 como acima) — nunca autorizam pelo papel antigo. Termine o passo 1.
- **Não** use o reset de `db_pre_request` da seção "Rollback / mitigação" para reverter a 1947:
  ele tira também a proteção da 1924.
- Erro `sso_gate_contrato_hook` em todo request: o `custom_access_token_hook` mudou e deixou de
  preservar `sub`/`role`/`session_id`/`iat`/`exp`/`aud`. Volte o hook ou o gate (passo 2).

### Diagnóstico de lock
Além de `config.usuarios`, o gate lê `auth.sessions`, `config.usuario_modulos`, `config.grupos`,
`config.grupo_modulos` e `config.usuario_cliente` em todo request autenticado; DDL com
`ACCESS EXCLUSIVE` em qualquer uma delas trava a API.

## Autoridade e SLA
- Quem executa: `@devops`/superadmin com acesso ao SQL editor. Quem pode acionar: gestão ou plantão.
- SLA: (1) encerrar a sessão em até 1 h (janela máxima do access token); (2)/(3) mitigar em até 15 min.

## Alerta sugerido (ainda não existe)
- Disparar aviso quando surgir `usuario.sessoes_nao_encerradas` em `audit.events` — é o único sinal de
  que a revogação ficou só no gate. Registrado em `docs/SECURITY_DEBT.md` (SEC-004).

## Pós-incidente
- Registrar o que houve; criar story de investigação se a causa-raiz não foi resolvida.
