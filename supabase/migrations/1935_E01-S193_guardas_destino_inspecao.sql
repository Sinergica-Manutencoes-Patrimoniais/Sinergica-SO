-- ADR-1715: exclusividade do destino da inconformidade antes da ativação.
-- Reverso operacional: o gate permanece fechado. A guarda do vínculo já criado continua ativa.
do $migration$
begin
  -- A integração GitHub executa o bloco como uma transação própria.
  set local lock_timeout = '5s';

  create function pcm.sso_guardar_chamado_inspecao() returns trigger
  language plpgsql security definer set search_path = '' as $$
  begin
    if tg_op = 'UPDATE' and old.origem_inspecao_item_id is not distinct from new.origem_inspecao_item_id then
      return new;
    end if;
    if coalesce((select g.habilitado from pcm.sso_inspecao_backlog_escopo_gate g where g.id for share), false)
      or exists (select 1 from pcm.sso_pendencias_tecnicas p where p.inspecao_item_id = new.origem_inspecao_item_id) then
      raise exception 'chamado_inspecao_congelado' using errcode = '55000';
    end if;
    return new;
  end;
  $$;

  create function pcm.sso_guardar_destino_inspecao() returns trigger
  language plpgsql security definer set search_path = '' as $$
  declare
    v_tem_pendencia boolean;
  begin
    -- O UPDATE já travou o item, a mesma linha que a RPC de confirmação trava antes de criar a Pendência.
    select exists (select 1 from pcm.sso_pendencias_tecnicas p where p.inspecao_item_id = new.id)
      into v_tem_pendencia;
    if v_tem_pendencia then
      if new.destino is distinct from 'backlog' then
        raise exception 'destino_inspecao_congelado' using errcode = '55000';
      end if;
    elsif new.destino in ('os', 'chamado', 'backlog')
      and coalesce((select g.habilitado from pcm.sso_inspecao_backlog_escopo_gate g where g.id), false) then
      raise exception 'destino_inspecao_congelado' using errcode = '55000';
    end if;
    return new;
  end;
  $$;

  revoke all on function pcm.sso_guardar_chamado_inspecao(), pcm.sso_guardar_destino_inspecao()
    from public, anon, authenticated, service_role;

  create trigger sso_guardar_chamado_inspecao
    before insert or update of origem_inspecao_item_id on pcm.chamados
    for each row when (new.origem_inspecao_item_id is not null)
    execute function pcm.sso_guardar_chamado_inspecao();

  create trigger sso_guardar_destino_inspecao
    before update of destino on pcm.inspecao_itens
    for each row when (old.destino is distinct from new.destino)
    execute function pcm.sso_guardar_destino_inspecao();
end;
$migration$;
