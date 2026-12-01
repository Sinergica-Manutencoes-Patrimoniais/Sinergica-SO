-- E01-S182 / ADR-1706: descoberta paginada para o seletor A Faturar.
-- A função e seus privilégios são instalados juntos, inclusive fora de uma transação da CLI.
do $migration$
begin
  create function financeiro.sso_listar_clientes_faturaveis(
    p_apos uuid default null,
    p_limite integer default 100
  )
  returns table (id uuid, nome text)
  language plpgsql
  stable
  security definer
  set search_path = ''
  as $func$
  begin
    if p_limite is null or p_limite not between 1 and 100 then
      raise exception 'limite_invalido' using errcode = '22023';
    end if;
    if auth.uid() is null then
      return;
    end if;

    return query
      select c.id, c.nome
      from pcm.clientes c
      where c.ativo
        and c.deleted_at is null
        and (p_apos is null or c.id > p_apos)
        and config.sso_autorizar_acao('faturavel.efetivar', c.id) is true
      order by c.id
      limit p_limite;
  end;
  $func$;

  revoke all on function financeiro.sso_listar_clientes_faturaveis(uuid, integer)
    from public, anon, authenticated, service_role;
  grant execute on function financeiro.sso_listar_clientes_faturaveis(uuid, integer)
    to authenticated;
end;
$migration$;

-- Retorno após reverter o frontend:
-- drop function financeiro.sso_listar_clientes_faturaveis(uuid, integer);
