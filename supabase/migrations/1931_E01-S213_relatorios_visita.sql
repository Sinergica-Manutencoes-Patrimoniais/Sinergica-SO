-- ADR-1714. Reverso: remover sso_relatorio_visitas, o trigger sso_carimbar_finalizacao_os
-- e sua função. A coluna nullable pode permanecer para preservar os carimbos registrados.
do $migration$
begin
  alter table pcm.ordens_servico add column if not exists finalizada_em timestamptz;

  create or replace function pcm.sso_carimbar_finalizacao_os()
  returns trigger language plpgsql set search_path = '' as $fn$
  begin
    if tg_op = 'UPDATE' then
      if new.status is not distinct from old.status then
        new.finalizada_em := old.finalizada_em;
      elsif new.status = 'finalizado' then
        new.finalizada_em := pg_catalog.statement_timestamp();
      else
        new.finalizada_em := null;
      end if;
    else
      -- Importações podem nascer finalizadas. A data histórica vem do check-out, quando presente.
      new.finalizada_em := null;
    end if;
    return new;
  end;
  $fn$;

  revoke all on function pcm.sso_carimbar_finalizacao_os() from public, anon, authenticated, service_role;
  create or replace trigger sso_carimbar_finalizacao_os before insert or update on pcm.ordens_servico
    for each row execute function pcm.sso_carimbar_finalizacao_os();

  create or replace function pcm.sso_relatorio_visitas(
    p_inicio date, p_fim date, p_cliente_id uuid, p_apos_inicio timestamptz, p_apos_id uuid
  )
  returns table(
    id uuid, cliente_id uuid, inicio_em timestamptz, dia date, hora_inicio time,
    estado text, natureza text, os_ids uuid[], equipe_ids uuid[]
  )
  language sql stable security invoker set search_path = '' as $fn$
    select v.id, v.cliente_id, v.inicio_em,
      (v.inicio_em at time zone v.fuso)::date,
      (v.inicio_em at time zone v.fuso)::time,
      v.estado, v.natureza,
      array(
        select o.id
        from pcm.visita_ordens_servico vo
        join pcm.ordens_servico o on o.id = vo.os_id and o.client_id = vo.cliente_id
        where vo.visita_id = v.id and vo.cliente_id = v.cliente_id and vo.encerrado_em is null
          and o.deleted_at is null and o.status <> 'cancelado'
        order by vo.sequencia, o.id
      ),
      array(
        select e.funcionario_id
        from pcm.visita_equipes e
        where e.visita_id = v.id and e.cliente_id = v.cliente_id and e.encerrado_em is null
        union
        select v.responsavel_id where v.responsavel_id is not null
        order by 1
      )
    from pcm.visitas v
    where (p_cliente_id is null or v.cliente_id = p_cliente_id)
      and v.estado not in ('rascunho', 'cancelada')
      and isfinite(p_inicio) and isfinite(p_fim)
      and v.inicio_em >= ((p_inicio::timestamp - interval '1 day') at time zone 'UTC')
      and v.inicio_em < ((p_fim::timestamp + interval '2 days') at time zone 'UTC')
      and (v.inicio_em at time zone v.fuso)::date between p_inicio and p_fim
      and ((p_apos_inicio is null and p_apos_id is null) or (v.inicio_em, v.id) > (p_apos_inicio, p_apos_id))
    order by v.inicio_em, v.id
    limit 100;
  $fn$;

  revoke all on function pcm.sso_relatorio_visitas(date,date,uuid,timestamptz,uuid) from public, anon, authenticated, service_role;
  grant execute on function pcm.sso_relatorio_visitas(date,date,uuid,timestamptz,uuid) to authenticated;
end;
$migration$;
