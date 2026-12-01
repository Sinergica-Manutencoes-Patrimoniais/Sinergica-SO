---
name: runbook-revogacao-sessao
description: Runbook E00-S27 — sessão de usuário desativado não encerrada, ou gate por request derrubando/travando a API. Puxe em incidente de login/401 em massa.
alwaysApply: false
---

# Runbook — Revogação de sessão (E00-S27, ADR-1707)

## Cenário
Três situações previsíveis do mecanismo da migration `1922_E00-S27_encerra_sessao_e_gate_por_request.sql`:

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

## Autoridade e SLA
- Quem executa: `@devops`/superadmin com acesso ao SQL editor. Quem pode acionar: gestão ou plantão.
- SLA: (1) encerrar a sessão em até 1 h (janela máxima do access token); (2)/(3) mitigar em até 15 min.

## Alerta sugerido (ainda não existe)
- Disparar aviso quando surgir `usuario.sessoes_nao_encerradas` em `audit.events` — é o único sinal de
  que a revogação ficou só no gate. Registrado em `docs/SECURITY_DEBT.md` (SEC-004).

## Pós-incidente
- Registrar o que houve; criar story de investigação se a causa-raiz não foi resolvida.
