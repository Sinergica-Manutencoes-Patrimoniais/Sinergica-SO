-- E00-S43 — nenhuma função usada por policy de leitura trava linha numa transação READ ONLY.
--
-- Todo GET do PostgREST roda em transação read-only e a policy roda dentro da consulta. Policy que
-- chega a `SELECT … FOR SHARE/UPDATE` quebra toda leitura da tabela com 25006 (076cbdba, 12/11:
-- pcm.equipamentos/sistemas/sistema_itens). O lint estático `scripts/check-policy-readonly.mjs`
-- pega isso no código das migrations; este teste prova no banco montado.
--
-- Ler as tabelas não serve: no banco de teste elas estão vazias e a USING só roda por linha. Aqui,
-- toda função de que uma policy de SELECT/ALL depende (pg_depend) é chamada com argumentos NULL,
-- como `authenticated` (superadmin e colaborador), dentro de transação read-only. Só 25006 conta:
-- outro erro (argumento nulo, permissão) é assunto de outro teste.
begin;
select plan(2);

create temp table e00s43_falhas (papel text, funcao text, erro text) on commit drop;
grant select, insert on e00s43_falhas to authenticated;

create temp table e00s43_chamadas on commit drop as
select distinct
  p.oid::regprocedure::text as funcao,
  format(
    'select %s(%s)',
    p.oid::regproc,
    coalesce((select string_agg(format('null::%s', format_type(t, null)), ', ' order by o)
              from unnest(p.proargtypes::oid[]) with ordinality as a(t, o)), '')
  ) as sql
from pg_policy pol
join pg_depend d on d.classid = 'pg_policy'::regclass and d.objid = pol.oid and d.refclassid = 'pg_proc'::regclass
join pg_proc p on p.oid = d.refobjid
where pol.polcmd in ('r', '*')          -- SELECT e ALL: as que rodam num GET
  and p.prokind = 'f';
grant select on e00s43_chamadas to authenticated;

create or replace function pg_temp.e00s43_chamar(p_papel text) returns int language plpgsql as $$
declare
  c record;
  n int := 0;
begin
  for c in select * from e00s43_chamadas loop
    begin
      execute c.sql;
      n := n + 1;
    exception
      when sqlstate '25006' then
        insert into e00s43_falhas values (p_papel, c.funcao, sqlerrm);
      when others then
        n := n + 1;
    end;
  end loop;
  return n;
end;
$$;

set transaction read only;
set local role authenticated;

set local request.jwt.claims = '{"sub":"00000000-0000-4000-8000-0000000e0043","role":"authenticated","user_role":"superadmin"}';
select pg_temp.e00s43_chamar('superadmin');
select is(
  (select coalesce(string_agg(funcao || ': ' || erro, '; '), '') from e00s43_falhas where papel = 'superadmin'),
  '',
  'superadmin: nenhuma função de policy de leitura trava linha em transação read-only (25006)'
);

set local request.jwt.claims = '{"sub":"00000000-0000-4000-8000-0000000e0044","role":"authenticated","user_role":"colaborador","user_modulos":{"pcm":"escrita","comercial":"escrita","financeiro":"escrita","atendimento":"escrita"}}';
select pg_temp.e00s43_chamar('colaborador');
select is(
  (select coalesce(string_agg(funcao || ': ' || erro, '; '), '') from e00s43_falhas where papel = 'colaborador'),
  '',
  'colaborador: nenhuma função de policy de leitura trava linha em transação read-only (25006)'
);

select * from finish();
rollback;
