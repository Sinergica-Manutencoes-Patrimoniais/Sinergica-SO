-- E01-S193 (caderno do Fabrício, BKL-01): a lista de Pendências técnicas mostrava a CHAVE da
-- pergunta ("Pergunta p1"), não o texto do questionário congelado ("Disjuntor geral com
-- aquecimento"). As listas (1024 e afins) devolvem só a chave; o texto inequívoco já é resolvido
-- por pcm.sso_descricao_historica_pendencia (0890, última versão em 1588), usada na promoção.
--
-- Esta RPC de leitura devolve, em lote, o texto das Pendências pedidas, pela mesma regra:
-- * só com execucao.validar no Cliente (mesma capacidade das listas);
-- * Pendência de outro Cliente ou inexistente é omitida (não vaza existência);
-- * texto ambíguo ou indisponível volta null, e o front mostra a chave como antes.
-- Só leitura; não muda nenhuma RPC existente.
--
-- Reversão: drop function pcm.sso_textos_perguntas_pendencias(uuid, uuid[]);

create function pcm.sso_textos_perguntas_pendencias(p_cliente_id uuid, p_pendencias uuid[])
returns table (pendencia_id uuid, texto text)
language plpgsql stable security definer set search_path = '' as $$
declare
  v_id uuid;
begin
  if auth.uid() is null or p_cliente_id is null
    or config.sso_autorizar_acao('execucao.validar', p_cliente_id) is distinct from true then
    raise exception 'sem_acesso' using errcode = '42501';
  end if;
  if p_pendencias is null or cardinality(p_pendencias) > 100 then
    raise exception 'pedido_invalido' using errcode = '22023';
  end if;
  for v_id in
    select distinct x.id from unnest(p_pendencias) as x(id)
    where exists (select 1 from pcm.sso_pendencias_tecnicas p where p.id = x.id and p.cliente_id = p_cliente_id)
    order by x.id
  loop
    pendencia_id := v_id;
    begin
      texto := pcm.sso_descricao_historica_pendencia(p_cliente_id, v_id);
    exception when sqlstate '23514' then
      texto := null;
    end;
    return next;
  end loop;
end;
$$;

revoke all on function pcm.sso_textos_perguntas_pendencias(uuid, uuid[]) from public, anon, authenticated, service_role;
grant execute on function pcm.sso_textos_perguntas_pendencias(uuid, uuid[]) to authenticated;
comment on function pcm.sso_textos_perguntas_pendencias(uuid, uuid[]) is
  'E01-S193: texto inequívoco da pergunta (questionário congelado) de até 100 Pendências do Cliente; null quando ambíguo. Só leitura.';
