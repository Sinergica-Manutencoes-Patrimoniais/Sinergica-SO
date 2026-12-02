-- E00-S46 — Escopo por Cliente em todo o sistema, fatia F0 (fundação). ADR-1713, decisão P-12.
--
-- Regra: o usuário interno ativo tem o Cliente C no escopo se
--   (a) o papel dele está em `papeis_globais` (padrão: superadmin), ou
--   (b) tem concessão ativa com cliente_id nulo (global), individual ou por perfil ativo, ou
--   (c) tem concessão ativa com cliente_id = C, individual ou por perfil ativo, de QUALQUER ação.
-- Síndico: escopo = `config.usuario_cliente` (mesma regra do Portal; nada muda para ele).
-- Avaliado no estado atual do banco a cada chamada, nunca no JWT (revogação imediata, ADR-1707).
--
-- Esta migration NÃO muda acesso de ninguém: só cria as funções, a configuração (gate DESLIGADO),
-- a ação `cliente.acessar` e o relatório de impacto. As fatias F1+ é que aplicam as funções no RLS
-- (policy RESTRICTIVE) e nas RPCs SECURITY DEFINER.
--
-- Gate desligado ⇒ `sso_escopo_cliente_global()` devolve true para todo usuário autenticado
-- (comportamento de hoje). Ligar em produção é passo do @devops depois do relatório de impacto
-- e das concessões definidas pelo dono (ADR-1713, F8).
--
-- Reverso (antes de qualquer fatia consumidora):
--   drop function if exists config.sso_relatorio_impacto_escopo_cliente();
--   drop function if exists config.sso_exigir_cliente_no_escopo(uuid);
--   drop function if exists config.sso_cliente_no_escopo(uuid);
--   drop function if exists config.sso_clientes_no_escopo();
--   drop function if exists config.sso_escopo_cliente_global();
--   drop function if exists config.sso_escopo_cliente_calcular(uuid);
--   drop table if exists config.sso_escopo_cliente_config;
--   (a ação `cliente.acessar` fica: pode haver concessão dela; desative as concessões.)

-- ---------------------------------------------------------------------------------------------
-- 1. Configuração: gate + papéis com escopo global (Pergunta 1 do ADR-1713 em aberto com o dono;
--    trocar a resposta = UPDATE auditado desta linha, sem migration de regra).
-- ---------------------------------------------------------------------------------------------
create table if not exists config.sso_escopo_cliente_config (
  id boolean primary key default true check (id),
  habilitado boolean not null default false,
  papeis_globais text[] not null default array['superadmin']::text[]
    check (not ('cliente-sindico' = any (papeis_globais))
           and papeis_globais <@ array['superadmin', 'supervisor', 'colaborador']::text[]),
  atualizado_em timestamptz not null default now()
);
alter table config.sso_escopo_cliente_config enable row level security;
alter table config.sso_escopo_cliente_config force row level security;
revoke all on config.sso_escopo_cliente_config from public, anon, authenticated, service_role;
insert into config.sso_escopo_cliente_config (id, habilitado) values (true, false)
on conflict (id) do nothing;

comment on table config.sso_escopo_cliente_config is
  'E00-S46/ADR-1713: gate do escopo por Cliente (desligado = todos veem tudo, como antes) e papéis com escopo global. Mudança só por migration ou @devops, com registro em audit.events.';

create or replace function config.tg_sso_escopo_cliente_config_audit()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  new.atualizado_em := clock_timestamp();
  insert into audit.events (actor_id, action, entity, entity_id, payload)
  values (auth.uid(), 'escopo_cliente.config_alterada', 'sso_escopo_cliente_config', null,
          jsonb_build_object('antes', to_jsonb(old), 'depois', to_jsonb(new)));
  return new;
end;
$$;
revoke all on function config.tg_sso_escopo_cliente_config_audit() from public, anon, authenticated;
drop trigger if exists sso_escopo_cliente_config_audit on config.sso_escopo_cliente_config;
create trigger sso_escopo_cliente_config_audit
  before update on config.sso_escopo_cliente_config
  for each row execute function config.tg_sso_escopo_cliente_config_audit();

-- ---------------------------------------------------------------------------------------------
-- 2. Ação nova: só leitura, para quem precisa ver o Cliente sem nenhuma capacidade operacional.
--    Conta para o escopo como qualquer outra concessão; não autoriza nenhuma ação mediada.
-- ---------------------------------------------------------------------------------------------
insert into config.sso_acoes (codigo, modulo, nivel, exige_concessao_individual)
values ('cliente.acessar', 'pcm', 'leitura', false)
on conflict (codigo) do nothing;
-- Elegibilidade de módulo (guarda da 1876: ação sem linha aqui nasce morta). Quem lê PCM, Comercial
-- ou Financeiro pode receber o acesso ao Cliente.
insert into config.sso_acao_modulos (acao, modulo, nivel) values
  ('cliente.acessar', 'pcm', 'leitura'),
  ('cliente.acessar', 'comercial', 'leitura'),
  ('cliente.acessar', 'financeiro', 'leitura')
on conflict (acao, modulo) do nothing;

-- ---------------------------------------------------------------------------------------------
-- 3. Núcleo do cálculo (interno: sem grant). Ignora gate e JWT; só olha o estado do banco.
-- ---------------------------------------------------------------------------------------------
create or replace function config.sso_escopo_cliente_calcular(
  p_usuario uuid, out escopo_global boolean, out clientes uuid[])
language sql stable security definer set search_path = '' as $$
  with u as (
    select u.user_id, u.papel
    from config.usuarios u
    where u.user_id = p_usuario and u.ativo
  ),
  conc as (
    -- concessões ativas do usuário: individuais e as dos perfis ativos em que está ativo
    select g.cliente_id
    from u join config.sso_concessoes g on g.ativa and g.usuario_id = u.user_id
    where u.papel <> 'cliente-sindico'
    union all
    select g.cliente_id
    from u
    join config.sso_usuario_perfis up on up.usuario_id = u.user_id and up.ativo
    join config.sso_perfis p on p.id = up.perfil_id and p.ativo
    join config.sso_concessoes g on g.ativa and g.perfil_id = p.id
    where u.papel <> 'cliente-sindico'
  )
  select
    coalesce((select u.papel <> 'cliente-sindico'
                     and (u.papel = any ((select c.papeis_globais from config.sso_escopo_cliente_config c where c.id)::text[])
                          or exists (select 1 from conc where conc.cliente_id is null))
              from u), false),
    coalesce((select array_agg(distinct x.cliente_id order by x.cliente_id) from (
                select conc.cliente_id from conc where conc.cliente_id is not null
                union
                select uc.cliente_id
                from u join config.usuario_cliente uc on uc.user_id = u.user_id
                where u.papel = 'cliente-sindico'
              ) x), '{}'::uuid[]);
$$;
revoke all on function config.sso_escopo_cliente_calcular(uuid) from public, anon, authenticated;

-- Sessão "de sistema": migration, cron e trigger rodando como dono, ou service_role. O GUC `role`
-- é o que o PostgREST troca a cada request (`set local role authenticated|anon`) e SECURITY
-- DEFINER não o altera; claims vazias NÃO contam como sistema (um `authenticated` sem claims é
-- tratado como usuário sem escopo).
create or replace function config.sso_escopo_cliente_sessao_sistema()
returns boolean language sql stable set search_path = '' as $$
  select coalesce(nullif(current_setting('role', true), ''), 'none') not in ('authenticated', 'anon');
$$;
revoke all on function config.sso_escopo_cliente_sessao_sistema() from public, anon;
grant execute on function config.sso_escopo_cliente_sessao_sistema() to authenticated, service_role;

-- O papel do JWT precisa bater com o do banco (mesma regra de sso_autorizar_acao): JWT carimbado
-- antes de uma troca de papel não herda o escopo do papel antigo.
create or replace function config.sso_escopo_cliente_usuario_valido()
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from config.usuarios u
    where u.user_id = auth.uid() and u.ativo and u.papel = auth.jwt() ->> 'user_role');
$$;
revoke all on function config.sso_escopo_cliente_usuario_valido() from public, anon;
grant execute on function config.sso_escopo_cliente_usuario_valido() to authenticated;

-- ---------------------------------------------------------------------------------------------
-- 4. API pública (authenticated). Uso nas policies sempre como initplan:
--      (select config.sso_escopo_cliente_global())
--      or cliente_id = any ((select config.sso_clientes_no_escopo())::uuid[])
-- ---------------------------------------------------------------------------------------------
create or replace function config.sso_escopo_cliente_global()
returns boolean language sql stable security definer set search_path = '' as $$
  select case
    when config.sso_escopo_cliente_sessao_sistema() then true
    when not coalesce((select c.habilitado from config.sso_escopo_cliente_config c where c.id), false) then true
    when not config.sso_escopo_cliente_usuario_valido() then false
    else (config.sso_escopo_cliente_calcular(auth.uid())).escopo_global
  end;
$$;
revoke all on function config.sso_escopo_cliente_global() from public, anon;
grant execute on function config.sso_escopo_cliente_global() to authenticated, service_role;

create or replace function config.sso_clientes_no_escopo()
returns uuid[] language sql stable security definer set search_path = '' as $$
  select case
    when auth.uid() is null or not config.sso_escopo_cliente_usuario_valido() then '{}'::uuid[]
    else (config.sso_escopo_cliente_calcular(auth.uid())).clientes
  end;
$$;
revoke all on function config.sso_clientes_no_escopo() from public, anon;
grant execute on function config.sso_clientes_no_escopo() to authenticated, service_role;

-- Linha sem Cliente (p_cliente nulo) não é dado de Cliente: fica só na regra de módulo.
create or replace function config.sso_cliente_no_escopo(p_cliente uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select p_cliente is null
      or config.sso_escopo_cliente_global()
      or p_cliente = any (config.sso_clientes_no_escopo());
$$;
revoke all on function config.sso_cliente_no_escopo(uuid) from public, anon;
grant execute on function config.sso_cliente_no_escopo(uuid) to authenticated, service_role;

-- Guarda das RPCs SECURITY DEFINER: chame com o Cliente resolvido pela LINHA (travada quando for
-- comando), nunca só pelo parâmetro recebido. Mesmo código das mediadas: 42501 `sem_acesso`.
create or replace function config.sso_exigir_cliente_no_escopo(p_cliente uuid)
returns void language plpgsql stable security definer set search_path = '' as $$
begin
  if not config.sso_cliente_no_escopo(p_cliente) then
    raise exception 'sem_acesso' using errcode = '42501',
      hint = 'Cliente fora do escopo do usuário (ADR-1713).';
  end if;
end;
$$;
revoke all on function config.sso_exigir_cliente_no_escopo(uuid) from public, anon;
grant execute on function config.sso_exigir_cliente_no_escopo(uuid) to authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 5. Relatório de impacto (só superadmin; ignora o gate): o que cada usuário interno ativo
--    passaria a ver se o gate ligasse hoje. Base da decisão de concessões antes da F8.
-- ---------------------------------------------------------------------------------------------
create or replace function config.sso_relatorio_impacto_escopo_cliente()
returns table (
  usuario_id uuid, nome text, papel text, modulos text[], escopo_global boolean,
  clientes_ativos integer, clientes_no_escopo integer, clientes_perdidos integer)
language plpgsql stable security definer set search_path = '' as $$
declare v_total integer;
begin
  if not exists (select 1 from config.usuarios u
                 where u.user_id = auth.uid() and u.ativo and u.papel = 'superadmin'
                   and u.papel = auth.jwt() ->> 'user_role') then
    raise exception 'sem_acesso' using errcode = '42501';
  end if;
  select count(*)::integer into v_total from pcm.clientes c where c.ativo and c.deleted_at is null;
  return query
  select u.user_id, u.nome, u.papel,
         coalesce((select array_agg(m.modulo || ':' || m.nivel order by m.modulo)
                   from config.usuario_modulos m where m.user_id = u.user_id), '{}'::text[]),
         e.escopo_global,
         v_total,
         case when e.escopo_global then v_total else (
           select count(*)::integer from pcm.clientes c
           where c.ativo and c.deleted_at is null and c.id = any (e.clientes)) end,
         case when e.escopo_global then 0 else v_total - (
           select count(*)::integer from pcm.clientes c
           where c.ativo and c.deleted_at is null and c.id = any (e.clientes)) end
  from config.usuarios u
  cross join lateral config.sso_escopo_cliente_calcular(u.user_id) e
  where u.ativo and u.papel <> 'cliente-sindico'
  order by 8 desc, u.nome;
end;
$$;
revoke all on function config.sso_relatorio_impacto_escopo_cliente() from public, anon;
grant execute on function config.sso_relatorio_impacto_escopo_cliente() to authenticated;
