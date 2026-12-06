-- E00-S47 — Gate por request, parte 3: sessão encerrada deixa de valer e a autorização usa os
-- claims vigentes, no próximo request (avaliação de arquitetura de 06/12/2026, lacuna S2;
-- ADR-1720, revisada após a revisão independente NO-GO de 06/12).
--
-- O que 1924 deixou aberto:
--  * "Sair" apaga a linha de `auth.sessions`, mas o access token já emitido seguia aceito pelo
--    PostgREST até expirar (`jwt_expiry` = 3600 s).
--  * Papel, módulos e Cliente do síndico são carimbados no JWT pelo `custom_access_token_hook`
--    na emissão, e as policies confiam neles: o papel antigo valia por até 1 h.
--
-- Esta migration (aditiva; substitui o corpo de `public.sso_verificar_sessao()` e cria
-- `public.sso_claims_vigentes()`):
--  a) 401 `sessao_revogada` quando o JWT autenticado não traz `sub`/`session_id` válidos, ou a
--     sessão não existe mais em `auth.sessions`, é de outro usuário ou venceu (`not_after`).
--     Todo token do GoTrue traz `session_id`; token sem ele não tem como ser encerrado e passa
--     a ser recusado (falha fechada; o único emissor conhecido sem `session_id` é o script
--     manual local `pcm-comprovante-ingestao/manual-http-e2e.mjs`, fora da CI).
--  b) Claims vigentes SEM 401: o gate roda o próprio `config.custom_access_token_hook` sobre os
--     claims recebidos e, se o resultado difere, troca `request.jwt.claims` da transação por ele
--     (`set_config(..., true)`). Policies e funções que leem `auth.jwt()` passam a ver o papel,
--     os módulos e o Cliente atuais no MESMO request, com o token antigo.
--     - Compatível com o front já publicado: não há código novo de erro, nada para o app tratar.
--       Por isso a ordem de publicação (front × migration) não importa.
--     - Sem drift: o gate usa o hook, não uma cópia dele. Claim novo no hook vale aqui sozinho.
--
-- Custo por request autenticado, na mesma transação do dado: 1 leitura por PK em
-- `auth.sessions` + o hook (relê `config.usuarios`, resolve módulos pelo grupo ou individuais e,
-- só para síndico, `config.usuario_cliente`). Medição local no relatório do E00-S47.
--
-- Reverso: recriar public.sso_verificar_sessao() com o corpo da 1924 (o front não depende deste
-- corpo) e `drop function if exists public.sso_claims_vigentes();` depois de reverter as Edge
-- Functions que a chamam. Nunca resetar `pgrst.db_pre_request` para reverter: isso tira também
-- a proteção da 1924.

-- Pré-condição: o DONO EFETIVO da função (CREATE OR REPLACE preserva o dono da 1924) precisa ler
-- auth.sessions e executar o hook. Sem isso o gate quebraria TODO request autenticado; melhor a
-- migration falhar inteira aqui.
do $$
declare
  v_dono oid;
  v_nome text;
  v_bypass boolean;
  v_rls boolean;
begin
  select p.proowner into v_dono
    from pg_proc p where p.oid = to_regprocedure('public.sso_verificar_sessao()');
  v_dono := coalesce(v_dono, (select oid from pg_roles where rolname = current_user));
  select r.rolname, r.rolbypassrls or r.rolsuper into v_nome, v_bypass from pg_roles r where r.oid = v_dono;
  select c.relrowsecurity into v_rls from pg_class c where c.oid = 'auth.sessions'::regclass;
  if not has_schema_privilege(v_dono, 'auth', 'usage')
     or not has_schema_privilege(v_dono, 'config', 'usage')
     or not has_table_privilege(v_dono, 'config.usuarios', 'select')
     or not has_table_privilege(v_dono, 'auth.sessions', 'select')
     or not has_function_privilege(v_dono, 'config.custom_access_token_hook(jsonb)', 'execute')
     or (v_rls and not v_bypass) then
    raise exception 'E00-S47: o dono do gate (%) não lê auth.sessions/executa o hook; o gate derrubaria a API', v_nome;
  end if;
end;
$$;

create or replace function public.sso_verificar_sessao()
returns void language plpgsql volatile security definer set search_path = '' as $$
declare
  v_claims jsonb := nullif(current_setting('request.jwt.claims', true), '')::jsonb;
  v_uuid constant text := '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$';
  v_uid uuid;
  v_ativo boolean;
  v_revogadas_em timestamptz;
  v_iat timestamptz;
  v_vigentes jsonb;
  v_revogada boolean := false;
begin
  if coalesce(v_claims ->> 'role', '') <> 'authenticated' then
    return;
  end if;

  -- (a) Identidade e sessão viva. Identificador malformado vira 401, não erro de cast.
  if coalesce(v_claims ->> 'sub', '') !~ v_uuid or coalesce(v_claims ->> 'session_id', '') !~ v_uuid then
    v_revogada := true;
  else
    v_uid := (v_claims ->> 'sub')::uuid;
    if not exists (
         select 1 from auth.sessions s
          where s.id = (v_claims ->> 'session_id')::uuid and s.user_id = v_uid
            and (s.not_after is null or s.not_after > now())) then
      v_revogada := true;
    end if;
  end if;

  if not v_revogada then
    select u.ativo, u.sessoes_revogadas_em into v_ativo, v_revogadas_em
      from config.usuarios u where u.user_id = v_uid;
    if not found then
      -- Compatibilidade da 1924: sem perfil e sem papel no token, nada a revogar (grants e RLS
      -- normais decidem). Papel carimbado sem perfil = perfil apagado depois do login: nega.
      if coalesce(v_claims ->> 'user_role', '') = '' then
        return;
      end if;
      v_revogada := true;
    else
      v_iat := to_timestamp(nullif(v_claims ->> 'iat', '')::double precision);
      v_revogada := not v_ativo
        or (v_revogadas_em is not null and (v_iat is null or v_iat < v_revogadas_em));
    end if;
  end if;

  if v_revogada then
    raise sqlstate 'PGRST' using
      message = json_build_object(
        'code', 'sessao_revogada',
        'message', 'Sessão encerrada. Entre novamente.',
        'details', null,
        'hint', null)::text,
      detail = json_build_object('status', 401, 'headers', json_build_object())::text;
  end if;

  -- (b) Claims vigentes: o que o hook emitiria agora, aplicado a ESTE request.
  v_vigentes := config.custom_access_token_hook(
    jsonb_build_object('user_id', v_uid, 'claims', v_claims)) -> 'claims';
  -- Contrato do hook: objeto que preserva a identidade assinada. Se mudar, interrompe (500) em vez
  -- de seguir com os claims antigos justamente quando a garantia falhou.
  if v_vigentes is null or jsonb_typeof(v_vigentes) <> 'object'
     or v_vigentes -> 'sub' is distinct from v_claims -> 'sub'
     or v_vigentes -> 'role' is distinct from v_claims -> 'role'
     or v_vigentes -> 'session_id' is distinct from v_claims -> 'session_id'
     or v_vigentes -> 'iat' is distinct from v_claims -> 'iat'
     or v_vigentes -> 'exp' is distinct from v_claims -> 'exp'
     or v_vigentes -> 'aud' is distinct from v_claims -> 'aud' then
    raise exception 'sso_gate_contrato_hook' using errcode = 'P0001',
      hint = 'custom_access_token_hook não devolveu claims compatíveis; ver ADR-1720.';
  end if;
  if v_vigentes is distinct from v_claims then
    perform set_config('request.jwt.claims', v_vigentes::text, true);
  end if;
  -- Marca da transação: os claims deste request já são os vigentes (sso_claims_vigentes exige).
  perform set_config('sso.claims_vigentes', v_uid::text, true);
end;
$$;
revoke all on function public.sso_verificar_sessao() from public;
grant execute on function public.sso_verificar_sessao() to anon, authenticated, service_role;

-- Para Edge Functions que autorizam pelo papel/módulo: chamada com o Bearer do usuário, passa
-- pelo gate (sessão viva, claims vigentes) e devolve os claims de autorização JÁ atualizados.
create or replace function public.sso_claims_vigentes()
returns jsonb language plpgsql stable security invoker set search_path = '' as $$
begin
  -- Falha fechada: só responde se o gate desta migration rodou NESTE request para ESTE usuário.
  -- Com o corpo da 1924 de volta (rollback parcial), a Edge recebe erro (503), não os claims
  -- antigos com nome de vigentes.
  if coalesce(current_setting('sso.claims_vigentes', true), '') is distinct from (auth.jwt() ->> 'sub') then
    raise exception 'sso_claims_vigentes_sem_gate' using errcode = 'P0001',
      hint = 'O gate public.sso_verificar_sessao da 1947 não rodou neste request; ver runbook revogacao-sessao.';
  end if;
  return jsonb_build_object(
    'sub', auth.jwt() ->> 'sub',
    'user_role', auth.jwt() -> 'user_role',
    'user_modulos', coalesce(auth.jwt() -> 'user_modulos', '{}'::jsonb),
    'cliente_id', auth.jwt() -> 'cliente_id');
end;
$$;
revoke all on function public.sso_claims_vigentes() from public, anon;
grant execute on function public.sso_claims_vigentes() to authenticated;

alter role authenticator set pgrst.db_pre_request to 'public.sso_verificar_sessao';
notify pgrst, 'reload config';
