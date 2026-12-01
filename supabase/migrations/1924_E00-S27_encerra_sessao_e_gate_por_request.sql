-- E00-S27 — Revogação imediata, parte 2: encerra a sessão e nega já no próximo request (ADR-1707).
--
-- O que 1859 deixou aberto (caso ADM-01 do caderno do Fabrício, 01/12/2026):
--  * `sso_revogar_usuario` grava `ativo=false`, mas não encerra a sessão: o refresh token segue
--    vivo e o access token carimbado continua aceito por toda policy que confia só em
--    `auth.jwt()` (a maioria do histórico) até expirar (`jwt_expiry` = 3600s).
--  * `ativo` também pode ser trocado por UPDATE cru via API (grant + policy `usuarios_update`),
--    sem motivo e sem auditoria.
--
-- Esta migration:
--  1. `config.usuarios.sessoes_revogadas_em`: carimbo do último encerramento de sessões.
--  2. Trigger em `config.usuarios`: quando `ativo` passa de true para false, carimba e apaga
--     `auth.sessions` do usuário (refresh tokens caem em cascata). Vale para qualquer caminho.
--  3. Trava: papel `authenticated`/`anon` não muda `ativo` nem o carimbo por UPDATE cru; o único
--     caminho pela API é `sso_revogar_usuario`/`sso_reativar_usuario` (motivo obrigatório +
--     `audit.events`).
--  4. `public.sso_verificar_sessao()`: função pre-request do PostgREST (`pgrst.db_pre_request`).
--     Roda antes de TODO request da API de dados (tabela, view, RPC) e recusa com 401
--     `sessao_revogada` quando o usuário do JWT está inativo ou quando o JWT foi emitido antes
--     do último encerramento. Cobre o histórico inteiro de policies sem reescrever nenhuma.
--
-- Cliente-síndico: mesma regra, nada além. Síndico ativo não muda em nada; síndico desativado
-- perde a sessão — as funções/views do Portal já exigiam `u.ativo`, faltava valer nas policies
-- que confiam no JWT.
--
-- Reverso:
--   alter role authenticator reset pgrst.db_pre_request; notify pgrst, 'reload config';
--   drop trigger if exists usuarios_encerra_sessao_ao_desativar on config.usuarios;
--   drop trigger if exists usuarios_ativo_so_por_comando on config.usuarios;
--   drop function if exists public.sso_verificar_sessao();
--   drop function if exists config.tg_usuarios_encerra_sessao();
--   drop function if exists config.tg_usuarios_ativo_so_por_comando();
--   alter table config.usuarios drop column if exists sessoes_revogadas_em;

alter table config.usuarios add column if not exists sessoes_revogadas_em timestamptz;

comment on column config.usuarios.sessoes_revogadas_em is
  'E00-S27: momento do último encerramento de sessões. JWT com iat anterior é recusado por public.sso_verificar_sessao().';

-- 3. Trava do UPDATE cru. `current_user` é `authenticated` quando o UPDATE vem da API; dentro das
-- RPCs security definer (dono postgres) é `postgres`, então o comando auditado passa.
create or replace function config.tg_usuarios_ativo_so_por_comando()
returns trigger language plpgsql set search_path = '' as $$
begin
  if current_user in ('authenticated', 'anon')
     and (new.ativo is distinct from old.ativo
          or new.sessoes_revogadas_em is distinct from old.sessoes_revogadas_em) then
    raise exception 'use_sso_revogar_usuario' using errcode = '42501',
      hint = 'Desativar/reativar usuário só por config.sso_revogar_usuario/sso_reativar_usuario (motivo obrigatório e auditoria).';
  end if;
  return new;
end;
$$;

drop trigger if exists usuarios_ativo_so_por_comando on config.usuarios;
create trigger usuarios_ativo_so_por_comando
  before update on config.usuarios
  for each row execute function config.tg_usuarios_ativo_so_por_comando();

-- 2. Encerramento das sessões. BEFORE para o carimbo entrar na mesma linha; o DELETE em
-- auth.sessions leva os refresh tokens junto (FK on delete cascade).
create or replace function config.tg_usuarios_encerra_sessao()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  v_encerradas integer := 0;
begin
  if old.ativo and not new.ativo then
    new.sessoes_revogadas_em := clock_timestamp();
    begin
      delete from auth.sessions where user_id = new.user_id;
      get diagnostics v_encerradas = row_count;
      insert into audit.events(actor_id, action, entity, entity_id, payload)
      values (auth.uid(), 'usuario.sessoes_encerradas', 'usuarios', new.user_id,
              jsonb_build_object('sessoesEncerradas', v_encerradas, 'em', new.sessoes_revogadas_em));
    exception when insufficient_privilege then
      -- Sem acesso a auth.sessions: o gate por request (sso_verificar_sessao) continua negando;
      -- o registro deixa a falha visível em vez de travar a desativação.
      insert into audit.events(actor_id, action, entity, entity_id, payload)
      values (auth.uid(), 'usuario.sessoes_nao_encerradas', 'usuarios', new.user_id,
              jsonb_build_object('erro', sqlerrm, 'em', new.sessoes_revogadas_em));
    end;
  end if;
  return new;
end;
$$;
revoke all on function config.tg_usuarios_encerra_sessao() from public, anon, authenticated;

drop trigger if exists usuarios_encerra_sessao_ao_desativar on config.usuarios;
create trigger usuarios_encerra_sessao_ao_desativar
  before update of ativo on config.usuarios
  for each row execute function config.tg_usuarios_encerra_sessao();

-- 4. Gate por request. Fica em `public` de propósito: o PostgREST chama o pre-request já no papel
-- do request, e `anon` não tem USAGE em `config` — em `config`, todo request anônimo quebraria
-- (achado do pgTAP). Exposta como RPC é inofensiva: só devolve void ou o mesmo 401.
-- Só olha JWT de usuário (`role = authenticated`); anon e service_role passam sem consulta.
-- Sem linha em config.usuarios: JWT com `user_role` carimbado é negado (perfil apagado depois
-- do login — falha fechado, achado da revisão adversarial); sem `user_role` passa, porque o
-- hook só emite papel nulo para quem não tem perfil e esse token não concede nada.
create or replace function public.sso_verificar_sessao()
returns void language plpgsql stable security definer set search_path = '' as $$
declare
  v_claims jsonb := nullif(current_setting('request.jwt.claims', true), '')::jsonb;
  v_uid uuid;
  v_ativo boolean;
  v_revogadas_em timestamptz;
  v_iat timestamptz;
begin
  if coalesce(v_claims ->> 'role', '') <> 'authenticated' then
    return;
  end if;
  v_uid := nullif(v_claims ->> 'sub', '')::uuid;
  select u.ativo, u.sessoes_revogadas_em into v_ativo, v_revogadas_em
    from config.usuarios u where u.user_id = v_uid;
  if not found then
    if coalesce(v_claims ->> 'user_role', '') = '' then
      return;
    end if;
    v_ativo := false;
  end if;
  v_iat := to_timestamp(nullif(v_claims ->> 'iat', '')::double precision);
  if not v_ativo
     or (v_revogadas_em is not null and (v_iat is null or v_iat < v_revogadas_em)) then
    raise sqlstate 'PGRST' using
      message = json_build_object(
        'code', 'sessao_revogada',
        'message', 'Acesso revogado. Entre novamente.',
        'details', null,
        'hint', null)::text,
      detail = json_build_object('status', 401, 'headers', json_build_object())::text;
  end if;
end;
$$;
revoke all on function public.sso_verificar_sessao() from public;
grant execute on function public.sso_verificar_sessao() to anon, authenticated, service_role;

alter role authenticator set pgrst.db_pre_request to 'public.sso_verificar_sessao';
notify pgrst, 'reload config';
