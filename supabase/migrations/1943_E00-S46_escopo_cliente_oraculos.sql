-- E00-S46 — Escopo por Cliente: ajustes da revisão do #215 (F6) e nits do #214 (ADR-1713).
--
-- 1. BAIXO-3 do #215: com o gate ligado, config.sso_registro_no_escopo_do_usuario devolve false também
--    para registro INEXISTENTE (antes, true, e a Edge Function respondia 404 enquanto o registro de
--    outro Cliente dava 403: oráculo de existência). Agora os dois casos dão o mesmo erro na Edge
--    (_shared/escopo-cliente.ts). Quem tem escopo global segue sem consulta, como antes. Gate
--    desligado: continua true para tudo (nada muda).
-- 2. Nit do #214: marketing.fn_vincular_oportunidade dá o mesmo erro para oportunidade inexistente e
--    fora do escopo (sem oráculo); com escopo global (inclusive gate desligado), mantém
--    oportunidade_inexistente.
--
-- Reverso: recriar as duas funções como na 1942 e na 1941.

create or replace function config.sso_registro_no_escopo_do_usuario(p_usuario_id uuid, p_tipo text, p_id uuid)
returns boolean language plpgsql stable security definer set search_path = '' as $$
declare
  v_achou boolean;
  v_cliente uuid;
  v_escopo record;
begin
  if not coalesce((select c.habilitado from config.sso_escopo_cliente_config c where c.id), false) then
    return true;
  end if;
  if p_usuario_id is null or p_tipo is null then return false; end if;
  if not exists (select 1 from config.usuarios u where u.user_id = p_usuario_id and u.ativo
                 and u.papel <> 'cliente-sindico') then
    return false;
  end if;
  select * into v_escopo from config.sso_escopo_cliente_calcular(p_usuario_id);
  if v_escopo.escopo_global then return true; end if;
  if p_tipo = 'global' then return false; end if;
  if p_id is null then return true; end if;

  case p_tipo
    when 'cliente' then
      select true, c.id into v_achou, v_cliente from pcm.clientes c where c.id = p_id;
    when 'os' then
      select true, o.client_id into v_achou, v_cliente from pcm.ordens_servico o where o.id = p_id;
    when 'lancamento' then
      select true, l.cliente_id into v_achou, v_cliente from financeiro.lancamentos l where l.id = p_id;
    when 'ocorrencia_preventiva' then
      select true, p.cliente_id into v_achou, v_cliente
        from pcm.ocorrencias_preventivas o join pcm.planos_preventivos p on p.id = o.plano_id where o.id = p_id;
    when 'avaliacao_preventiva' then
      select true, p.cliente_id into v_achou, v_cliente
        from pcm.avaliacoes_preventivas a
        join pcm.ocorrencias_preventivas o on o.id = a.ocorrencia_id
        join pcm.planos_preventivos p on p.id = o.plano_id where a.id = p_id;
    when 'pmoc_record' then
      select true, pr.client_id into v_achou, v_cliente
        from pcm.pmoc_records r join pcm.pmoc_properties pr on pr.id = r.property_id where r.id = p_id;
    else
      return false;
  end case;
  -- BAIXO-3: inexistente = mesmo resultado que outro Cliente (false), para não virar oráculo.
  if not coalesce(v_achou, false) then return false; end if;
  if v_cliente is null then return true; end if;
  return v_cliente = any (v_escopo.clientes);
end;
$$;
revoke all on function config.sso_registro_no_escopo_do_usuario(uuid, text, uuid) from public, anon, authenticated;
grant execute on function config.sso_registro_no_escopo_do_usuario(uuid, text, uuid) to service_role;

CREATE OR REPLACE FUNCTION marketing.fn_vincular_oportunidade(p_entrada_id uuid, p_oportunidade_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_cliente uuid;
begin
  -- Vincular toca os dois contextos: escrever no Marketing exige escrita lá; apontar para uma
  -- oportunidade exige, no mínimo, poder vê-la no Comercial.
  -- Releitura ao vivo (E00-S27/ADR-1691), não o claim do token: a RPC é tão sensível quanto a
  -- policy, e quem foi revogado não pode continuar lendo com o token que já tem. De quebra, a
  -- função devolve boolean — some a armadilha do `NULL in (...)`, que produzia NULL e fazia
  -- `if NULL then raise` NÃO disparar (fail-open silencioso, achado pelo pgTAP do caso negado).
  if not (
    config.sso_acesso_atual('marketing', 'escrita')
    and config.sso_acesso_atual('comercial', 'leitura')
  ) then
    raise exception 'sem_permissao' using errcode = '42501';
  end if;

  -- E00-S46 (nit da revisão do #214): oportunidade inexistente e oportunidade fora do escopo dão o
  -- MESMO erro para quem não tem escopo global (sem oráculo de existência). Com o gate desligado
  -- (escopo global para todos), segue como antes: inexistente → oportunidade_inexistente.
  select o.cliente_id into v_cliente from comercial.oportunidades o where o.id = p_oportunidade_id;
  if not found then
    if config.sso_escopo_cliente_global() then
      raise exception 'oportunidade_inexistente' using errcode = '22023';
    end if;
    raise exception 'sem_acesso' using errcode = '42501';
  end if;
  perform config.sso_exigir_cliente_no_escopo(v_cliente);

  -- O `unique` de `oportunidade_id` é quem garante AC-15: a segunda tentativa levanta 23505.
  update marketing.entradas_anuncio
     set oportunidade_id = p_oportunidade_id
   where id = p_entrada_id;
  if not found then
    raise exception 'entrada_inexistente' using errcode = '22023';
  end if;
end;
$function$;
