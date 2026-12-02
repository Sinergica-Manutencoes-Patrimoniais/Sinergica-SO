-- E00-S46 — Escopo por Cliente, fatia F5: Comercial e Financeiro (ADR-1713). Zera a baseline do lint.
--
-- Regra de ouro desta fatia: com o gate desligado, NINGUÉM passa a ver menos. Por isso as filhas sem
-- cliente_id não usam `exists` no pai (o RLS do pai pode ser de outro módulo: um lançamento ligado a
-- OS do PCM sumiria para quem é só do Financeiro). Usam `config.sso_linha_no_escopo(tipo, id)`, que
-- resolve o Cliente do pai sem RLS e só é avaliado com o gate ligado (curto-circuito no global).
--
-- 1. config.sso_linha_no_escopo(tipo, id) → boolean (SECURITY DEFINER). id nulo → true (sem pai);
--    linha não encontrada → false (sem oráculo de existência); pai sem Cliente → true (só módulo).
--    Tipos: oportunidade, proposta (Cliente da oportunidade ou do assessment), contrato_comercial,
--    contrato_financeiro, lancamento, cobranca, os, inspecao.
-- 2. Restritivas `escopo_cliente`:
--    coluna do Cliente: comercial.oportunidades, comercial.proposta_decisoes, comercial.contratos,
--      financeiro.contratos, financeiro.lancamentos (nulo = sem Cliente), financeiro.regras_classificacao
--      (nulo = regra geral);
--    escrita também confere que a referência é do MESMO Cliente: comercial.contratos → proposta;
--      financeiro.contratos → contrato comercial (baixo (c) da revisão do #214);
--    financeiro.lancamentos confere contrato financeiro e OS também na LEITURA: um lançamento sem
--      Cliente ligado a OS/contrato de outro Cliente não pode vazar para quem só tem o próprio;
--    pelo pai (helper): comercial.oportunidade_eventos, comercial.propostas (oportunidade e assessment),
--      comercial.proposta_itens/proposta_versoes/proposta_forcos_piso, financeiro.cobrancas,
--      financeiro.cobrancas_eventos, financeiro.lancamentos_eventos, financeiro.provisoes_imposto,
--      financeiro.regua_envios, financeiro.extrato_transacoes, financeiro.transferencias (as duas pernas).
-- 3. RPCs da baseline F5 passam pela guarda: comercial.fn_ativar_contrato (Cliente da linha travada),
--    financeiro.fn_criar_plano_faturamento, pcm.fn_criar_assessment_pre_venda,
--    pcm.fn_listar_assessments_conta, pcm.fn_listar_itens_assessment (Cliente informado).
--
-- Gate desligado (padrão em produção): nada muda; `sso_escopo_cliente_global()` = true.
--
-- Reverso: drop policy escopo_cliente nas 18 tabelas; recriar as 11 RPCs pelas versões vigentes antes
-- desta migration; drop function config.sso_linha_no_escopo(text, uuid) e
-- config.sso_linha_do_cliente(text, uuid, uuid).

-- ---------------------------------------------------------------------------------------------
-- 1. Helper
-- ---------------------------------------------------------------------------------------------
create or replace function config.sso_linha_no_escopo(p_tipo text, p_id uuid)
returns boolean language plpgsql stable security definer set search_path = '' as $$
declare v_achou boolean; v_cliente uuid; v_cliente2 uuid;
begin
  if p_id is null or config.sso_escopo_cliente_global() then return true; end if;
  case p_tipo
    when 'oportunidade' then
      select true, o.cliente_id into v_achou, v_cliente from comercial.oportunidades o where o.id = p_id;
    when 'proposta' then
      select true, o.cliente_id, i.client_id into v_achou, v_cliente, v_cliente2
        from comercial.propostas p
        left join comercial.oportunidades o on o.id = p.oportunidade_id
        left join pcm.inspecoes i on i.id = p.assessment_id
       where p.id = p_id;
      if coalesce(v_achou, false) and v_cliente2 is not null
         and not (v_cliente2 = any (config.sso_clientes_no_escopo())) then
        return false;
      end if;
    when 'contrato_comercial' then
      select true, c.cliente_id into v_achou, v_cliente from comercial.contratos c where c.id = p_id;
    when 'contrato_financeiro' then
      select true, c.cliente_id into v_achou, v_cliente from financeiro.contratos c where c.id = p_id;
    when 'lancamento' then
      select true, l.cliente_id into v_achou, v_cliente from financeiro.lancamentos l where l.id = p_id;
    when 'cobranca' then
      select true, l.cliente_id into v_achou, v_cliente
        from financeiro.cobrancas c join financeiro.lancamentos l on l.id = c.lancamento_id where c.id = p_id;
    when 'os' then
      select true, o.client_id into v_achou, v_cliente from pcm.ordens_servico o where o.id = p_id;
    when 'inspecao' then
      select true, i.client_id into v_achou, v_cliente from pcm.inspecoes i where i.id = p_id;
    else
      return false;
  end case;
  if not coalesce(v_achou, false) then return false; end if;
  return v_cliente is null or v_cliente = any (config.sso_clientes_no_escopo());
end;
$$;
revoke all on function config.sso_linha_no_escopo(text, uuid) from public, anon;
grant execute on function config.sso_linha_no_escopo(text, uuid) to authenticated, service_role;

-- (c) da revisão do #214: na escrita, a referência tem de ser do MESMO Cliente da linha.
create or replace function config.sso_linha_do_cliente(p_tipo text, p_id uuid, p_cliente uuid)
returns boolean language plpgsql stable security definer set search_path = '' as $$
declare v_achou boolean; v_cliente uuid; v_cliente2 uuid;
begin
  if p_id is null then return true; end if;
  case p_tipo
    when 'proposta' then
      select true, o.cliente_id, i.client_id into v_achou, v_cliente, v_cliente2
        from comercial.propostas p
        left join comercial.oportunidades o on o.id = p.oportunidade_id
        left join pcm.inspecoes i on i.id = p.assessment_id
       where p.id = p_id;
      return coalesce(v_achou, false)
         and (v_cliente is null or v_cliente = p_cliente)
         and (v_cliente2 is null or v_cliente2 = p_cliente);
    when 'contrato_comercial' then
      select true, c.cliente_id into v_achou, v_cliente from comercial.contratos c where c.id = p_id;
      return coalesce(v_achou, false) and v_cliente = p_cliente;
    else
      return false;
  end case;
end;
$$;
revoke all on function config.sso_linha_do_cliente(text, uuid, uuid) from public, anon;
grant execute on function config.sso_linha_do_cliente(text, uuid, uuid) to authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 2. Restritivas
-- ---------------------------------------------------------------------------------------------
do $$
declare r record; v_using text; v_check text;
  -- escopo da própria coluna (nulo = sem Cliente)
  c_col constant text := '(%1$I is null or (select config.sso_escopo_cliente_global()) or %1$I = any ((select config.sso_clientes_no_escopo())::uuid[]))';
begin
  for r in select * from (values
      -- esquema, tabela, coluna do Cliente (ou null), refs de leitura+escrita, refs só de escrita
      ('comercial', 'oportunidades', 'cliente_id', array[]::text[], array[]::text[]),
      ('comercial', 'proposta_decisoes', 'cliente_id', array[]::text[], array[]::text[]),
      ('comercial', 'contratos', 'cliente_id', array[]::text[], array['=proposta|proposta_id']),
      ('financeiro', 'contratos', 'cliente_id', array[]::text[], array['=contrato_comercial|comercial_contrato_id']),
      ('financeiro', 'lancamentos', 'cliente_id', array['contrato_financeiro|contrato_id', 'os|os_id'], array[]::text[]),
      ('financeiro', 'regras_classificacao', 'cliente_id', array[]::text[], array[]::text[]),
      ('comercial', 'oportunidade_eventos', null, array['oportunidade|oportunidade_id'], array[]::text[]),
      ('comercial', 'proposta_itens', null, array['proposta|proposta_id'], array[]::text[]),
      ('comercial', 'proposta_versoes', null, array['proposta|proposta_id'], array[]::text[]),
      ('comercial', 'proposta_forcos_piso', null, array['proposta|proposta_id'], array[]::text[]),
      ('financeiro', 'cobrancas', null, array['lancamento|lancamento_id'], array[]::text[]),
      ('financeiro', 'cobrancas_eventos', null, array['cobranca|cobranca_id'], array[]::text[]),
      ('financeiro', 'lancamentos_eventos', null, array['lancamento|lancamento_id'], array[]::text[]),
      ('financeiro', 'provisoes_imposto', null, array['lancamento|lancamento_id'], array[]::text[]),
      ('financeiro', 'regua_envios', null, array['lancamento|lancamento_id'], array[]::text[]),
      ('financeiro', 'extrato_transacoes', null, array['lancamento|lancamento_id'], array[]::text[]),
      ('financeiro', 'transferencias', null, array['lancamento|lancamento_entrada_id', 'lancamento|lancamento_saida_id'], array[]::text[])
    ) t(esquema, tabela, coluna, refs, refs_escrita)
  loop
    select string_agg(x, ' and ') into v_using from (
      select format(c_col, r.coluna) x where r.coluna is not null
      union all
      select format('((select config.sso_escopo_cliente_global()) or config.sso_linha_no_escopo(%L, %I.%I))',
                    split_part(ref, '|', 1), r.tabela, split_part(ref, '|', 2))
        from unnest(r.refs) ref) q;
    select string_agg(x, ' and ') into v_check from (
      select v_using x
      union all
      select case when left(ref, 1) = '='
               -- mesma Cliente da linha (só com o gate ligado: com ele desligado nada muda)
               then format('((select config.sso_escopo_cliente_global()) or config.sso_linha_do_cliente(%L, %I.%I, %I.%I))',
                    substr(split_part(ref, '|', 1), 2), r.tabela, split_part(ref, '|', 2), r.tabela, r.coluna)
               else format('((select config.sso_escopo_cliente_global()) or config.sso_linha_no_escopo(%L, %I.%I))',
                    split_part(ref, '|', 1), r.tabela, split_part(ref, '|', 2)) end
        from unnest(r.refs_escrita) ref) q;
    execute format('drop policy if exists escopo_cliente on %I.%I', r.esquema, r.tabela);
    execute format('create policy escopo_cliente on %I.%I as restrictive for all to authenticated using (%s) with check (%s)',
      r.esquema, r.tabela, v_using, v_check);
  end loop;
end;
$$;

-- propostas: Cliente vem da oportunidade e/ou do assessment (os dois, quando houver), pelo helper
-- (sem RLS de outro módulo: um usuário só do Comercial não pode perder a proposta por não ler PCM).
drop policy if exists escopo_cliente on comercial.propostas;
create policy escopo_cliente on comercial.propostas as restrictive for all to authenticated
  using ((select config.sso_escopo_cliente_global())
    or (config.sso_linha_no_escopo('oportunidade', propostas.oportunidade_id)
        and config.sso_linha_no_escopo('inspecao', propostas.assessment_id)))
  with check ((select config.sso_escopo_cliente_global())
    or (config.sso_linha_no_escopo('oportunidade', propostas.oportunidade_id)
        and config.sso_linha_no_escopo('inspecao', propostas.assessment_id)));

-- ---------------------------------------------------------------------------------------------
-- 3. RPCs (corpo vigente + guarda)
-- ---------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION comercial.fn_ativar_contrato(p_contrato_id uuid)
 RETURNS comercial.contratos
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_contrato comercial.contratos%rowtype;
  v_plano financeiro.contratos%rowtype;
  v_etapa_atual_tipo text;
  v_etapa_ganha uuid;
  v_oportunidade_id uuid;
begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'isolamento_nao_suportado' using errcode = '25001';
  end if;
  perform comercial._fn_guarda_comercial_escrita();
  if config.sso_e03_s07_modulo_atual('comercial', true) is not true then
    raise exception 'permissao_atual_negada' using errcode = '42501';
  end if;

  select * into v_contrato from comercial.contratos where id = p_contrato_id for update;
  if not found then
    raise exception 'contrato % não encontrado', p_contrato_id using errcode = 'no_data_found';
  end if;
  -- E00-S46 F5: guarda de escopo por Cliente (ADR-1713).
  perform config.sso_exigir_cliente_no_escopo(v_contrato.cliente_id);
  if v_contrato.status <> 'rascunho' then
    raise exception 'só contrato em rascunho pode ser ativado (status atual: %)', v_contrato.status
      using errcode = 'check_violation';
  end if;
  if v_contrato.vigencia_fim is not null and v_contrato.vigencia_fim < current_date then
    raise exception 'vigência encerrada em % — não pode ativar', v_contrato.vigencia_fim
      using errcode = '23514';
  end if;
  -- Edge case da spec: valor zero é recusado — mas só pra quem DEVERIA ter valor. 'avulso' nunca
  -- gera plano de faturamento (é o outro caminho que a spec menciona), então passa sem valor.
  if v_contrato.tipo <> 'avulso'
     and (v_contrato.valor_mensal_centavos is null or v_contrato.valor_mensal_centavos <= 0) then
    raise exception 'valor mensal precisa ser maior que zero pra ativar contrato do tipo %', v_contrato.tipo
      using errcode = '23514';
  end if;

  -- Bloqueio e revalidação da proposta após autorização; não seleciona custos.
  perform 1 from comercial.propostas p where p.id = v_contrato.proposta_id
    and p.status = 'aceita' and p.deleted_at is null for share;
  if not found then raise exception 'proposta_ou_oportunidade_indisponivel' using errcode = '23514'; end if;
  if config.sso_e03_s07_modulo_atual('comercial', true) is not true then
    raise exception 'permissao_atual_negada' using errcode = '42501';
  end if;

  -- Bloqueia a oportunidade antes de gerar plano; ausência nunca produz contrato ativo.
  select p.oportunidade_id into v_oportunidade_id from comercial.propostas_sem_custos p
    where p.id = v_contrato.proposta_id and p.status = 'aceita';
  if v_oportunidade_id is null then
    raise exception 'proposta_ou_oportunidade_indisponivel' using errcode = '23514';
  end if;
  select e.tipo into v_etapa_atual_tipo from comercial.oportunidades o
    join comercial.etapas_funil e on e.id = o.etapa_id
    where o.id = v_oportunidade_id and o.cliente_id = v_contrato.cliente_id and o.deleted_at is null for update of o;
  if not found then raise exception 'oportunidade_indisponivel' using errcode = '23514'; end if;
  -- Ordem: linhas de negócio primeiro; tentativa compartilhada não aguarda autorização.
  if not pg_catalog.pg_try_advisory_xact_lock_shared(pg_catalog.hashtextextended('sso-autorizacao-confirmacao-visita', 0)) then
    raise exception 'autorizacao_em_alteracao' using errcode = '55P03';
  end if;
  if config.sso_e03_s07_modulo_atual('comercial', true) is not true then
    raise exception 'permissao_atual_negada' using errcode = '42501';
  end if;
  if v_etapa_atual_tipo is distinct from 'ganha' then
    select id into v_etapa_ganha from comercial.etapas_funil
      where tipo = 'ganha' and ativo = true order by ordem limit 1;
    if v_etapa_ganha is null then raise exception 'etapa_ganha_indisponivel' using errcode = '23514'; end if;
  end if;

  -- AC-4/AC-5: só tipo residente/volante gera plano de faturamento recorrente.
  if v_contrato.tipo <> 'avulso' then
    select * into v_plano from financeiro.sso_e03_s07_criar_plano_interno(v_contrato.id);
  end if;

  if config.sso_e03_s07_modulo_atual('comercial', true) is not true then
    raise exception 'permissao_atual_negada' using errcode = '42501';
  end if;
  update comercial.contratos
     set status = 'ativo',
         financeiro_contrato_id = v_plano.id, -- null quando avulso, de propósito
         updated_at = now(),
         updated_by = auth.uid()
   where id = p_contrato_id
   returning * into v_contrato;

  if v_etapa_atual_tipo is distinct from 'ganha' then
    update comercial.oportunidades set etapa_id = v_etapa_ganha where id = v_oportunidade_id;
    if not found then raise exception 'oportunidade_indisponivel' using errcode = '23514'; end if;
  end if;

  return v_contrato;
end;
$function$;

CREATE OR REPLACE FUNCTION financeiro.fn_criar_plano_faturamento(p_cliente_id uuid, p_descricao text, p_valor_mensal_centavos integer, p_dia_vencimento integer, p_inicio date, p_fim date, p_comercial_contrato_id uuid)
 RETURNS financeiro.contratos
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_contrato financeiro.contratos%rowtype;
begin
  if coalesce(
    (auth.jwt() ->> 'user_role') = 'superadmin'
    or (auth.jwt() -> 'user_modulos' ->> 'comercial') = 'escrita'
    or (auth.jwt() -> 'user_modulos' ->> 'financeiro') = 'escrita',
    false
  ) is not true then
    raise exception 'permission denied for function fn_criar_plano_faturamento' using errcode = '42501';
  end if;

  if not coalesce(
    (auth.jwt()->>'user_role' = 'superadmin' and config.sso_e03_s07_modulo_atual('financeiro', true))
    or (auth.jwt()->'user_modulos'->>'financeiro' = 'escrita' and config.sso_e03_s07_modulo_atual('financeiro', true)), false) then
    raise exception 'permissao_atual_negada' using errcode = '42501';
  end if;

  if p_comercial_contrato_id is not null then raise exception 'vinculo_comercial_requer_mediacao' using errcode='42501'; end if;
  -- E00-S46 F5: guarda de escopo por Cliente (ADR-1713).
  -- Só com Cliente informado: nulo já não devolve linha (consulta) ou falha no NOT NULL (comando),
  -- e assim o comportamento com o gate desligado fica idêntico.
  if p_cliente_id is not null then
    perform config.sso_exigir_cliente_no_escopo(p_cliente_id);
  end if;

  insert into financeiro.contratos
    (cliente_id, descricao, valor_mensal_centavos, dia_vencimento, inicio, fim,
     comercial_contrato_id, created_by)
  values
    (p_cliente_id, p_descricao, p_valor_mensal_centavos, p_dia_vencimento, p_inicio, p_fim,
     p_comercial_contrato_id, auth.uid())
  returning * into v_contrato;

  return v_contrato;
end;
$function$;

CREATE OR REPLACE FUNCTION pcm.fn_criar_assessment_pre_venda(p_cliente_id uuid, p_titulo text DEFAULT NULL::text)
 RETURNS pcm.inspecoes
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pcm', 'pg_temp'
AS $function$
declare
  v_inspecao pcm.inspecoes%rowtype;
begin
  -- `security definer`, não invoker: a policy de INSERT de pcm.inspecoes exige pcm:escrita, e um
  -- usuário só-Comercial (comercial:escrita, sem pcm) passaria na guarda abaixo mas seria negado
  -- pela RLS na hora do insert se a função rodasse como invoker. A guarda AQUI é a autoridade real.
  if coalesce(
    (auth.jwt() ->> 'user_role') = 'superadmin'
    or (auth.jwt() -> 'user_modulos' ->> 'comercial') = 'escrita'
    or (auth.jwt() -> 'user_modulos' ->> 'pcm') = 'escrita',
    false
  ) is not true then
    raise exception 'permission denied for function fn_criar_assessment_pre_venda' using errcode = '42501';
  end if;
  -- E00-S46 F5: guarda de escopo por Cliente (ADR-1713).
  -- Só com Cliente informado: nulo já não devolve linha (consulta) ou falha no NOT NULL (comando),
  -- e assim o comportamento com o gate desligado fica idêntico.
  if p_cliente_id is not null then
    perform config.sso_exigir_cliente_no_escopo(p_cliente_id);
  end if;

  insert into pcm.inspecoes (client_id, titulo, data_inspecao, e_assessment, motivo_assessment, created_by)
  values (
    p_cliente_id,
    coalesce(p_titulo, 'Levantamento de pré-venda'),
    current_date,
    true,
    'pre_venda',
    auth.uid()
  )
  returning * into v_inspecao;

  return v_inspecao;
end;
$function$;

CREATE OR REPLACE FUNCTION pcm.fn_listar_assessments_conta(p_cliente_id uuid)
 RETURNS TABLE(id uuid, titulo text, data_inspecao date, status text, motivo_assessment text, total_itens integer, itens_conformes integer, itens_nao_conformes integer, itens_atencao integer, created_at timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pcm', 'pg_temp'
AS $function$
begin
  if coalesce(
    (auth.jwt() ->> 'user_role') = 'superadmin'
    or (auth.jwt() -> 'user_modulos' ->> 'comercial') in ('leitura', 'escrita')
    or (auth.jwt() -> 'user_modulos' ->> 'pcm') in ('leitura', 'escrita'),
    false
  ) is not true then
    raise exception 'permission denied for function fn_listar_assessments_conta' using errcode = '42501';
  end if;
  -- E00-S46 F5: guarda de escopo por Cliente (ADR-1713).
  -- Só com Cliente informado: nulo já não devolve linha (consulta) ou falha no NOT NULL (comando),
  -- e assim o comportamento com o gate desligado fica idêntico.
  if p_cliente_id is not null then
    perform config.sso_exigir_cliente_no_escopo(p_cliente_id);
  end if;

  return query
  select i.id, i.titulo, i.data_inspecao, i.status, i.motivo_assessment,
         i.total_itens, i.itens_conformes, i.itens_nao_conformes, i.itens_atencao, i.created_at
    from pcm.inspecoes i
   where i.client_id = p_cliente_id
     and i.e_assessment = true
   order by i.created_at desc;
end;
$function$;

CREATE OR REPLACE FUNCTION pcm.fn_listar_itens_assessment(p_inspecao_id uuid, p_cliente_id uuid)
 RETURNS TABLE(id uuid, sistema text, localizacao text, descricao text, resultado text, severidade text, recomendacao text, categoria text, elemento text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pcm', 'pg_temp'
AS $function$
begin
  if coalesce(
    (auth.jwt() ->> 'user_role') = 'superadmin'
    or (auth.jwt() -> 'user_modulos' ->> 'comercial') in ('leitura', 'escrita')
    or (auth.jwt() -> 'user_modulos' ->> 'pcm') in ('leitura', 'escrita'),
    false
  ) is not true then
    raise exception 'permission denied for function fn_listar_itens_assessment' using errcode = '42501';
  end if;
  -- E00-S46 F5: guarda de escopo por Cliente (ADR-1713).
  -- Só com Cliente informado: nulo já não devolve linha (consulta) ou falha no NOT NULL (comando),
  -- e assim o comportamento com o gate desligado fica idêntico.
  if p_cliente_id is not null then
    perform config.sso_exigir_cliente_no_escopo(p_cliente_id);
  end if;

  if not exists (
    select 1 from pcm.inspecoes i
     where i.id = p_inspecao_id
       and i.client_id = p_cliente_id
       and i.e_assessment = true
  ) then
    raise exception 'assessment % nao encontrado para a conta informada', p_inspecao_id
      using errcode = 'P0002';
  end if;

  return query
  select ii.id, ii.sistema, ii.localizacao, ii.descricao, ii.resultado, ii.severidade,
         ii.recomendacao, ii.categoria, ii.elemento
    from pcm.inspecao_itens ii
   where ii.inspecao_id = p_inspecao_id
   order by ii.created_at;
end;
$function$;

-- ---------------------------------------------------------------------------------------------
-- 4. RPCs achadas pelo lint ampliado (revisão do #214: MÉDIO-1, MÉDIO-2 e MÉDIO-3)
--    comercial.fn_encerrar_contrato, financeiro.fn_encerrar_plano_faturamento,
--    financeiro.sso_comprovante_autorizado, pcm.materializar_ocorrencias_preventivas,
--    pcm.fn_recalcular_totais_inspecao (não checava nem módulo), marketing.fn_vincular_oportunidade.
-- ---------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION comercial.fn_encerrar_contrato(p_contrato_id uuid, p_motivo text, p_data date DEFAULT CURRENT_DATE)
 RETURNS comercial.contratos
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_contrato comercial.contratos%rowtype;
begin
  perform comercial._fn_guarda_comercial_escrita();
  if config.sso_e03_s07_modulo_atual('comercial', true) is not true then
    raise exception 'permissao_atual_negada' using errcode = '42501';
  end if;

  if nullif(btrim(p_motivo), '') is null then
    raise exception 'motivo é obrigatório para encerrar contrato' using errcode = '23514';
  end if;

  select * into v_contrato from comercial.contratos where id = p_contrato_id for update;
  if not found then
    raise exception 'contrato % não encontrado', p_contrato_id using errcode = 'no_data_found';
  end if;
  -- E00-S46 F5 (revisão do #214): guarda de escopo por Cliente.
  perform config.sso_exigir_cliente_no_escopo(v_contrato.cliente_id);
  if v_contrato.status not in ('ativo', 'suspenso') then
    raise exception 'só contrato ativo ou suspenso pode ser encerrado (status atual: %)', v_contrato.status
      using errcode = 'check_violation';
  end if;

  if v_contrato.financeiro_contrato_id is not null then
    perform financeiro.sso_e03_s07_encerrar_plano_interno(v_contrato.id, p_data);
  end if;

  update comercial.contratos
     set status = 'encerrado', encerrado_em = p_data, encerrado_motivo = p_motivo,
         updated_at = now(), updated_by = auth.uid()
   where id = p_contrato_id
   returning * into v_contrato;

  return v_contrato;
end;
$function$;

CREATE OR REPLACE FUNCTION financeiro.fn_encerrar_plano_faturamento(p_financeiro_contrato_id uuid, p_fim date)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_cliente uuid;
begin
  if coalesce(
    (auth.jwt() ->> 'user_role') = 'superadmin'
    or (auth.jwt() -> 'user_modulos' ->> 'comercial') = 'escrita'
    or (auth.jwt() -> 'user_modulos' ->> 'financeiro') = 'escrita',
    false
  ) is not true then
    raise exception 'permission denied for function fn_encerrar_plano_faturamento' using errcode = '42501';
  end if;

  if not coalesce(
    (auth.jwt()->>'user_role' = 'superadmin' and config.sso_e03_s07_modulo_atual('financeiro', true))
    or (auth.jwt()->'user_modulos'->>'financeiro' = 'escrita' and config.sso_e03_s07_modulo_atual('financeiro', true)), false) then
    raise exception 'permissao_atual_negada' using errcode = '42501';
  end if;

  -- E00-S46 F5 (revisão do #214): guarda de escopo por Cliente.
  -- Resolve e trava o Cliente do plano antes do update.
  select c.cliente_id into v_cliente from financeiro.contratos c
   where c.id = p_financeiro_contrato_id and c.comercial_contrato_id is null for update;
  if not found then raise exception 'plano_indisponivel_ou_vinculado' using errcode='42501'; end if;
  perform config.sso_exigir_cliente_no_escopo(v_cliente);

  update financeiro.contratos
     set status = 'encerrado', fim = p_fim, updated_at = now(), updated_by = auth.uid()
   where id = p_financeiro_contrato_id and comercial_contrato_id is null;
  if not found then raise exception 'plano_indisponivel_ou_vinculado' using errcode='42501'; end if;
end;
$function$;

CREATE OR REPLACE FUNCTION financeiro.sso_comprovante_autorizado(p_lancamento_id uuid)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_caminho text; v_cliente uuid;
begin
  if p_lancamento_id is null or not config.s184_acesso_interno_atual('financeiro') then
    raise exception 'comprovante_nao_encontrado_ou_sem_acesso' using errcode = '42501';
  end if;
  select l.comprovante_path, l.cliente_id into v_caminho, v_cliente from financeiro.lancamentos l
    where l.id = p_lancamento_id and nullif(pg_catalog.btrim(l.comprovante_path), '') is not null
      and exists (select 1 from storage.objects o where o.bucket_id = 'financeiro-comprovantes' and o.name = l.comprovante_path);
  if not found then raise exception 'comprovante_nao_encontrado_ou_sem_acesso' using errcode = '42501'; end if;
  -- E00-S46 F5 (revisão do #214): guarda de escopo por Cliente.
  -- Lançamento sem Cliente fica só na regra de módulo. Fora do escopo: mesma mensagem de
  -- "não encontrado", para não virar oráculo de existência.
  if v_cliente is not null and not (config.sso_escopo_cliente_global()
                                    or v_cliente = any (config.sso_clientes_no_escopo())) then
    raise exception 'comprovante_nao_encontrado_ou_sem_acesso' using errcode = '42501';
  end if;
  return v_caminho;
end;
$function$;

CREATE OR REPLACE FUNCTION pcm.materializar_ocorrencias_preventivas(p_plano_id uuid, p_ate date)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pcm', 'public'
AS $function$
declare
  v_plano pcm.planos_preventivos%rowtype;
  v_indice integer;
  v_max_indice integer;
  v_data date;
  v_total integer := 0;
  v_mes_base date;
  v_ultimo_dia integer;
begin
  if coalesce(auth.jwt() ->> 'user_role', '') <> 'superadmin'
     and coalesce(auth.jwt() -> 'user_modulos' ->> 'pcm', '') <> 'escrita'
     and coalesce(auth.role(), '') <> 'service_role' then
    raise exception 'Sem permissão PCM de escrita' using errcode = '42501';
  end if;
  if p_ate is null or p_ate > current_date + interval '2 years' then
    raise exception 'Janela de materialização inválida';
  end if;
  select * into v_plano from pcm.planos_preventivos where id = p_plano_id for update;
  if not found then raise exception 'Plano não encontrado'; end if;
  -- E00-S46 F5 (revisão do #214): guarda de escopo por Cliente.
  perform config.sso_exigir_cliente_no_escopo(v_plano.cliente_id);
  if v_plano.estado <> 'ativo' or p_ate < v_plano.primeira_data then return 0; end if;

  if v_plano.intervalo_unidade = 'semanas' then
    v_max_indice := (p_ate - v_plano.primeira_data) / (7 * v_plano.intervalo_n);
  else
    v_max_indice := (
      (extract(year from p_ate)::integer - extract(year from v_plano.primeira_data)::integer) * 12
      + extract(month from p_ate)::integer - extract(month from v_plano.primeira_data)::integer
    ) / v_plano.intervalo_n;
  end if;

  for v_indice in 0..v_max_indice loop
    if v_plano.intervalo_unidade = 'semanas' then
      v_data := v_plano.primeira_data + 7 * v_plano.intervalo_n * v_indice;
    else
      v_mes_base := date_trunc('month', v_plano.primeira_data)::date
        + make_interval(months => v_plano.intervalo_n * v_indice);
      v_ultimo_dia := extract(day from (
        v_mes_base + interval '1 month' - interval '1 day'
      ))::integer;
      v_data := v_mes_base + (
        least(extract(day from v_plano.primeira_data)::integer, v_ultimo_dia) - 1
      );
    end if;
    if v_data <= p_ate and not pcm.sso_indice_legado_reservado_sso(p_plano_id,v_indice) then
      insert into pcm.ocorrencias_preventivas(plano_id, indice, vencimento, chave_externa)
      values (p_plano_id, v_indice, v_data, 'PREV-' || p_plano_id || '-' || v_indice)
      on conflict (plano_id, indice) do nothing;
      if found then v_total := v_total + 1; end if;
    end if;
  end loop;
  return v_total;
end;
$function$;

CREATE OR REPLACE FUNCTION pcm.fn_recalcular_totais_inspecao(p_inspecao_id uuid)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'pcm', 'public'
AS $function$
  -- E00-S46 F5 (revisão do #214): só recalcula inspeção de Cliente no escopo (só se ela existir).
  select config.sso_exigir_cliente_no_escopo(i.client_id) from pcm.inspecoes i where i.id = p_inspecao_id;
  update pcm.inspecoes i
  set
    total_itens = coalesce(t.total, 0),
    itens_conformes = coalesce(t.conformes, 0),
    itens_nao_conformes = coalesce(t.nao_conformes, 0),
    itens_atencao = coalesce(t.atencao, 0),
    updated_at = now()
  from (
    select
      count(*)::int as total,
      count(*) filter (where resultado = 'conforme')::int as conformes,
      count(*) filter (where resultado = 'nao_conforme')::int as nao_conformes,
      count(*) filter (where resultado = 'atencao')::int as atencao
    from pcm.inspecao_itens
    where inspecao_id = p_inspecao_id
  ) t
  where i.id = p_inspecao_id;
$function$;

CREATE OR REPLACE FUNCTION marketing.fn_vincular_oportunidade(p_entrada_id uuid, p_oportunidade_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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

  if not exists (select 1 from comercial.oportunidades where id = p_oportunidade_id) then
    raise exception 'oportunidade_inexistente' using errcode = '22023';
  end if;
  -- E00-S46 F5 (revisão do #214): guarda de escopo por Cliente.
  -- A oportunidade é dado do Comercial (escopado): só vincula a oportunidade de Cliente no escopo.
  perform config.sso_exigir_cliente_no_escopo((select o.cliente_id from comercial.oportunidades o where o.id = p_oportunidade_id));

  -- O `unique` de `oportunidade_id` é quem garante AC-15: a segunda tentativa levanta 23505.
  update marketing.entradas_anuncio
     set oportunidade_id = p_oportunidade_id
   where id = p_entrada_id;
  if not found then
    raise exception 'entrada_inexistente' using errcode = '22023';
  end if;
end;
$function$;
