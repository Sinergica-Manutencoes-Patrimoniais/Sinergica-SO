-- FIN-01 / ADR-1714: projeção mínima de linhas sujeita ao gate de itens publicados.
-- CREATE OR REPLACE preserva assinatura, proprietário e privilégios da migration 1929.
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
    or (p_tipo = 'linhas' and (
      not coalesce((select g.habilitado from financeiro.sso_servico_extra_gate g where g.id), false)
      or not coalesce((select g.habilitado from comercial.sso_itens_publicos_gate g where g.id), false)
    )) then
    raise exception 'indisponivel' using errcode = '55000';
  end if;

  return query
  select p.id, o.id, o.numero, p.versao_atual, coalesce(pub.publicado_em, p.created_at),
    case when p_tipo = 'integral' then pub.payload_publico->>'preco_centavos' end,
    case when p_tipo = 'linhas' then coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', linha.item->'id',
        'descricao', linha.item->'descricao',
        'quantidade', linha.item->'quantidade'
      ) order by linha.posicao)
      from jsonb_array_elements(itens.itens) with ordinality as linha(item, posicao)
    ), '[]'::jsonb) else '[]'::jsonb end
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
