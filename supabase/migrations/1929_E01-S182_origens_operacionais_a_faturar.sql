-- FIN-01 / ADR-1714: seleção operacional de origem. Os comandos preservam a autorização.
do $migration$
begin
  create or replace function financeiro.sso_listar_origens_proposta_faturavel(
    p_cliente_id uuid, p_tipo text, p_busca text default '', p_apos uuid default null
  )
  returns table(id uuid, os_id uuid, os_numero text, versao integer,
    publicada_em timestamptz, valor_centavos text, linhas jsonb)
  language plpgsql stable security definer set search_path = ''
  as $func$
  begin
    if p_tipo is null or p_tipo not in ('integral', 'linhas', 'modo')
      or p_busca is null or length(p_busca) > 80 then
      raise exception 'parametros_invalidos' using errcode = '22023';
    end if;
    if config.sso_autorizar_acao('faturavel.efetivar', p_cliente_id) is not true
      or (p_tipo = 'linhas' and config.sso_autorizar_acao('orcamento.emitir', p_cliente_id) is not true) then
      raise exception 'sem_acesso' using errcode = '42501';
    end if;
    if not coalesce((select g.habilitado from financeiro.sso_modo_faturamento_gate g where g.id), false)
      or (p_tipo = 'integral' and not coalesce(
        (select g.habilitado from financeiro.sso_proposta_faturavel_gate g where g.id), false))
      or (p_tipo = 'linhas' and not coalesce(
        (select g.habilitado from financeiro.sso_servico_extra_gate g where g.id), false)) then
      raise exception 'indisponivel' using errcode = '55000';
    end if;

    return query
    select p.id, o.id, o.numero, p.versao_atual, coalesce(pub.publicado_em, p.created_at),
      case when p_tipo = 'integral' then pub.payload_publico->>'preco_centavos' end,
      case when p_tipo = 'linhas' then itens.itens else '[]'::jsonb end
    from comercial.propostas p
    join comercial.proposta_origens_operacionais origem on origem.proposta_id = p.id
    join pcm.listas_materiais l on l.id = origem.lista_materiais_id
      and l.cliente_id = p_cliente_id and l.ordem_servico_id = origem.ordem_servico_id
    join pcm.ordens_servico o on o.id = origem.ordem_servico_id
      and o.client_id = p_cliente_id and o.deleted_at is null
    left join comercial.sso_orcamento_publicacoes pub on pub.proposta_id = p.id and pub.versao = p.versao_atual
    left join financeiro.sso_modo_faturamento_propostas m on m.proposta_id = p.id
      and m.cliente_id = p_cliente_id
    left join lateral (
      select c.modo_novo from financeiro.sso_modo_faturamento_correcoes c
      where c.proposta_id = m.proposta_id order by c.revisao desc limit 1
    ) correcao on true
    left join comercial.sso_itens_publicos_proposta itens
      on p_tipo = 'linhas' and itens.proposta_id = p.id and itens.versao = p.versao_atual
    where p.deleted_at is null and p.status = 'aceita'
      and (p_apos is null or p.id > p_apos)
      and strpos(lower(o.numero), lower(btrim(p_busca))) > 0
      and (p_tipo = 'modo'
        or (p_tipo = 'integral' and coalesce(correcao.modo_novo, m.modo) = 'integral'
          and pub.payload_publico->>'preco_centavos' ~ '^(0|[1-9][0-9]{0,11}|1000000000000)$'
          and not exists (select 1 from financeiro.itens_faturaveis i
            where i.cliente_id = p_cliente_id and i.origem_tipo = 'proposta_operacional' and i.origem_id = p.id))
        or (p_tipo = 'linhas' and coalesce(correcao.modo_novo, m.modo) = 'linhas' and itens.itens is not null))
      and (p_tipo = 'modo' or exists (
        select 1 from comercial.sso_portal_proposta_comandos c
        where c.payload->>'propostaId' = p.id::text and c.payload->>'versao' = p.versao_atual::text
          and c.payload->>'decisao' = 'aceita' and c.resultado->>'state' = 'aceita'
      ))
    order by p.id limit 20;
  end;
  $func$;

  revoke all on function financeiro.sso_listar_origens_proposta_faturavel(uuid,text,text,uuid)
    from public, anon, authenticated, service_role;
  grant execute on function financeiro.sso_listar_origens_proposta_faturavel(uuid,text,text,uuid)
    to authenticated;

  create or replace function financeiro.sso_relatorio_despesas_faturaveis(p_cliente_id uuid,p_inicio date,p_fim date)
  returns jsonb language plpgsql stable security definer set search_path='' as $func$
  declare despesas bigint; previsto numeric; realizado numeric; sem_previsto bigint; sem_realizado bigint; itens bigint; original numeric; conferido numeric; sem_conferencia bigint;
  begin
    if not coalesce((select habilitado from pcm.sso_resumo_despesa_gate where id),false) or not coalesce((select habilitado from financeiro.sso_faturamento_gate where id),false) then raise exception 'indisponivel' using errcode='55000'; end if;
    if auth.uid() is null or p_cliente_id is null or p_inicio is null or p_fim is null or not isfinite(p_inicio) or not isfinite(p_fim) or p_inicio>p_fim or p_fim-p_inicio>730
      or (config.sso_autorizar_acao('despesa_visita.gerir', p_cliente_id) is not true
        and config.sso_autorizar_acao('custo.ler', p_cliente_id) is not true) or config.sso_autorizar_acao('faturavel.efetivar',p_cliente_id) is distinct from true then raise exception 'sem_acesso_ou_periodo_invalido' using errcode='42501'; end if;
    select count(*),coalesce(sum(previsto_centavos),0),coalesce(sum(realizado_centavos),0),count(*) filter(where previsto_centavos is null),count(*) filter(where realizado_centavos is null)
      into despesas,previsto,realizado,sem_previsto,sem_realizado from pcm.despesas_visita where cliente_id=p_cliente_id and status='ativa' and data between p_inicio and p_fim;
    select count(*),coalesce(sum(valor_original_centavos),0),coalesce(sum(valor_conferido_centavos),0),count(*) filter(where valor_conferido_centavos is null)
      into itens,original,conferido,sem_conferencia from financeiro.itens_faturaveis where cliente_id=p_cliente_id and status<>'cancelado' and competencia between p_inicio and p_fim;
    return jsonb_build_object('inicio',p_inicio,'fim',p_fim,'despesas',jsonb_build_object('quantidade',despesas,'previstoCentavos',previsto::text,'realizadoCentavos',realizado::text,'semPrevisto',sem_previsto,'semRealizado',sem_realizado),
      'faturaveis',jsonb_build_object('quantidade',itens,'originalCentavos',original::text,'conferidoCentavos',conferido::text,'semConferencia',sem_conferencia),
      'medidasSomaveisEntreSi',false,'criterioFaturavel','data_competencia');
  end $func$;

  create or replace function financeiro.sso_relatorio_despesas_faturaveis_mediado(
    p_ator_esperado uuid, p_cliente_id uuid, p_inicio date, p_fim date
  ) returns jsonb language plpgsql volatile security definer set search_path = '' as $func$
  begin
    if current_setting('transaction_isolation') <> 'read committed' then raise exception 'isolamento_nao_suportado' using errcode = '25001'; end if;
    if not pg_catalog.pg_try_advisory_xact_lock_shared(pg_catalog.hashtextextended('sso-autorizacao-confirmacao-visita', 0)) then raise exception 'autorizacao_em_alteracao' using errcode = '55P03'; end if;
    perform 1 from financeiro.sso_relatorio_despesas_mediado_gate where id and habilitado for share;
    if not found then raise exception 'relatorio_bloqueado' using errcode = '55000'; end if;
    perform 1 from pcm.sso_resumo_despesa_gate where id and habilitado for share;
    if not found then raise exception 'relatorio_bloqueado' using errcode = '55000'; end if;
    perform 1 from financeiro.sso_faturamento_gate where id and habilitado for share;
    if not found then raise exception 'relatorio_bloqueado' using errcode = '55000'; end if;
    if auth.uid() is null or auth.uid() is distinct from p_ator_esperado or p_cliente_id is null or
       (config.sso_autorizar_acao('despesa_visita.gerir', p_cliente_id) is not true
        and config.sso_autorizar_acao('custo.ler', p_cliente_id) is not true) or
       config.sso_autorizar_acao('faturavel.efetivar', p_cliente_id) is distinct from true then
      raise exception 'sem_acesso' using errcode = '42501';
    end if;
    perform 1 from pcm.clientes where id = p_cliente_id for share;
    if not found or (config.sso_autorizar_acao('despesa_visita.gerir', p_cliente_id) is not true
        and config.sso_autorizar_acao('custo.ler', p_cliente_id) is not true) or
       config.sso_autorizar_acao('faturavel.efetivar', p_cliente_id) is distinct from true then
      raise exception 'sem_acesso' using errcode = '42501';
    end if;
    return financeiro.sso_relatorio_despesas_faturaveis(p_cliente_id, p_inicio, p_fim);
  end $func$;

  create or replace function financeiro.sso_listar_servicos_extra(p_cliente_id uuid,p_apos uuid,p_limite integer)
  returns table(id uuid,os_id uuid,proposta_id uuid,versao integer,linha_id uuid,quantidade integer,preco_unitario_centavos text,chave_evento text,justificativa text,ator_id uuid,decisao text)
  language plpgsql stable security definer set search_path='' as $func$
  begin
    if not coalesce((select habilitado from financeiro.sso_servico_extra_gate g where g.id),false) then raise exception 'indisponivel' using errcode='55000'; end if;
    if auth.uid() is null or p_cliente_id is null or config.sso_autorizar_acao('faturavel.efetivar',p_cliente_id) is distinct from true then raise exception 'sem_acesso' using errcode='42501'; end if;
    if p_limite is null or p_limite not between 1 and 100 then raise exception 'paginacao_invalida' using errcode='22023'; end if;
    return query select d.id,d.os_id,d.proposta_id,d.versao,d.linha_id,d.quantidade,d.preco_unitario_centavos::text,d.chave_evento,d.justificativa,d.ator_id,dec.decisao
      from financeiro.sso_servicos_extra_declarados d left join financeiro.sso_servicos_extra_decisoes dec on dec.declaracao_id=d.id
      where d.cliente_id=p_cliente_id and (p_apos is null or d.id>p_apos) order by d.id limit p_limite;
  end $func$;

  create or replace function financeiro.sso_listar_servicos_extra_mediado(p_cliente_id uuid,p_apos uuid,p_limite integer)
  returns table(id uuid,os_id uuid,proposta_id uuid,versao integer,linha_id uuid,quantidade integer,preco_unitario_centavos text,chave_evento text,justificativa text,ator_id uuid,decisao text)
  language plpgsql volatile security definer set search_path='' as $func$
  begin
    if current_setting('transaction_isolation') <> 'read committed' then raise exception 'isolamento_nao_suportado' using errcode='25001'; end if;
    if not pg_catalog.pg_try_advisory_xact_lock_shared(pg_catalog.hashtextextended('sso-autorizacao-confirmacao-visita',0)) then raise exception 'autorizacao_em_alteracao' using errcode='55P03'; end if;
    perform 1 from financeiro.sso_leitura_fato_servico_gate g where g.id and g.habilitado for share;
    if not found then raise exception 'consulta_desabilitada' using errcode='55000'; end if;
    if auth.uid() is null or p_cliente_id is null or p_limite is null or p_limite not between 1 and 100
      or config.sso_autorizar_acao('faturavel.efetivar',p_cliente_id) is distinct from true then raise exception 'sem_acesso' using errcode='42501'; end if;
    return query select x.* from financeiro.sso_listar_servicos_extra(p_cliente_id,p_apos,p_limite) x;
  end; $func$;
end;
$migration$;
