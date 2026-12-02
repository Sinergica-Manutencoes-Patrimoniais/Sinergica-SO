-- E00-S45 / ADR-1718: reteste do caderno. Qualifica as referências apontadas
-- pelo plpgsql_check e preserva as assinaturas, os gates, as travas e as ACLs vigentes.
-- As cinco novas ACLs são aplicadas no mesmo statement das guardas de Cliente.
do $migration$
begin
CREATE OR REPLACE FUNCTION comercial.sso_portal_propostas_os_mediada(p_ator_id uuid, p_cliente_id uuid, p_os_id uuid, p_apos uuid)
 RETURNS TABLE(id uuid, ordem_servico_id uuid, status text, versao integer, valido_ate date, payload jsonb)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if pg_catalog.current_setting('transaction_isolation') <> 'read committed' then raise exception 'isolamento_nao_suportado' using errcode='25001'; end if;
  if auth.uid() is null or auth.uid() is distinct from p_ator_id or p_cliente_id is null or p_os_id is null then raise exception 'sem_acesso' using errcode='42501'; end if;
  if not pg_catalog.pg_try_advisory_xact_lock_shared(pg_catalog.hashtextextended('sso-autorizacao-confirmacao-visita',0)) then raise exception 'autorizacao_em_alteracao' using errcode='55P03'; end if;
  perform 1 from comercial.sso_exportacao_operacional_gate g where g.id and g.habilitado for share;
  if not found then raise exception 'sem_acesso' using errcode='42501'; end if;
  perform 1 from config.usuario_cliente uc join config.usuarios u on u.user_id=uc.user_id
    where uc.user_id=p_ator_id and uc.cliente_id=p_cliente_id and u.ativo and u.papel='cliente-sindico' for share of uc,u;
  if not found then raise exception 'sem_acesso' using errcode='42501'; end if;
  perform 1 from pcm.ordens_servico where pcm.ordens_servico.id=p_os_id and client_id=p_cliente_id and deleted_at is null for share;
  if not found then raise exception 'sem_acesso' using errcode='42501'; end if;
  return query select * from comercial.sso_portal_propostas_os(p_cliente_id,p_os_id,p_apos);
end; $function$;

CREATE OR REPLACE FUNCTION financeiro.sso_consultar_lancamentos_faturavel(p_cliente_id uuid, p_item_id uuid, p_apos uuid DEFAULT NULL::uuid)
 RETURNS TABLE(id uuid, descricao text, valor_centavos integer, competencia date, vencimento date)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not coalesce((select g.habilitado from financeiro.sso_leituras_faturaveis_gate g where g.id), false) then
    raise exception 'indisponivel' using errcode = '55000';
  end if;
  if auth.uid() is null or p_cliente_id is null or p_item_id is null
    or config.sso_autorizar_acao('faturavel.efetivar', p_cliente_id) is distinct from true
    or not exists (select 1 from financeiro.itens_faturaveis i where i.id = p_item_id and i.cliente_id = p_cliente_id) then
    raise exception 'item_nao_encontrado_ou_sem_acesso' using errcode = '42501';
  end if;
  return query select l.id, l.descricao, l.valor_centavos, l.competencia, l.vencimento
    from financeiro.sso_lancamentos_para_faturavel(p_item_id, p_apos) l;
end $function$;

CREATE OR REPLACE FUNCTION financeiro.sso_listar_reconciliacoes_mediado(p_cliente_id uuid, p_servico_id uuid, p_material_id uuid, p_antes integer, p_limite integer)
 RETURNS TABLE(id uuid, revisao integer, decisao text, motivo text, ator_id uuid, criado_em timestamp with time zone)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if current_setting('transaction_isolation') <> 'read committed' then raise exception 'isolamento_nao_suportado' using errcode='25001'; end if;
 if not pg_catalog.pg_try_advisory_xact_lock_shared(pg_catalog.hashtextextended('sso-autorizacao-confirmacao-visita',0)) then raise exception 'autorizacao_em_alteracao' using errcode='55P03'; end if;
 perform 1 from financeiro.sso_leitura_fato_servico_gate g where g.id and g.habilitado for share;
 if not found then raise exception 'consulta_desabilitada' using errcode='55000'; end if;
 if auth.uid() is null or p_cliente_id is null or p_servico_id is null or p_material_id is null
   or config.sso_autorizar_acao('faturavel.efetivar',p_cliente_id) is distinct from true
   or config.sso_autorizar_acao('execucao.validar',p_cliente_id) is distinct from true then raise exception 'sem_acesso' using errcode='42501'; end if;
 return query select x.* from financeiro.sso_listar_reconciliacoes_servico_material(p_cliente_id,p_servico_id,p_material_id,p_antes,p_limite) x;
end; $function$;

CREATE OR REPLACE FUNCTION financeiro.sso_listar_reconciliacoes_servico_material(p_cliente_id uuid, p_servico_id uuid, p_material_id uuid, p_antes integer, p_limite integer)
 RETURNS TABLE(id uuid, revisao integer, decisao text, motivo text, ator_id uuid, criado_em timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if not coalesce((select g.habilitado from financeiro.sso_reconciliacao_servico_material_gate g where g.id),false) then raise exception 'indisponivel' using errcode='55000'; end if;
 if auth.uid() is null or config.sso_autorizar_acao('faturavel.efetivar',p_cliente_id) is distinct from true or config.sso_autorizar_acao('execucao.validar',p_cliente_id) is distinct from true then raise exception 'sem_acesso' using errcode='42501'; end if;
 if p_limite is null or p_limite not between 1 and 100 or (p_antes is not null and p_antes<1) then raise exception 'paginacao_invalida' using errcode='22023'; end if;
 if not exists(select 1 from financeiro.sso_servicos_extra_declarados s join financeiro.sso_material_declaracoes m on m.cliente_id=s.cliente_id and m.os_id=s.os_id where s.id=p_servico_id and m.id=p_material_id and s.cliente_id=p_cliente_id) then raise exception 'referencia_indisponivel' using errcode='42501'; end if;
 return query select r.id,r.revisao,r.decisao,r.motivo,r.ator_id,r.criado_em from financeiro.sso_reconciliacoes_servico_material r where r.cliente_id=p_cliente_id and r.servico_id=p_servico_id and r.material_id=p_material_id and (p_antes is null or r.revisao<p_antes) order by r.revisao desc limit p_limite;
end $function$;

CREATE OR REPLACE FUNCTION financeiro.sso_materiais_os_reconciliacao_mediado(p_cliente_id uuid, p_os_id uuid, p_apos uuid)
 RETURNS TABLE(id uuid, os_id uuid, descricao text, estado text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if current_setting('transaction_isolation') <> 'read committed' then raise exception 'isolamento_nao_suportado' using errcode='25001'; end if;
 if not pg_catalog.pg_try_advisory_xact_lock_shared(pg_catalog.hashtextextended('sso-autorizacao-confirmacao-visita',0)) then raise exception 'autorizacao_em_alteracao' using errcode='55P03'; end if;
 perform 1 from financeiro.sso_leitura_fato_servico_gate g where g.id and g.habilitado for share;
 if not found then raise exception 'consulta_desabilitada' using errcode='55000'; end if;
 perform 1 from financeiro.sso_material_declaracao_gate g where g.id and g.habilitado for share;
 if not found then raise exception 'consulta_desabilitada' using errcode='55000'; end if;
 if auth.uid() is null or p_cliente_id is null or p_os_id is null
   or config.sso_autorizar_acao('faturavel.efetivar',p_cliente_id) is distinct from true
   or config.sso_autorizar_acao('execucao.validar',p_cliente_id) is distinct from true
   or not exists(select 1 from pcm.ordens_servico o where o.id=p_os_id and o.client_id=p_cliente_id and o.deleted_at is null) then raise exception 'sem_acesso' using errcode='42501'; end if;
 return query select d.id,d.os_id,d.descricao,d.estado from financeiro.sso_material_declaracoes d
   where d.cliente_id=p_cliente_id and d.os_id=p_os_id and (p_apos is null or d.id>p_apos) order by d.id limit 20;
end; $function$;

CREATE OR REPLACE FUNCTION pcm.sso_buscar_ativos_resultados(p_ator_id uuid, p_cliente_id uuid, p_tipo text, p_busca text, p_apos uuid, p_limite integer)
 RETURNS TABLE(id uuid, nome text, ativo boolean)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_busca text:=pg_catalog.lower(pg_catalog.btrim(p_busca));
begin
  if pg_catalog.current_setting('transaction_isolation')<>'read committed' then raise exception 'isolamento_nao_suportado' using errcode='25001'; end if;
  if auth.uid() is null or auth.uid() is distinct from p_ator_id or p_cliente_id is null or p_tipo is null
    or p_tipo not in ('sistema','componente','grupo') or p_busca is null or pg_catalog.length(v_busca) not between 2 and 120
    or p_limite is null or p_limite not between 1 and 50 then raise exception 'parametros_invalidos' using errcode='22023'; end if;
  if not pg_catalog.pg_try_advisory_xact_lock_shared(pg_catalog.hashtextextended('sso-autorizacao-confirmacao-visita',0)) then raise exception 'autorizacao_em_alteracao' using errcode='55P03'; end if;
  perform 1 from pcm.sso_resultados_ativo_gate g where g.id and g.habilitado for share;
  if not found then raise exception 'resultados_desabilitados' using errcode='55000'; end if;
  perform 1 from pcm.sso_busca_ativos_resultados_gate g where g.id and g.habilitado for share;
  if not found then raise exception 'busca_desabilitada' using errcode='55000'; end if;
  if config.sso_autorizar_acao('execucao.validar',p_cliente_id) is distinct from true or config.sso_autorizar_acao('cadastro.ler',p_cliente_id) is distinct from true then raise exception 'sem_acesso' using errcode='42501'; end if;
  if p_tipo='sistema' then
    return query select s.id,s.nome,s.ativo from pcm.sistemas s where s.cliente_id=p_cliente_id and s.deleted_at is null and (p_apos is null or s.id>p_apos) and position(v_busca in pg_catalog.lower(s.nome))>0 order by s.id limit p_limite;
  elsif p_tipo='componente' then
    return query select e.id,e.nome,e.ativo from pcm.equipamentos e where e.client_id=p_cliente_id and e.deleted_at is null and (p_apos is null or e.id>p_apos) and position(v_busca in pg_catalog.lower(e.nome))>0 order by e.id limit p_limite;
  else
    return query select g.id,g.nome,g.ativo from pcm.grupos_quantitativos g where g.cliente_id=p_cliente_id and g.deleted_at is null and (p_apos is null or g.id>p_apos) and position(v_busca in pg_catalog.lower(g.nome))>0 order by g.id limit p_limite;
  end if;
end; $function$;

CREATE OR REPLACE FUNCTION pcm.sso_chamados_para_backlog(p_cliente_id uuid, p_apos uuid, p_limite integer)
 RETURNS TABLE(id uuid, numero text, titulo text, revisao bigint)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if p_cliente_id is null or p_limite is null or p_limite not between 1 and 100 then raise exception 'parametros_invalidos' using errcode='22023'; end if;
  if not config.sso_cliente_no_escopo(p_cliente_id) or config.sso_autorizar_acao('execucao.validar',p_cliente_id) is not true or config.sso_autorizar_acao('chamado.escopo.gerir',p_cliente_id) is not true then raise exception 'sem_acesso' using errcode='42501'; end if;
  return query select c.id,c.numero,c.titulo,c.sso_revisao from pcm.chamados c where c.cliente_id=p_cliente_id and c.deleted_at is null and c.status in ('aberto','convertido_os') and (p_apos is null or c.id>p_apos) order by c.id limit p_limite;
end;
$function$;

CREATE OR REPLACE FUNCTION pcm.sso_consultar_composicao_backlog(p_cliente_id uuid, p_composicao_id uuid)
 RETURNS TABLE(id uuid, alvo_tipo text, alvo_id uuid, revisao integer, gravidade smallint, urgencia smallint, tendencia smallint, dor_cliente smallint, score numeric, total bigint, criado_em timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if not coalesce((select g.habilitado from pcm.sso_divisao_backlog_gate g where g.id),false) or not coalesce((select g.habilitado from pcm.sso_ranking_consistente_gate g where g.id),false) then raise exception 'consulta_bloqueada' using errcode='55000'; end if;
 if auth.uid() is null or p_cliente_id is null or p_composicao_id is null or config.sso_autorizar_acao('execucao.validar',p_cliente_id) is distinct from true then raise exception 'sem_acesso' using errcode='42501'; end if;
 return query select c.id,c.alvo_tipo,c.alvo_id,c.revisao,c.gravidade,c.urgencia,c.tendencia,c.dor_cliente,
 case when cfg.id is null or c.gravidade is null or c.urgencia is null or c.tendencia is null or c.dor_cliente is null or cfg.peso_gravidade is null or cfg.peso_urgencia is null or cfg.peso_tendencia is null or cfg.peso_dor_cliente is null or cfg.peso_gravidade+cfg.peso_urgencia+cfg.peso_tendencia+cfg.peso_dor_cliente<>100 then null::numeric
 else (cfg.peso_gravidade*c.gravidade+cfg.peso_urgencia*c.urgencia+cfg.peso_tendencia*c.tendencia+cfg.peso_dor_cliente*c.dor_cliente)::numeric/100 end,
 (select count(*) from pcm.sso_backlog_pendencias b where b.composicao_id=c.id),c.criado_em
 from pcm.sso_backlog_composicoes c left join config.priorizacao_gutd cfg on cfg.id=1 where c.id=p_composicao_id and c.cliente_id=p_cliente_id;
end; $function$;

CREATE OR REPLACE FUNCTION pcm.sso_consultar_retirada_composicao(p_composicao_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_c pcm.sso_backlog_composicoes%rowtype;v_total bigint;
begin
  if not coalesce((select habilitado from pcm.sso_retirar_pendencia_composicao_gate where id),false) then raise exception 'retirada_desabilitada' using errcode='55000'; end if;
  if auth.uid() is null or p_composicao_id is null then raise exception 'parametros_invalidos' using errcode='22023'; end if;
  select * into v_c from pcm.sso_backlog_composicoes where id=p_composicao_id;
  if not found or not config.sso_cliente_no_escopo(v_c.cliente_id) or config.sso_autorizar_acao('execucao.validar',v_c.cliente_id) is not true or config.sso_autorizar_acao('chamado.escopo.gerir',v_c.cliente_id) is not true then raise exception 'sem_acesso' using errcode='42501'; end if;
  select count(*) into v_total from pcm.sso_backlog_pendencias where composicao_id=p_composicao_id;
  return jsonb_build_object('composicaoId',p_composicao_id,'revision',v_c.revisao,'total',v_total);
end;
$function$;

CREATE OR REPLACE FUNCTION pcm.sso_consultar_suspensao_chamado(p_chamado_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_c pcm.chamados%rowtype;v_s pcm.sso_suspensoes_chamado%rowtype;
begin
  select * into v_c from pcm.chamados where id=p_chamado_id and deleted_at is null;
  if not found or not config.sso_cliente_no_escopo(v_c.cliente_id) or config.sso_autorizar_acao('chamado.escopo.gerir',v_c.cliente_id) is not true then raise exception 'sem_acesso' using errcode='42501'; end if;
  select * into v_s from pcm.sso_suspensoes_chamado where chamado_id=p_chamado_id and cliente_id=v_c.cliente_id;
  return jsonb_build_object('chamadoId',p_chamado_id,'chamadoRevision',v_c.sso_revisao,'revision',coalesce(v_s.revisao,0),'estado',v_s.estado);
end;
$function$;

CREATE OR REPLACE FUNCTION pcm.sso_continuacoes_para_parcela(p_cliente_id uuid, p_ciclo_id uuid, p_apos uuid, p_limite integer)
 RETURNS TABLE(proposta_id uuid, parcela_id uuid, os_id uuid, chamado_id uuid, chamado_revision bigint, descricao_restante text, minutos_restantes integer, situacao text, proposta_sha256 text, vinculo_declarado_atual boolean)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_ciclo pcm.sso_ciclos_backlog%rowtype;v_chamado pcm.chamados%rowtype;
begin
  if current_setting('transaction_isolation')<>'read committed' then raise exception 'isolamento_nao_suportado' using errcode='25001'; end if;
  if not pg_catalog.pg_try_advisory_xact_lock_shared(pg_catalog.hashtextextended('sso-autorizacao-confirmacao-visita',0)) then raise exception 'autorizacao_em_alteracao' using errcode='55P03'; end if;
  perform 1 from pcm.sso_continuacao_parcela_gate g where g.id and g.habilitado for share;
  if not found then raise exception 'vinculo_desabilitado' using errcode='55000'; end if;
  perform 1 from pcm.sso_ciclos_backlog_gate g where g.id and g.habilitado for share;
  if not found then raise exception 'ciclos_desabilitados' using errcode='55000'; end if;
  if auth.uid() is null or p_cliente_id is null or p_ciclo_id is null or p_limite is null or p_limite not between 1 and 50 then raise exception 'parametros_invalidos' using errcode='22023'; end if;
  if config.sso_autorizar_acao('execucao.validar',p_cliente_id) is distinct from true
    or config.sso_autorizar_acao('chamado.escopo.gerir',p_cliente_id) is distinct from true then raise exception 'sem_acesso' using errcode='42501'; end if;
  select * into v_ciclo from pcm.sso_ciclos_backlog c where c.id=p_ciclo_id and c.cliente_id=p_cliente_id;
  if not found then raise exception 'sem_acesso' using errcode='42501'; end if;
  select * into v_chamado from pcm.chamados where id=v_ciclo.chamado_id and cliente_id=p_cliente_id and deleted_at is null for share;
  if not found then raise exception 'sem_acesso' using errcode='42501'; end if;
  select * into v_ciclo from pcm.sso_ciclos_backlog c where c.id=p_ciclo_id and c.cliente_id=p_cliente_id and c.chamado_id=v_chamado.id for share;
  if v_ciclo.id is null or not exists(select 1 from pcm.chamado_escopo_parcelas p where p.id=v_ciclo.parcela_id and p.chamado_id=v_chamado.id) then raise exception 'ciclo_indisponivel' using errcode='23514'; end if;
  if config.sso_autorizar_acao('execucao.validar',p_cliente_id) is distinct from true
    or config.sso_autorizar_acao('chamado.escopo.gerir',p_cliente_id) is distinct from true then raise exception 'sem_acesso' using errcode='42501'; end if;
  return query select cp.id,v_ciclo.parcela_id,cp.os_anterior_id,v_chamado.id,v_chamado.sso_revisao,cp.descricao_restante,cp.minutos_restantes,
    cp.situacao,h.hash,exists(select 1 from pcm.sso_continuacao_parcela_vinculos vi where vi.cliente_id=p_cliente_id and vi.ciclo_id=p_ciclo_id and vi.parcela_id=v_ciclo.parcela_id and vi.proposta_id=cp.id and vi.proposta_sha256=h.hash)
  from pcm.chamado_continuacoes_propostas cp
  join lateral pcm.sso_parcelas_da_os_cadeia(p_cliente_id,v_chamado.id,cp.os_anterior_id) a on a.parcela_id=v_ciclo.parcela_id
  join pcm.ordens_servico o on o.id=cp.os_anterior_id and o.chamado_id=v_chamado.id and o.client_id=p_cliente_id and o.deleted_at is null
  cross join lateral (select encode(sha256(convert_to(to_jsonb(cp)::text,'UTF8')),'hex') as hash) h
  where cp.chamado_id=v_chamado.id and (select count(*) from pcm.sso_parcelas_da_os_cadeia(p_cliente_id,v_chamado.id,cp.os_anterior_id))=1 and (p_apos is null or cp.id>p_apos) order by cp.id limit p_limite;
end; $function$;

CREATE OR REPLACE FUNCTION pcm.sso_detalhar_retorno_parcial(p_ator_id uuid, p_cliente_id uuid, p_retorno_id uuid)
 RETURNS TABLE(id uuid, ciclo_id uuid, pendencia_id uuid, composicao_id uuid, chamado_id uuid, parcela_id uuid, os_id uuid, proposta_id uuid, descricao_restante text, minutos_restantes integer, estado text, revisao integer, criado_em timestamp with time zone)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if current_setting('transaction_isolation')<>'read committed' then raise exception 'isolamento_nao_suportado' using errcode='25001'; end if;
 if auth.uid() is null or auth.uid() is distinct from p_ator_id or p_cliente_id is null or p_retorno_id is null then raise exception 'parametros_invalidos' using errcode='22023'; end if;
 if not pg_catalog.pg_try_advisory_xact_lock_shared(pg_catalog.hashtextextended('sso-autorizacao-confirmacao-visita',0)) then raise exception 'autorizacao_em_alteracao' using errcode='55P03'; end if;
 perform 1 from pcm.sso_retorno_parcial_gate g where g.id and g.habilitado for share;
 if not found then raise exception 'retorno_parcial_desabilitado' using errcode='55000'; end if;
 perform 1 from pcm.sso_ciclos_backlog_gate g where g.id and g.habilitado for share;
 if not found then raise exception 'ciclos_desabilitados' using errcode='55000'; end if;
 if config.sso_autorizar_acao('execucao.validar',p_cliente_id) is distinct from true or config.sso_autorizar_acao('chamado.escopo.gerir',p_cliente_id) is distinct from true then raise exception 'sem_acesso' using errcode='42501'; end if;
 return query select r.id,r.ciclo_id,r.pendencia_id,c.composicao_id,r.chamado_id,r.parcela_id,r.os_id,r.proposta_id,
  r.descricao_restante,r.minutos_restantes,r.estado,r.revisao,r.criado_em
  from pcm.sso_retornos_parciais r join pcm.sso_ciclos_backlog c on c.id=r.ciclo_id and c.cliente_id=r.cliente_id
   and c.pendencia_id=r.pendencia_id and c.chamado_id=r.chamado_id and c.parcela_id=r.parcela_id
  where r.id=p_retorno_id and r.cliente_id=p_cliente_id;
end; $function$;

CREATE OR REPLACE FUNCTION pcm.sso_historico_composicao_vazia_vinculada(p_composicao_id uuid, p_apos uuid, p_limite integer)
 RETURNS TABLE(id uuid, pendencia_id uuid, revisao_origem integer, revisao_composicao integer, motivo text, ator_id uuid, criado_em timestamp with time zone, decisao_excepcional boolean)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_cliente uuid;
begin
 if not coalesce((select g.habilitado from pcm.sso_diagnostico_composicao_vazia_gate g where g.id),false) then raise exception 'diagnostico_desabilitado' using errcode='55000'; end if;
 if auth.uid() is null or p_composicao_id is null or p_limite is null or p_limite not between 1 and 100 then raise exception 'parametros_invalidos' using errcode='22023'; end if;
 select c.cliente_id into v_cliente from pcm.sso_backlog_composicoes c join pcm.sso_backlog_chamado_vinculos v on v.composicao_id=c.id and v.cliente_id=c.cliente_id where c.id=p_composicao_id and not exists(select 1 from pcm.sso_backlog_pendencias b where b.composicao_id=c.id);
 if v_cliente is null or config.sso_autorizar_acao('execucao.validar',v_cliente) is not true or config.sso_autorizar_acao('chamado.escopo.gerir',v_cliente) is not true then raise exception 'sem_acesso_ou_composicao_indisponivel' using errcode='42501'; end if;
 return query select r.id,r.pendencia_id,r.revisao_origem,r.revisao_composicao,r.motivo,r.ator_id,r.criado_em,exists(select 1 from pcm.sso_decisoes_ultima_pendencia d where d.request_id=r.request_id and d.composicao_id=r.composicao_id and d.cliente_id=r.cliente_id)
 from pcm.sso_retiradas_pendencia_composicao r where r.composicao_id=p_composicao_id and r.cliente_id=v_cliente and (p_apos is null or r.id>p_apos) order by r.id limit p_limite;
end; $function$;

CREATE OR REPLACE FUNCTION pcm.sso_historico_config_executor_fila(p_ator_id uuid, p_antes timestamp with time zone, p_antes_request uuid, p_limite integer)
 RETURNS TABLE(request_id uuid, ator_id uuid, revisao integer, habilitado boolean, intervalo_minutos integer, motivo text, criado_em timestamp with time zone)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if current_setting('transaction_isolation') <> 'read committed' or auth.uid() is null or auth.uid() is distinct from p_ator_id
    or p_limite is null or p_limite not between 1 and 100 or (p_antes is null) <> (p_antes_request is null) then raise exception 'parametros_invalidos' using errcode = '22023'; end if;
  if not pg_catalog.pg_try_advisory_xact_lock_shared(pg_catalog.hashtextextended('sso-autorizacao-confirmacao-visita',0)) then raise exception 'autorizacao_em_alteracao' using errcode = '55P03'; end if;
  perform 1 from pcm.sso_config_executor_fila_gate g where g.id and g.habilitado for share;
  if not found then raise exception 'configuracao_desabilitada' using errcode = '55000'; end if;
  if coalesce(auth.jwt()->>'user_role','') <> 'superadmin' or not exists(select 1 from config.usuarios u where u.user_id=p_ator_id and u.ativo and u.papel='superadmin') then raise exception 'sem_acesso' using errcode = '42501'; end if;
  return query select c.request_id,c.ator_id,(c.resultado->>'revisao')::integer,(c.resultado->>'habilitado')::boolean,
    (c.resultado->>'intervaloMinutos')::integer,c.payload->>'motivo',c.criado_em from pcm.sso_config_executor_fila_comandos c
    where p_antes is null or (c.criado_em,c.request_id) < (p_antes,p_antes_request)
    order by c.criado_em desc,c.request_id desc limit p_limite;
end $function$;

CREATE OR REPLACE FUNCTION pcm.sso_historico_contrato_evidencia(p_cliente_id uuid, p_plano_id uuid, p_versao_id uuid, p_rotina_id uuid, p_pergunta_id text, p_antes integer, p_limite integer)
 RETURNS TABLE(id uuid, revisao_plano integer, exigida boolean, justificativa text, ator_id uuid, criado_em timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if not coalesce((select g.habilitado from pcm.sso_contrato_evidencia_gate g where g.id),false) then raise exception 'contrato_evidencia_bloqueado' using errcode='55000'; end if;
 if auth.uid() is null or config.sso_autorizar_acao('plano.gerir',p_cliente_id) is distinct from true or not exists(select 1 from pcm.planos_manutencao p where p.id=p_plano_id and p.cliente_id=p_cliente_id) then raise exception 'sem_acesso' using errcode='42501'; end if;
 if p_pergunta_id is null or length(btrim(p_pergunta_id)) not between 1 and 250 or p_limite is null or p_limite not between 1 and 100 or (p_antes is not null and p_antes<1) then raise exception 'paginacao_invalida' using errcode='22023'; end if;
 return query select c.id,c.revisao_plano,c.exigida,c.justificativa,c.ator_id,c.criado_em from pcm.sso_contratos_evidencia_pergunta c where c.plano_id=p_plano_id and c.versao_id=p_versao_id and c.rotina_id=p_rotina_id and c.pergunta_id=p_pergunta_id and (p_antes is null or c.revisao_plano<p_antes) order by c.revisao_plano desc limit p_limite;
end; $function$;

CREATE OR REPLACE FUNCTION pcm.sso_historico_contrato_pergunta(p_cliente_id uuid, p_plano_id uuid, p_versao_id uuid, p_rotina_id uuid, p_pergunta_id text, p_antes integer, p_limite integer)
 RETURNS TABLE(id uuid, revisao_plano integer, questionario_id uuid, obrigatoria boolean, justificativa text, ator_id uuid, criado_em timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if not coalesce((select g.habilitado from pcm.sso_contrato_pergunta_gate g where g.id),false) then raise exception 'contrato_pergunta_bloqueado' using errcode='55000'; end if;
 if auth.uid() is null or config.sso_autorizar_acao('plano.gerir',p_cliente_id) is distinct from true or not exists(select 1 from pcm.planos_manutencao p where p.id=p_plano_id and p.cliente_id=p_cliente_id) then raise exception 'sem_acesso' using errcode='42501'; end if;
 if p_pergunta_id is null or length(btrim(p_pergunta_id)) not between 1 and 250 or p_limite is null or p_limite not between 1 and 100 or (p_antes is not null and p_antes<1) then raise exception 'paginacao_invalida' using errcode='22023'; end if;
 return query select c.id,c.revisao_plano,c.questionario_id,c.obrigatoria,c.justificativa,c.ator_id,c.criado_em from pcm.sso_contratos_pergunta_rascunho c where c.plano_id=p_plano_id and c.versao_id=p_versao_id and c.rotina_id=p_rotina_id and c.pergunta_id=p_pergunta_id and (p_antes is null or c.revisao_plano<p_antes) order by c.revisao_plano desc limit p_limite;
end; $function$;

CREATE OR REPLACE FUNCTION pcm.sso_historico_pesos_gutd(p_apos uuid, p_limite integer)
 RETURNS TABLE(id uuid, antes jsonb, depois jsonb, motivo text, ator_id uuid, criado_em timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not coalesce((select g.habilitado from pcm.sso_pesos_gutd_gate g where g.id),false) then raise exception 'pesos_desabilitados' using errcode='55000'; end if;
  if auth.uid() is null or auth.jwt()->>'user_role' is distinct from 'superadmin' then raise exception 'sem_acesso' using errcode='42501'; end if;
  if p_limite is null or p_limite not between 1 and 100 then raise exception 'parametros_invalidos' using errcode='22023'; end if;
  return query select e.id,e.antes,e.depois,e.motivo,e.ator_id,e.criado_em from pcm.sso_pesos_gutd_eventos e where (p_apos is null or e.id>p_apos) order by e.id limit p_limite;
end;
$function$;

CREATE OR REPLACE FUNCTION pcm.sso_historico_transicoes_plano(p_cliente_id uuid, p_plano_id uuid, p_antes integer DEFAULT NULL::integer, p_limite integer DEFAULT 20)
 RETURNS TABLE(id uuid, revisao integer, acao text, estado_anterior text, estado_novo text, vigencia date, motivo text, ator_id uuid, criado_em timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if not coalesce((select g.habilitado from pcm.plano_transicao_gate g where g.id),false) then raise exception 'transicao_plano_bloqueada' using errcode='55000'; end if;
 if auth.uid() is null or config.sso_autorizar_acao('plano.gerir',p_cliente_id) is distinct from true or not exists(select 1 from pcm.planos_manutencao p where p.id=p_plano_id and p.cliente_id=p_cliente_id) then raise exception 'sem_acesso' using errcode='42501'; end if;
 if p_limite is null or p_limite not between 1 and 50 or (p_antes is not null and p_antes<1) then raise exception 'consulta_invalida' using errcode='22023'; end if;
 return query select h.id,h.revisao,h.acao,h.estado_anterior,h.estado_novo,h.vigencia,h.motivo,h.ator_id,h.criado_em from pcm.plano_transicoes_historico h where h.plano_id=p_plano_id and (p_antes is null or h.revisao<p_antes) order by h.revisao desc limit p_limite;
end; $function$;

CREATE OR REPLACE FUNCTION pcm.sso_itens_para_vinculo_backlog(p_composicao_id uuid, p_tipo text, p_apos uuid, p_limite integer)
 RETURNS TABLE(id uuid, descricao text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_b pcm.sso_backlog_composicoes%rowtype;v_v pcm.sso_backlog_chamado_vinculos%rowtype;
begin
  if p_composicao_id is null or p_tipo is null or p_tipo not in ('pendencia','parcela') or p_limite is null or p_limite not between 1 and 100 then raise exception 'parametros_invalidos' using errcode='22023'; end if;
  select * into v_b from pcm.sso_backlog_composicoes b where b.id=p_composicao_id;
  if not found or not config.sso_cliente_no_escopo(v_b.cliente_id) or config.sso_autorizar_acao('execucao.validar',v_b.cliente_id) is not true or config.sso_autorizar_acao('chamado.escopo.gerir',v_b.cliente_id) is not true then raise exception 'sem_acesso' using errcode='42501'; end if;
  select * into v_v from pcm.sso_backlog_chamado_vinculos v where v.composicao_id=p_composicao_id and v.cliente_id=v_b.cliente_id;
  if not found then raise exception 'vinculo_indisponivel' using errcode='23514'; end if;
  if p_tipo='pendencia' then
    return query select p.id,p.pergunta from pcm.sso_pendencias_tecnicas p join pcm.sso_backlog_pendencias b on b.pendencia_id=p.id
      where b.composicao_id=p_composicao_id and p.cliente_id=v_b.cliente_id and p.estado='aberta' and p.revisao=b.revisao_origem
        and not exists(select 1 from pcm.sso_backlog_parcelas x where x.pendencia_id=p.id and x.devolvida_em is null) and (p_apos is null or p.id>p_apos) order by p.id limit p_limite;
  else
    return query select p.id,p.descricao from pcm.chamado_escopo_parcelas p where p.chamado_id=v_v.chamado_id and p.situacao='pendente'
      and exists (select 1 from pcm.chamados c where c.id=v_v.chamado_id and c.cliente_id=v_b.cliente_id and c.deleted_at is null)
      and not exists(select 1 from pcm.sso_backlog_parcelas x where x.parcela_id=p.id) and (p_apos is null or p.id>p_apos) order by p.id limit p_limite;
  end if;
end;
$function$;

CREATE OR REPLACE FUNCTION pcm.sso_listar_agendamentos_pmoc_candidatos(p_cliente_id uuid, p_data date, p_apos uuid, p_limite integer)
 RETURNS TABLE(id uuid, scheduled_date date, maintenance_type text, status text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if not coalesce((select g.habilitado from pcm.sso_diagnostico_pmoc_gate g where g.id),false) then raise exception 'diagnostico_pmoc_bloqueado' using errcode='55000'; end if;
 if auth.uid() is null or config.sso_autorizar_acao('plano.gerir',p_cliente_id) is distinct from true then raise exception 'sem_acesso' using errcode='42501'; end if;
 if p_data is null or not isfinite(p_data) or p_limite is null or p_limite not between 1 and 100 then raise exception 'consulta_invalida' using errcode='22023'; end if;
 return query select s.id,s.scheduled_date,s.maintenance_type,s.status from pcm.pmoc_schedules s join pcm.pmoc_properties p on p.id=s.property_id and p.client_id=p_cliente_id and p.deleted_at is null join pcm.pmoc_contracts k on k.id=s.contract_id and k.property_id=p.id and k.deleted_at is null where s.status<>'cancelado' and s.scheduled_date=p_data and (p_apos is null or s.id>p_apos) order by s.id limit p_limite;
end; $function$;

CREATE OR REPLACE FUNCTION pcm.sso_listar_anexos_localizacao_atualizada(p_cliente_id uuid, p_tipo_localizacao text, p_entidade_id uuid, p_apos uuid, p_limite integer)
 RETURNS TABLE(id uuid, tipo_anexo text, criado_em timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if not coalesce((select g.habilitado from pcm.sso_acesso_anexo_localizacao_gate g where g.id),false) or not coalesce((select g.habilitado from pcm.sso_anexo_localizacao_atualizada_gate g where g.id),false) then raise exception 'consulta_desabilitada' using errcode='55000'; end if;
 if auth.uid() is null or p_cliente_id is null or p_entidade_id is null or p_tipo_localizacao is null or p_tipo_localizacao not in ('area','local','sublocal') or p_limite is null or p_limite not between 1 and 100 then raise exception 'parametros_invalidos' using errcode='22023'; end if;
 if config.sso_autorizar_acao('cadastro.ler',p_cliente_id) is not true and config.sso_autorizar_acao('cadastro.gerir',p_cliente_id) is not true then raise exception 'sem_acesso' using errcode='42501'; end if;
 if not ((p_tipo_localizacao='area' and exists(select 1 from pcm.areas a where a.id=p_entidade_id and a.cliente_id=p_cliente_id and a.ativo and a.deleted_at is null)) or (p_tipo_localizacao in ('local','sublocal') and exists(select 1 from pcm.locais l join pcm.areas a on a.id=l.area_id where l.id=p_entidade_id and a.cliente_id=p_cliente_id and a.ativo and a.deleted_at is null and l.ativo and l.deleted_at is null))) then raise exception 'sem_acesso' using errcode='42501'; end if;
 return query select v.id,v.tipo_anexo,v.criado_em from pcm.sso_anexos_localizacao_atualizada v where v.cliente_id=p_cliente_id and v.tipo_localizacao=p_tipo_localizacao and v.entidade_id=p_entidade_id and (p_apos is null or v.id>p_apos) order by v.id limit p_limite;
end; $function$;

CREATE OR REPLACE FUNCTION pcm.sso_listar_classificacoes_cronograma(p_cliente_id uuid, p_lote_id uuid, p_chave text, p_apos integer, p_limite integer)
 RETURNS TABLE(id uuid, revisao_lote integer, tipo_linha text, conferencia text, justificativa text, ator_id uuid, criado_em timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if not coalesce((select g.habilitado from pcm.sso_cronograma_staging_gate g where g.id),false) then raise exception 'cronograma_staging_bloqueado' using errcode='55000'; end if;
 if p_chave is null or length(btrim(p_chave)) not between 1 and 200 or p_limite is null or p_limite not between 1 and 100 or (p_apos is not null and p_apos<0) then raise exception 'paginacao_invalida' using errcode='22023'; end if;
 if config.sso_autorizar_acao('plano.gerir',p_cliente_id) is distinct from true or not exists(select 1 from pcm.sso_levantamentos l where l.id=p_lote_id and l.cliente_id=p_cliente_id and l.origem='planilha' and l.chave_origem like 'cronograma:%') then raise exception 'lote_sem_acesso' using errcode='42501'; end if;
 return query select c.id,c.revisao_lote,c.tipo_linha,c.conferencia,c.justificativa,c.ator_id,c.criado_em from pcm.sso_cronograma_classificacoes_linha c where c.lote_id=p_lote_id and c.chave_linha=p_chave and (p_apos is null or c.revisao_lote>p_apos) order by c.revisao_lote limit p_limite;
end; $function$;

CREATE OR REPLACE FUNCTION pcm.sso_listar_decisoes_proposta_pmoc(p_cliente_id uuid, p_proposta_id uuid, p_antes integer, p_limite integer)
 RETURNS TABLE(id uuid, revisao integer, decisao text, evidencia_referencia text, justificativa text, ator_id uuid, criado_em timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if not coalesce((select g.habilitado from pcm.sso_diagnostico_pmoc_gate g where g.id),false) or not coalesce((select g.habilitado from pcm.sso_decisao_pmoc_gate g where g.id),false) then raise exception 'decisao_pmoc_bloqueada' using errcode='55000'; end if;
 if auth.uid() is null or config.sso_autorizar_acao('plano.gerir',p_cliente_id) is distinct from true or config.sso_autorizar_acao('cadastro.aprovar',p_cliente_id) is distinct from true or not exists(select 1 from pcm.sso_propostas_mapeamento_pmoc p where p.id=p_proposta_id and p.cliente_id=p_cliente_id) then raise exception 'sem_acesso' using errcode='42501'; end if;
 if p_limite is null or p_limite not between 1 and 100 or (p_antes is not null and p_antes<1) then raise exception 'paginacao_invalida' using errcode='22023'; end if;
 return query select d.id,d.revisao,d.decisao,d.evidencia_referencia,d.justificativa,d.ator_id,d.criado_em from pcm.sso_decisoes_proposta_pmoc d where d.proposta_id=p_proposta_id and (p_antes is null or d.revisao<p_antes) order by d.revisao desc limit p_limite;
end; $function$;

CREATE OR REPLACE FUNCTION pcm.sso_listar_decisoes_vencimento(p_plano_id uuid, p_versao_id uuid, p_rotina_id uuid, p_ciclo integer, p_vencimento date, p_apos timestamp with time zone, p_apos_id uuid, p_limite integer)
 RETURNS TABLE(id uuid, decisao text, motivo text, ator_id uuid, criado_em timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_cliente uuid;
begin
  if not coalesce((select g.habilitado from pcm.plano_transicao_gate g where g.id),false) then raise exception 'transicao_plano_bloqueada' using errcode='55000'; end if;
  if auth.uid() is null or p_plano_id is null or p_versao_id is null or p_rotina_id is null or p_ciclo is null or p_ciclo<0
    or p_vencimento is null or not isfinite(p_vencimento) or p_limite is null or p_limite not between 1 and 100
    or ((p_apos is null)<>(p_apos_id is null)) or (p_apos is not null and not isfinite(p_apos)) then raise exception 'consulta_invalida' using errcode='22023'; end if;
  select p.cliente_id into v_cliente from pcm.planos_manutencao p where p.id=p_plano_id;
  if v_cliente is null or config.sso_autorizar_acao('plano.gerir',v_cliente) is distinct from true
    or not exists(select 1 from pcm.rotinas_manutencao r where r.id=p_rotina_id and r.plano_id=p_plano_id and r.versao_id=p_versao_id) then
    raise exception 'plano_nao_encontrado_ou_sem_acesso' using errcode='42501'; end if;
  return query select d.id,d.decisao,d.motivo,d.ator_id,d.criado_em from pcm.plano_vencimento_decisoes d
    where d.plano_id=p_plano_id and d.versao_id=p_versao_id and d.rotina_id=p_rotina_id and d.ciclo=p_ciclo and d.vencimento=p_vencimento
      and (p_apos is null or (d.criado_em,d.id)>(p_apos,p_apos_id)) order by d.criado_em,d.id limit p_limite;
end;
$function$;

CREATE OR REPLACE FUNCTION pcm.sso_listar_evidencias_material_mediada(p_ator_id uuid, p_cliente_id uuid, p_lista_id uuid, p_evento_revision integer, p_apos uuid, p_limite integer)
 RETURNS TABLE(id uuid, criado_em timestamp with time zone)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if current_setting('transaction_isolation')<>'read committed' then raise exception 'isolamento_nao_suportado' using errcode='25001'; end if;
 if auth.uid() is null or auth.uid() is distinct from p_ator_id or p_cliente_id is null or p_lista_id is null or p_evento_revision is null or p_evento_revision<1 or p_limite is null or p_limite not between 1 and 100 then raise exception 'parametros_invalidos' using errcode='22023'; end if;
 if not pg_catalog.pg_try_advisory_xact_lock_shared(pg_catalog.hashtextextended('sso-autorizacao-confirmacao-visita',0)) then raise exception 'autorizacao_em_alteracao' using errcode='55P03'; end if;
 perform 1 from pcm.sso_leitura_evidencia_material_mediada_gate g where g.id and g.habilitado for share;
 if not found then raise exception 'consulta_desabilitada' using errcode='55000'; end if;
 perform 1 from pcm.sso_material_evidencia_gate g where g.id and g.habilitado for share;
 if not found then raise exception 'consulta_desabilitada' using errcode='55000'; end if;
 if config.sso_autorizar_acao('material.gerir',p_cliente_id) is distinct from true or not exists(select 1 from pcm.listas_materiais l where l.id=p_lista_id and l.cliente_id=p_cliente_id) then raise exception 'sem_acesso' using errcode='42501'; end if;
 return query select * from pcm.sso_listar_evidencias_material(p_lista_id,p_evento_revision,p_apos,p_limite);
end; $function$;

CREATE OR REPLACE FUNCTION pcm.sso_listar_evidencias_origem_mediada(p_ator_id uuid, p_cliente_id uuid, p_pendencia_id uuid, p_antes integer, p_limite integer)
 RETURNS TABLE(id uuid, revisao integer, mime_declarado text, justificativa text, ator_id uuid, criado_em timestamp with time zone)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if current_setting('transaction_isolation')<>'read committed' then raise exception 'isolamento_nao_suportado' using errcode='25001'; end if;
 if auth.uid() is null or auth.uid() is distinct from p_ator_id or p_cliente_id is null or p_pendencia_id is null or p_limite is null or p_limite not between 1 and 100 or (p_antes is not null and p_antes<1) then raise exception 'parametros_invalidos' using errcode='22023'; end if;
 if not pg_catalog.pg_try_advisory_xact_lock_shared(pg_catalog.hashtextextended('sso-autorizacao-confirmacao-visita',0)) then raise exception 'autorizacao_em_alteracao' using errcode='55P03'; end if;
 perform 1 from pcm.sso_evidencia_origem_mediada_gate g where g.id and g.habilitado for share;
 if not found then raise exception 'evidencia_desabilitada' using errcode='55000'; end if;
 if config.sso_autorizar_acao('execucao.validar',p_cliente_id) is distinct from true or not exists(select 1 from pcm.sso_pendencias_tecnicas p where p.id=p_pendencia_id and p.cliente_id=p_cliente_id) then raise exception 'sem_acesso' using errcode='42501'; end if;
 return query select * from pcm.sso_listar_evidencias_origem_pendencia(p_pendencia_id,p_antes,p_limite);
end; $function$;

CREATE OR REPLACE FUNCTION pcm.sso_listar_evidencias_por_resposta(p_cliente_id uuid, p_retorno_id uuid, p_apos uuid, p_limite integer)
 RETURNS TABLE(id uuid, resposta_id uuid, evidencia_id uuid, revisao_evidencias integer, motivo text, ator_id uuid, criado_em timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if not coalesce((select g.habilitado from pcm.validacao_os_gate g where g.id),false) or not coalesce((select g.habilitado from pcm.origem_campo_inbox_gate g where g.id),false) or not coalesce((select g.habilitado from pcm.sso_evidencia_resposta_gate g where g.id),false) then raise exception 'evidencia_resposta_bloqueada' using errcode='55000'; end if;
 if auth.uid() is null or config.sso_autorizar_acao('execucao.validar',p_cliente_id) is distinct from true or not exists(select 1 from pcm.retorno_os_preparado r where r.id=p_retorno_id and r.cliente_id=p_cliente_id) then raise exception 'sem_acesso' using errcode='42501'; end if;
 if p_limite is null or p_limite not between 1 and 100 then raise exception 'paginacao_invalida' using errcode='22023'; end if;
 return query select v.id,v.resposta_id,v.evidencia_id,v.revisao_evidencias,v.motivo,v.ator_id,v.criado_em from pcm.sso_evidencias_por_resposta v where v.retorno_id=p_retorno_id and (p_apos is null or v.id>p_apos) order by v.id limit p_limite;
end; $function$;

CREATE OR REPLACE FUNCTION pcm.sso_listar_feriados_declarados(p_cliente_id uuid, p_contrato_id uuid, p_inicio date, p_fim date, p_apos uuid, p_limite integer)
 RETURNS TABLE(id uuid, contrato_id uuid, data date, fonte text, motivo text, ativo boolean, revisao integer)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not coalesce((select g.habilitado from pcm.feriado_declarado_gate g where g.id),false) then raise exception 'feriados_bloqueados' using errcode='55000'; end if;
  if auth.uid() is null or p_cliente_id is null or config.sso_autorizar_acao('plano.gerir',p_cliente_id) is distinct from true then raise exception 'cliente_nao_encontrado_ou_sem_acesso' using errcode='42501'; end if;
  if p_inicio is null or p_fim is null or not isfinite(p_inicio) or not isfinite(p_fim) or p_fim<p_inicio or p_fim-p_inicio>366
    or p_limite is null or p_limite not between 1 and 100 then raise exception 'consulta_invalida' using errcode='22023'; end if;
  if p_contrato_id is not null and not exists(select 1 from comercial.contratos c where c.id=p_contrato_id and c.cliente_id=p_cliente_id) then raise exception 'contrato_invalido' using errcode='23514'; end if;
  return query select f.id,f.contrato_id,f.data,f.fonte,f.motivo,f.ativo,f.revisao from pcm.feriados_declarados f
    where f.cliente_id=p_cliente_id and f.data between p_inicio and p_fim
      and (f.contrato_id is null or f.contrato_id=p_contrato_id) and (p_apos is null or f.id>p_apos) order by f.id limit p_limite;
end;
$function$;

CREATE OR REPLACE FUNCTION pcm.sso_listar_fotos_atestado_grupo(p_cliente_id uuid, p_ocorrencia_id uuid, p_antes integer, p_limite integer)
 RETURNS TABLE(id uuid, atestado_request_id uuid, nota_id uuid, revisao integer, mime_declarado text, justificativa text, criado_em timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if not coalesce((select g.habilitado from pcm.sso_foto_grupo_gate g where g.id),false) then raise exception 'foto_grupo_bloqueada' using errcode='55000'; end if;
 if auth.uid() is null or config.sso_autorizar_acao('execucao.validar',p_cliente_id) is distinct from true or not exists(select 1 from pcm.sso_ocorrencias_grupo o where o.id=p_ocorrencia_id and o.cliente_id=p_cliente_id) then raise exception 'sem_acesso' using errcode='42501'; end if;
 if p_limite is null or p_limite not between 1 and 100 or (p_antes is not null and p_antes<1) then raise exception 'paginacao_invalida' using errcode='22023'; end if;
 return query select f.id,f.atestado_request_id,f.nota_id,f.revisao,f.mime_declarado,f.justificativa,f.criado_em from pcm.sso_fotos_atestado_grupo f where f.cliente_id=p_cliente_id and f.ocorrencia_id=p_ocorrencia_id and (p_antes is null or f.revisao<p_antes) order by f.revisao desc limit p_limite;
end; $function$;

CREATE OR REPLACE FUNCTION pcm.sso_listar_fotos_atestado_grupo_mediada(p_cliente_id uuid, p_ocorrencia_id uuid, p_antes integer, p_limite integer)
 RETURNS TABLE(id uuid, atestado_request_id uuid, nota_id uuid, revisao integer, mime_declarado text, justificativa text, criado_em timestamp with time zone)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if current_setting('transaction_isolation')<>'read committed' then raise exception 'isolamento_nao_suportado' using errcode='25001'; end if;
 if not pg_catalog.pg_try_advisory_xact_lock_shared(pg_catalog.hashtextextended('sso-autorizacao-confirmacao-visita',0)) then raise exception 'autorizacao_em_alteracao' using errcode='55P03'; end if;
 perform 1 from pcm.sso_foto_atestado_grupo_mediada_gate g where g.id and g.leitura for share;
 if not found then raise exception 'consulta_desabilitada' using errcode='55000'; end if;
 perform 1 from pcm.sso_foto_grupo_gate g where g.id and g.habilitado for share;
 if not found then raise exception 'fonte_desabilitada' using errcode='55000'; end if;
 if auth.uid() is null or p_cliente_id is null or p_ocorrencia_id is null or config.sso_autorizar_acao('execucao.validar',p_cliente_id) is distinct from true then raise exception 'sem_acesso' using errcode='42501'; end if;
 return query select * from pcm.sso_listar_fotos_atestado_grupo(p_cliente_id,p_ocorrencia_id,p_antes,p_limite);
 if config.sso_autorizar_acao('execucao.validar',p_cliente_id) is distinct from true then raise exception 'sem_acesso' using errcode='42501'; end if;
end; $function$;

CREATE OR REPLACE FUNCTION pcm.sso_listar_fotos_grupo(p_grupo_id uuid, p_apos uuid, p_limite integer)
 RETURNS TABLE(id uuid, criado_em timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_cliente uuid;
begin
  if p_grupo_id is null or p_limite is null or p_limite not between 1 and 100 then raise exception 'parametros_invalidos' using errcode='22023'; end if;
  select g.cliente_id into v_cliente from pcm.grupos_quantitativos g where g.id=p_grupo_id;
  if not found or not (config.sso_autorizar_acao('cadastro.ler',v_cliente) is true or config.sso_autorizar_acao('cadastro.gerir',v_cliente) is true) then raise exception 'sem_acesso' using errcode='42501'; end if;
  return query select f.id,f.criado_em from pcm.sso_grupo_fotos f where f.grupo_id=p_grupo_id and f.cliente_id=v_cliente and (p_apos is null or f.id>p_apos) order by f.id limit p_limite;
end;
$function$;

CREATE OR REPLACE FUNCTION pcm.sso_listar_fotos_levantamento(p_lote_id uuid, p_chave text, p_apos uuid, p_limite integer)
 RETURNS TABLE(id uuid, criado_em timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_cliente uuid;
begin
  if not coalesce((select g.habilitado from pcm.sso_fotos_levantamento_gate g where g.id),false) then raise exception 'fotos_desabilitadas' using errcode='55000'; end if;
  if auth.uid() is null or p_lote_id is null or p_chave is null or length(btrim(p_chave)) not between 1 and 200 or p_limite is null or p_limite not between 1 and 100 then raise exception 'parametros_invalidos' using errcode='22023'; end if;
  select l.cliente_id into v_cliente from pcm.sso_levantamentos l where l.id=p_lote_id;
  if v_cliente is null or config.sso_autorizar_acao('cadastro.aprovar',v_cliente) is not true then raise exception 'sem_acesso' using errcode='42501'; end if;
  return query select f.id,f.criado_em from pcm.sso_fotos_levantamento f where f.lote_id=p_lote_id and f.cliente_id=v_cliente and f.linha_chave=p_chave and (p_apos is null or f.id>p_apos) order by f.id limit p_limite;
end;
$function$;

CREATE OR REPLACE FUNCTION pcm.sso_listar_fotos_por_resposta(p_cliente_id uuid, p_retorno_id uuid, p_antes integer, p_limite integer)
 RETURNS TABLE(id uuid, resposta_id uuid, anexo_id uuid, revisao integer, justificativa text, ator_id uuid, criado_em timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if not coalesce((select g.habilitado from pcm.validacao_os_gate g where g.id),false) or not coalesce((select g.habilitado from pcm.sso_anexo_retorno_gate g where g.id),false) then raise exception 'foto_resposta_bloqueada' using errcode='55000'; end if;
 if auth.uid() is null or config.sso_autorizar_acao('execucao.validar',p_cliente_id) is distinct from true or not exists(select 1 from pcm.retorno_os_preparado r where r.id=p_retorno_id and r.cliente_id=p_cliente_id) then raise exception 'sem_acesso' using errcode='42501'; end if;
 if p_limite is null or p_limite not between 1 and 100 or (p_antes is not null and p_antes<1) then raise exception 'paginacao_invalida' using errcode='22023'; end if;
 return query select a.id,a.resposta_id,a.anexo_id,a.revisao,a.justificativa,a.ator_id,a.criado_em from pcm.sso_fotos_por_resposta a where a.retorno_id=p_retorno_id and (p_antes is null or a.revisao<p_antes) order by a.revisao desc limit p_limite;
end; $function$;

CREATE OR REPLACE FUNCTION pcm.sso_listar_fotos_referenciadas_retorno(p_cliente_id uuid, p_retorno_id uuid, p_apos uuid, p_limite integer)
 RETURNS TABLE(id uuid, nota_id uuid, mime_declarado text, justificativa text, ator_id uuid, criado_em timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if not coalesce((select g.habilitado from pcm.validacao_os_gate g where g.id),false) or not coalesce((select g.habilitado from pcm.sso_anexo_retorno_gate g where g.id),false) then raise exception 'anexo_retorno_bloqueado' using errcode='55000'; end if;
 if auth.uid() is null or config.sso_autorizar_acao('execucao.validar',p_cliente_id) is distinct from true or not exists(select 1 from pcm.retorno_os_preparado r where r.id=p_retorno_id and r.cliente_id=p_cliente_id) then raise exception 'sem_acesso' using errcode='42501'; end if;
 if p_limite is null or p_limite not between 1 and 100 then raise exception 'paginacao_invalida' using errcode='22023'; end if;
 return query select a.id,a.nota_id,a.mime_declarado,a.justificativa,a.ator_id,a.criado_em from pcm.sso_anexos_retorno_privados a where a.retorno_id=p_retorno_id and (p_apos is null or a.id>p_apos) order by a.id limit p_limite;
end; $function$;

CREATE OR REPLACE FUNCTION pcm.sso_listar_intervalos_capacidade(p_disponibilidade_id uuid, p_apos uuid, p_limite integer)
 RETURNS TABLE(id uuid, tipo text, inicio timestamp with time zone, fim timestamp with time zone, fuso text, referencia text, revisao_disponibilidade integer)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_cliente uuid;
begin
  if not coalesce((select g.habilitado from pcm.capacidade_intervalo_gate g where g.id),false) then raise exception 'intervalos_bloqueados' using errcode='55000'; end if;
  select d.cliente_id into v_cliente from pcm.capacidade_disponibilidades d where d.id=p_disponibilidade_id;
  if auth.uid() is null or v_cliente is null or config.sso_autorizar_acao('capacidade.gerir',v_cliente) is distinct from true then
    raise exception 'disponibilidade_nao_encontrada_ou_sem_acesso' using errcode='42501'; end if;
  if p_limite is null or p_limite not between 1 and 100 then raise exception 'paginacao_invalida' using errcode='22023'; end if;
  return query select i.id,i.tipo,i.inicio,i.fim,i.fuso,i.referencia,i.revisao_disponibilidade
    from pcm.capacidade_intervalos_declarados i where i.disponibilidade_id=p_disponibilidade_id and (p_apos is null or i.id>p_apos)
    order by i.id limit p_limite;
end;
$function$;

CREATE OR REPLACE FUNCTION pcm.sso_listar_os_campo_detalhada_mediada(p_cliente_id uuid, p_envelope_id uuid, p_apos uuid, p_limite integer)
 RETURNS TABLE(id uuid, numero text, titulo text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 perform pcm.sso_conferir_triagem_mediada(false);
 perform 1 from pcm.sso_resolucao_os_campo_mediada_gate g where g.id and g.leitura for share;
 if not found then raise exception 'consulta_desabilitada' using errcode='55000'; end if;
 perform 1 from pcm.sso_origem_campo_triagens t where t.envelope_id=p_envelope_id and t.cliente_id=p_cliente_id for share;
 if not found or config.sso_autorizar_acao('integracao.reconciliar',p_cliente_id) is distinct from true then raise exception 'sem_acesso' using errcode='42501'; end if;
 return query select * from pcm.sso_listar_os_triagem_detalhada(p_envelope_id,p_apos,p_limite);
 if config.sso_autorizar_triagem_global() is distinct from true or config.sso_autorizar_acao('integracao.reconciliar',p_cliente_id) is distinct from true then raise exception 'sem_acesso' using errcode='42501'; end if;
end; $function$;

CREATE OR REPLACE FUNCTION pcm.sso_listar_os_campo_mediada(p_cliente_id uuid, p_envelope_id uuid, p_apos uuid, p_limite integer)
 RETURNS TABLE(id uuid)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 perform pcm.sso_conferir_triagem_mediada(false);
 perform 1 from pcm.sso_resolucao_os_campo_mediada_gate g where g.id and g.leitura for share;
 if not found then raise exception 'consulta_desabilitada' using errcode='55000'; end if;
 perform 1 from pcm.sso_origem_campo_triagens t where t.envelope_id=p_envelope_id and t.cliente_id=p_cliente_id for share;
 if not found or config.sso_autorizar_acao('integracao.reconciliar',p_cliente_id) is distinct from true then raise exception 'sem_acesso' using errcode='42501'; end if;
 return query select * from pcm.sso_listar_os_para_origem_triagem(p_envelope_id,p_apos,p_limite);
 if config.sso_autorizar_triagem_global() is distinct from true or config.sso_autorizar_acao('integracao.reconciliar',p_cliente_id) is distinct from true then raise exception 'sem_acesso' using errcode='42501'; end if;
end; $function$;

CREATE OR REPLACE FUNCTION pcm.sso_listar_os_candidatas_grupo(p_cliente_id uuid, p_ocorrencia_id uuid, p_apos uuid, p_limite integer)
 RETURNS TABLE(id uuid, numero text, titulo text, status text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if not coalesce((select g.habilitado from pcm.sso_vinculo_os_grupo_gate g where g.id),false) then raise exception 'vinculo_os_grupo_bloqueado' using errcode='55000'; end if;
 if auth.uid() is null or p_cliente_id is null or p_ocorrencia_id is null or config.sso_autorizar_acao('plano.gerir',p_cliente_id) is distinct from true or config.sso_autorizar_acao('execucao.validar',p_cliente_id) is distinct from true then raise exception 'sem_acesso' using errcode='42501'; end if;
 if p_limite is null or p_limite not between 1 and 100 then raise exception 'paginacao_invalida' using errcode='22023'; end if;
 if not exists(select 1 from pcm.sso_ocorrencias_grupo o where o.id=p_ocorrencia_id and o.cliente_id=p_cliente_id) then raise exception 'ocorrencia_indisponivel' using errcode='42501'; end if;
 return query select o.id,o.numero,o.titulo,o.status from pcm.ordens_servico o
 where o.client_id=p_cliente_id and o.deleted_at is null and o.ocorrencia_preventiva_id is null and o.chamado_id is null
 and (p_apos is null or o.id>p_apos) and not exists(select 1 from pcm.sso_vinculos_os_grupo v where v.os_id=o.id)
 order by o.id limit p_limite;
end; $function$;

CREATE OR REPLACE FUNCTION pcm.sso_listar_os_candidatas_grupo_mediada(p_cliente_id uuid, p_ocorrencia_id uuid, p_apos uuid, p_limite integer)
 RETURNS TABLE(id uuid, numero text, titulo text, status text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if current_setting('transaction_isolation')<>'read committed' then raise exception 'isolamento_nao_suportado' using errcode='25001'; end if;
 if not pg_catalog.pg_try_advisory_xact_lock_shared(pg_catalog.hashtextextended('sso-autorizacao-confirmacao-visita',0)) then raise exception 'autorizacao_em_alteracao' using errcode='55P03'; end if;
 perform 1 from pcm.sso_vinculo_os_grupo_mediado_gate g where g.id and g.leitura for share;
 if not found then raise exception 'consulta_desabilitada' using errcode='55000'; end if;
 perform 1 from pcm.sso_vinculo_os_grupo_gate g where g.id and g.habilitado for share;
 if not found then raise exception 'fonte_desabilitada' using errcode='55000'; end if;
 if auth.uid() is null or p_cliente_id is null or p_ocorrencia_id is null or p_limite is null or p_limite not between 1 and 100
   or config.sso_autorizar_acao('plano.gerir',p_cliente_id) is distinct from true
   or config.sso_autorizar_acao('execucao.validar',p_cliente_id) is distinct from true then raise exception 'sem_acesso' using errcode='42501'; end if;
 if exists(select 1 from pcm.sso_ocorrencias_grupo g join pcm.ocorrencias_visita_preparadas o on o.id=g.visita_preparada_id
   join pcm.sso_visitas_suprimidas_feriado s on s.visita_id=o.visita_id and s.cliente_id=g.cliente_id
   where g.id=p_ocorrencia_id and g.cliente_id=p_cliente_id) then raise exception 'ocorrencia_suprimida' using errcode='23514'; end if;
 return query select x.* from pcm.sso_listar_os_candidatas_grupo(p_cliente_id,p_ocorrencia_id,p_apos,p_limite) x;
end; $function$;

CREATE OR REPLACE FUNCTION pcm.sso_listar_os_para_origem_triagem(p_envelope_id uuid, p_apos uuid, p_limite integer)
 RETURNS TABLE(id uuid)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_env pcm.origem_campo_inbox%rowtype;v_t pcm.sso_origem_campo_triagens%rowtype;
begin
  if p_envelope_id is null or p_limite is null or p_limite not between 1 and 100 then raise exception 'parametros_invalidos' using errcode='22023'; end if;
  if config.sso_autorizar_triagem_global() is not true then raise exception 'sem_acesso' using errcode='42501'; end if;
  select * into v_env from pcm.origem_campo_inbox e where e.id=p_envelope_id;
  select * into v_t from pcm.sso_origem_campo_triagens where envelope_id=p_envelope_id;
  if v_env.id is null or v_t.envelope_id is null or v_env.integracao<>'auvo' or config.sso_autorizar_acao('integracao.reconciliar',v_t.cliente_id) is not true then raise exception 'sem_acesso' using errcode='42501'; end if;
  return query select o.id from pcm.ordens_servico o where o.client_id=v_t.cliente_id and o.auvo_task_id=v_env.task_id and o.deleted_at is null and (p_apos is null or o.id>p_apos) order by o.id limit p_limite;
end;
$function$;

CREATE OR REPLACE FUNCTION pcm.sso_listar_propostas_mapeamento_pmoc(p_cliente_id uuid, p_plano_id uuid, p_rotina_id uuid, p_apos uuid, p_limite integer)
 RETURNS TABLE(id uuid, versao_id uuid, vencimento date, agendamento_pmoc_id uuid, alvo_tipo text, alvo_id uuid, revisao_plano integer, justificativa text, ator_id uuid, criado_em timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if not coalesce((select g.habilitado from pcm.sso_diagnostico_pmoc_gate g where g.id),false) then raise exception 'diagnostico_pmoc_bloqueado' using errcode='55000'; end if;
 if auth.uid() is null or config.sso_autorizar_acao('plano.gerir',p_cliente_id) is distinct from true or not exists(select 1 from pcm.planos_manutencao p where p.id=p_plano_id and p.cliente_id=p_cliente_id) then raise exception 'sem_acesso' using errcode='42501'; end if;
 if p_limite is null or p_limite not between 1 and 100 then raise exception 'paginacao_invalida' using errcode='22023'; end if;
 return query select p.id,p.versao_id,p.vencimento,p.agendamento_pmoc_id,p.alvo_tipo,p.alvo_id,p.revisao_plano,p.justificativa,p.ator_id,p.criado_em from pcm.sso_propostas_mapeamento_pmoc p where p.cliente_id=p_cliente_id and p.plano_id=p_plano_id and p.rotina_id=p_rotina_id and (p_apos is null or p.id>p_apos) order by p.id limit p_limite;
end; $function$;

CREATE OR REPLACE FUNCTION pcm.sso_listar_quarentena_csv(p_cliente_id uuid, p_apos uuid, p_limite integer)
 RETURNS TABLE(id uuid, chave_origem text, ator_id uuid, criado_em timestamp with time zone, revisao integer)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if not coalesce((select g.habilitado from pcm.sso_correcao_quarentena_csv_gate g where g.id),false) or not coalesce((select g.habilitado from pcm.sso_quarentena_csv_gate g where g.id),false) then raise exception 'quarentena_desabilitada' using errcode='55000'; end if;
 if auth.uid() is null or p_cliente_id is null or p_limite is null or p_limite not between 1 and 100 then raise exception 'parametros_invalidos' using errcode='22023'; end if;
 if config.sso_autorizar_acao('cadastro.gerir',p_cliente_id) is not true then raise exception 'sem_acesso' using errcode='42501'; end if;
 return query select l.id,l.chave_origem,l.ator_id,l.criado_em,coalesce((select max(c.revisao) from pcm.sso_quarentena_csv_correcoes c where c.lote_id=l.id),0) from pcm.sso_quarentena_csv_lotes l where l.cliente_id=p_cliente_id and (p_apos is null or l.id>p_apos) order by l.id limit p_limite;
end; $function$;

CREATE OR REPLACE FUNCTION pcm.sso_listar_ranking_backlog_por_alvo(p_cliente_id uuid, p_alvo_tipo text, p_alvo_id uuid, p_limite integer, p_apos_id uuid, p_apos_score numeric, p_assinatura text)
 RETURNS TABLE(id uuid, alvo_tipo text, alvo_id uuid, revisao integer, gravidade smallint, urgencia smallint, tendencia smallint, dor_cliente smallint, score numeric, total bigint, criado_em timestamp with time zone, assinatura text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_assinatura text;
begin
 if not coalesce((select g.habilitado from pcm.sso_ranking_alvo_gate g where g.id),false) or not coalesce((select g.habilitado from pcm.sso_ranking_consistente_gate g where g.id),false) then raise exception 'ranking_desabilitado' using errcode='55000'; end if;
 if auth.uid() is null or p_cliente_id is null or p_alvo_tipo is null or p_alvo_tipo not in ('sistema','componente','grupo') or p_alvo_id is null or p_limite is null or p_limite not between 1 and 100 or (p_apos_id is null and (p_apos_score is not null or p_assinatura is not null)) or (p_apos_id is not null and (p_assinatura is null or length(p_assinatura)<>32)) then raise exception 'parametros_invalidos' using errcode='22023'; end if;
 if config.sso_autorizar_acao('execucao.validar',p_cliente_id) is distinct from true then raise exception 'sem_acesso' using errcode='42501'; end if;
 select pg_catalog.md5(p_cliente_id::text||'|'||p_alvo_tipo||'|'||p_alvo_id::text||'|'||coalesce((select pg_catalog.string_agg(c.id::text||':'||c.revisao::text||':'||coalesce(c.gravidade::text,'-')||':'||coalesce(c.urgencia::text,'-')||':'||coalesce(c.tendencia::text,'-')||':'||coalesce(c.dor_cliente::text,'-'),',' order by c.id) from pcm.sso_backlog_composicoes c where c.cliente_id=p_cliente_id and c.alvo_tipo=p_alvo_tipo and c.alvo_id=p_alvo_id),'')||'|'||coalesce((select pg_catalog.string_agg(b.composicao_id::text||':'||b.pendencia_id::text,',' order by b.composicao_id,b.pendencia_id) from pcm.sso_backlog_pendencias b join pcm.sso_backlog_composicoes c on c.id=b.composicao_id where c.cliente_id=p_cliente_id and c.alvo_tipo=p_alvo_tipo and c.alvo_id=p_alvo_id),'')||'|'||coalesce((select pg_catalog.concat_ws(':',cfg.peso_gravidade,cfg.peso_urgencia,cfg.peso_tendencia,cfg.peso_dor_cliente) from config.priorizacao_gutd cfg where cfg.id=1),'ausente')) into v_assinatura;
 if p_apos_id is not null and p_assinatura is distinct from v_assinatura then raise exception 'ranking_alterado_reinicie' using errcode='40001'; end if;
 return query with pontuados as (
 select c.id,c.alvo_tipo,c.alvo_id,c.revisao,c.gravidade,c.urgencia,c.tendencia,c.dor_cliente,c.criado_em,
 case when cfg.id is null or c.gravidade is null or c.urgencia is null or c.tendencia is null or c.dor_cliente is null or cfg.peso_gravidade is null or cfg.peso_urgencia is null or cfg.peso_tendencia is null or cfg.peso_dor_cliente is null or cfg.peso_gravidade+cfg.peso_urgencia+cfg.peso_tendencia+cfg.peso_dor_cliente<>100 then null::numeric
 else (cfg.peso_gravidade*c.gravidade+cfg.peso_urgencia*c.urgencia+cfg.peso_tendencia*c.tendencia+cfg.peso_dor_cliente*c.dor_cliente)::numeric/100 end as score,
 (select count(*) from pcm.sso_backlog_pendencias b where b.composicao_id=c.id) as total
 from pcm.sso_backlog_composicoes c left join config.priorizacao_gutd cfg on cfg.id=1 where c.cliente_id=p_cliente_id and c.alvo_tipo=p_alvo_tipo and c.alvo_id=p_alvo_id
 ) select p.id,p.alvo_tipo,p.alvo_id,p.revisao,p.gravidade,p.urgencia,p.tendencia,p.dor_cliente,p.score,p.total,p.criado_em,v_assinatura from pontuados p
 where p_apos_id is null or (p_apos_score is null and p.score is null and p.id>p_apos_id) or (p_apos_score is not null and (p.score is null or p.score<p_apos_score or (p.score=p_apos_score and p.id>p_apos_id))) order by p.score desc nulls last,p.id limit p_limite;
end; $function$;

CREATE OR REPLACE FUNCTION pcm.sso_listar_respostas_retorno(p_cliente_id uuid, p_retorno_id uuid, p_apos uuid, p_limite integer)
 RETURNS TABLE(id uuid, chave_pergunta text, resultado text, observacao text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if not coalesce((select g.habilitado from pcm.validacao_os_gate g where g.id),false) or not coalesce((select g.habilitado from pcm.origem_campo_inbox_gate g where g.id),false) or not coalesce((select g.habilitado from pcm.sso_evidencia_resposta_gate g where g.id),false) then raise exception 'evidencia_resposta_bloqueada' using errcode='55000'; end if;
 if auth.uid() is null or config.sso_autorizar_acao('execucao.validar',p_cliente_id) is distinct from true or not exists(select 1 from pcm.retorno_os_preparado r where r.id=p_retorno_id and r.cliente_id=p_cliente_id) then raise exception 'sem_acesso' using errcode='42501'; end if;
 if p_limite is null or p_limite not between 1 and 100 then raise exception 'paginacao_invalida' using errcode='22023'; end if;
 return query select r.id,r.chave_pergunta,r.resultado,r.observacao from pcm.respostas_os_preparadas r where r.retorno_id=p_retorno_id and (p_apos is null or r.id>p_apos) order by r.id limit p_limite;
end; $function$;

CREATE OR REPLACE FUNCTION pcm.sso_listar_retornos_parciais(p_cliente_id uuid, p_apos uuid, p_limite integer)
 RETURNS TABLE(id uuid, ciclo_id uuid, pendencia_id uuid, composicao_id uuid, chamado_id uuid, parcela_id uuid, os_id uuid, proposta_id uuid, descricao_restante text, minutos_restantes integer, estado text, revisao integer, criado_em timestamp with time zone)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if current_setting('transaction_isolation')<>'read committed' then raise exception 'isolamento_nao_suportado' using errcode='25001'; end if;
  if not pg_catalog.pg_try_advisory_xact_lock_shared(pg_catalog.hashtextextended('sso-autorizacao-confirmacao-visita',0)) then raise exception 'autorizacao_em_alteracao' using errcode='55P03'; end if;
  perform 1 from pcm.sso_retorno_parcial_gate g where g.id and g.habilitado for share;
  if not found then raise exception 'retorno_parcial_desabilitado' using errcode='55000'; end if;
  perform 1 from pcm.sso_ciclos_backlog_gate g where g.id and g.habilitado for share;
  if not found then raise exception 'ciclos_desabilitados' using errcode='55000'; end if;
  if auth.uid() is null or p_cliente_id is null or p_limite is null or p_limite not between 1 and 50 then raise exception 'parametros_invalidos' using errcode='22023'; end if;
  if config.sso_autorizar_acao('execucao.validar',p_cliente_id) is distinct from true
    or config.sso_autorizar_acao('chamado.escopo.gerir',p_cliente_id) is distinct from true then raise exception 'sem_acesso' using errcode='42501'; end if;
  return query select r.id,r.ciclo_id,r.pendencia_id,c.composicao_id,r.chamado_id,r.parcela_id,r.os_id,r.proposta_id,
    r.descricao_restante,r.minutos_restantes,r.estado,r.revisao,r.criado_em
    from pcm.sso_retornos_parciais r join pcm.sso_ciclos_backlog c on c.id=r.ciclo_id and c.cliente_id=r.cliente_id
      and c.pendencia_id=r.pendencia_id and c.chamado_id=r.chamado_id and c.parcela_id=r.parcela_id
    where r.cliente_id=p_cliente_id and (p_apos is null or r.id>p_apos) order by r.id limit p_limite;
end; $function$;

CREATE OR REPLACE FUNCTION pcm.sso_listar_uploads_evidencia_resposta(p_cliente_id uuid, p_retorno_id uuid, p_antes integer, p_limite integer)
 RETURNS TABLE(id uuid, resposta_id uuid, revisao integer, mime_declarado text, justificativa text, ator_id uuid, criado_em timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if not coalesce((select g.habilitado from pcm.validacao_os_gate g where g.id),false) or not coalesce((select g.habilitado from pcm.sso_upload_evidencia_resposta_gate g where g.id),false) then raise exception 'upload_evidencia_bloqueado' using errcode='55000'; end if;
 if auth.uid() is null or config.sso_autorizar_acao('execucao.validar',p_cliente_id) is distinct from true or not exists(select 1 from pcm.retorno_os_preparado r where r.id=p_retorno_id and r.cliente_id=p_cliente_id) then raise exception 'sem_acesso' using errcode='42501'; end if;
 if p_limite is null or p_limite not between 1 and 100 or (p_antes is not null and p_antes<1) then raise exception 'paginacao_invalida' using errcode='22023'; end if;
 return query select e.id,e.resposta_id,e.revisao,e.mime_declarado,e.justificativa,e.ator_id,e.criado_em from pcm.sso_uploads_evidencia_resposta e where e.retorno_id=p_retorno_id and (p_antes is null or e.revisao<p_antes) order by e.revisao desc limit p_limite;
end; $function$;

CREATE OR REPLACE FUNCTION pcm.sso_listar_validacoes_resposta(p_cliente_id uuid, p_retorno_id uuid, p_resposta_id uuid, p_antes integer, p_limite integer)
 RETURNS TABLE(id uuid, evidencia_id uuid, revisao integer, revisao_uploads integer, decisao text, justificativa text, ator_id uuid, criado_em timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if not coalesce((select g.habilitado from pcm.validacao_os_gate g where g.id),false) or not coalesce((select g.habilitado from pcm.sso_upload_evidencia_resposta_gate g where g.id),false) or not coalesce((select g.habilitado from pcm.sso_validacao_resposta_gate g where g.id),false) then raise exception 'validacao_resposta_bloqueada' using errcode='55000'; end if;
 if auth.uid() is null or config.sso_autorizar_acao('execucao.validar',p_cliente_id) is distinct from true or not exists(select 1 from pcm.respostas_os_preparadas r join pcm.retorno_os_preparado ret on ret.id=r.retorno_id where r.id=p_resposta_id and r.retorno_id=p_retorno_id and ret.cliente_id=p_cliente_id) then raise exception 'sem_acesso' using errcode='42501'; end if;
 if p_limite is null or p_limite not between 1 and 100 or (p_antes is not null and p_antes<1) then raise exception 'paginacao_invalida' using errcode='22023'; end if;
 return query select v.id,v.evidencia_id,v.revisao,v.revisao_uploads,v.decisao,v.justificativa,v.ator_id,v.criado_em from pcm.sso_validacoes_resposta v where v.resposta_id=p_resposta_id and v.retorno_id=p_retorno_id and (p_antes is null or v.revisao<p_antes) order by v.revisao desc limit p_limite;
end; $function$;

CREATE OR REPLACE FUNCTION pcm.sso_portal_listar_anexos_os(p_cliente_id uuid, p_os_id uuid, p_apos uuid DEFAULT NULL::uuid)
 RETURNS TABLE(id uuid, titulo text, publicado_em timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if auth.uid() is null or p_cliente_id is null or p_os_id is null
    or not exists (select 1 from config.usuario_cliente uc join config.usuarios u on u.user_id = uc.user_id
      where uc.user_id = auth.uid() and uc.cliente_id = p_cliente_id and u.ativo and u.papel = 'cliente-sindico')
    or not exists (select 1 from pcm.ordens_servico os where os.id = p_os_id and os.client_id = p_cliente_id and os.deleted_at is null) then
    raise exception 'ordem_nao_encontrada_ou_sem_acesso' using errcode = '42501'; end if;
  if not coalesce((select g.habilitado from pcm.sso_portal_anexo_gate g where g.id), false) then raise exception 'publicacao_indisponivel' using errcode = '55000'; end if;
  return query select p.id, p.titulo, p.criado_em from pcm.sso_portal_anexos_publicacoes p
    join storage.objects o on o.id = p.objeto_id and o.bucket_id = 'os-anexos' and o.name = p.caminho
      and o.metadata is not distinct from p.metadata_snapshot and o.updated_at is not distinct from p.objeto_updated_at
    join storage.buckets b on b.id = o.bucket_id and b.public is false
    where p.cliente_id = p_cliente_id and p.ordem_servico_id = p_os_id
      and not exists (select 1 from pcm.sso_portal_anexos_revogacoes r where r.publicacao_id = p.id)
      and (p_apos is null or p.id > p_apos) order by p.id limit 20;
end;
$function$;

CREATE OR REPLACE FUNCTION pcm.sso_portal_listar_anexos_os_mediado(p_ator_id uuid, p_cliente_id uuid, p_os_id uuid, p_apos uuid)
 RETURNS TABLE(id uuid, titulo text, publicado_em timestamp with time zone)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if current_setting('transaction_isolation')<>'read committed' then raise exception 'isolamento_nao_suportado' using errcode='25001'; end if;
 if not pg_catalog.pg_try_advisory_xact_lock_shared(pg_catalog.hashtextextended('sso-autorizacao-confirmacao-visita',0)) then raise exception 'autorizacao_em_alteracao' using errcode='55P03'; end if;
 perform 1 from pcm.sso_portal_anexos_mediados_gate g where g.id and g.leitura for share;
 if not found then raise exception 'consulta_desabilitada' using errcode='55000'; end if;
 perform 1 from pcm.sso_portal_anexo_gate g where g.id and g.habilitado for share;
 if not found then raise exception 'fonte_desabilitada' using errcode='55000'; end if;
 if auth.uid() is null or auth.uid() is distinct from p_ator_id or p_cliente_id is null or p_os_id is null then raise exception 'sem_acesso' using errcode='42501'; end if;
 perform 1 from config.usuario_cliente uc join config.usuarios u on u.user_id=uc.user_id where uc.user_id=p_ator_id and uc.cliente_id=p_cliente_id and u.ativo and u.papel='cliente-sindico' for share of uc,u;
 if not found then raise exception 'sem_acesso' using errcode='42501'; end if;
 perform 1 from pcm.ordens_servico where pcm.ordens_servico.id=p_os_id and client_id=p_cliente_id and deleted_at is null for share;
 if not found then raise exception 'sem_acesso' using errcode='42501'; end if;
 return query select * from pcm.sso_portal_listar_anexos_os(p_cliente_id,p_os_id,p_apos);
end; $function$;

CREATE OR REPLACE FUNCTION pcm.sso_portal_pendencias_os_mediada(p_ator_id uuid, p_cliente_id uuid, p_os_id uuid, p_apos uuid)
 RETURNS TABLE(id uuid, alvo text, descricao text, estado text, publicado_em timestamp with time zone)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if current_setting('transaction_isolation')<>'read committed' then raise exception 'isolamento_nao_suportado' using errcode='25001'; end if;
 if not pg_catalog.pg_try_advisory_xact_lock_shared(pg_catalog.hashtextextended('sso-autorizacao-confirmacao-visita',0)) then raise exception 'autorizacao_em_alteracao' using errcode='55P03'; end if;
 perform 1 from pcm.sso_publicacao_pendencia_mediada_gate g where g.id and g.portal for share;
 if not found then raise exception 'consulta_desabilitada' using errcode='55000'; end if;
 perform 1 from pcm.portal_pendencia_gate g where g.id and g.habilitado for share;
 if not found then raise exception 'fonte_desabilitada' using errcode='55000'; end if;
 if auth.uid() is null or auth.uid() is distinct from p_ator_id or p_cliente_id is null or p_os_id is null then raise exception 'sem_acesso' using errcode='42501'; end if;
 perform 1 from config.usuario_cliente uc join config.usuarios u on u.user_id=uc.user_id where uc.user_id=p_ator_id and uc.cliente_id=p_cliente_id and u.ativo and u.papel='cliente-sindico' for share of uc,u;
 if not found then raise exception 'sem_acesso' using errcode='42501'; end if;
 perform 1 from pcm.ordens_servico where pcm.ordens_servico.id=p_os_id and client_id=p_cliente_id and deleted_at is null for share;
 if not found then raise exception 'sem_acesso' using errcode='42501'; end if;
 return query select * from pcm.sso_portal_pendencias_os(p_cliente_id,p_os_id,p_apos);
end; $function$;

CREATE OR REPLACE FUNCTION pcm.sso_prever_devolucao_backlog(p_composicao_id uuid, p_apos uuid, p_limite integer)
 RETURNS TABLE(pendencia_id uuid, parcela_id uuid, descricao text, situacao text, os_atendimento_id uuid, ordens_nao_finalizadas bigint, elegibilidade text, motivos text[])
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_v pcm.sso_backlog_chamado_vinculos%rowtype;v_nao_finalizadas bigint;
begin
  if p_composicao_id is null or p_limite is null or p_limite not between 1 and 100 then raise exception 'parametros_invalidos' using errcode='22023'; end if;
  select * into v_v from pcm.sso_backlog_chamado_vinculos where composicao_id=p_composicao_id;
  if not found or not config.sso_cliente_no_escopo(v_v.cliente_id) or config.sso_autorizar_acao('execucao.validar',v_v.cliente_id) is not true or config.sso_autorizar_acao('chamado.escopo.gerir',v_v.cliente_id) is not true
    or not exists(select 1 from pcm.chamados c where c.id=v_v.chamado_id and c.cliente_id=v_v.cliente_id and c.deleted_at is null) then raise exception 'sem_acesso' using errcode='42501'; end if;
  select count(*) into v_nao_finalizadas from pcm.ordens_servico o where o.chamado_id=v_v.chamado_id and o.client_id=v_v.cliente_id and o.deleted_at is null and o.status is distinct from 'finalizado';
  return query select p.pendencia_id,p.parcela_id,c.descricao,c.situacao,c.os_atendimento_id,v_nao_finalizadas,'nao_comprovada'::text,
    array_remove(array['suspensao_do_chamado_nao_comprovada','atribuicao_de_trabalho_a_parcela_nao_comprovada',
      case when c.situacao='atendida' then 'parcela_registrada_atendida' end,
      case when v_nao_finalizadas>0 then 'ha_os_nao_finalizada_no_chamado' end],null)
    from pcm.sso_backlog_parcelas p join pcm.chamado_escopo_parcelas c on c.id=p.parcela_id and c.chamado_id=p.chamado_id and p.devolvida_em is null
    where p.composicao_id=p_composicao_id and p.chamado_id=v_v.chamado_id and p.cliente_id=v_v.cliente_id and (p_apos is null or p.pendencia_id>p_apos)
    order by p.pendencia_id limit p_limite;
end;
$function$;

CREATE OR REPLACE FUNCTION pcm.sso_ranking_backlog_com_parciais(p_cliente_id uuid, p_limite integer, p_apos_tipo text, p_apos_id uuid, p_apos_score text, p_assinatura text)
 RETURNS TABLE(tipo text, id uuid, composicao_id uuid, pendencia_id uuid, alvo_tipo text, alvo_id uuid, score text, revisao integer, assinatura text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_assinatura text;v_score numeric;
begin
  if current_setting('transaction_isolation')<>'read committed' then raise exception 'isolamento_nao_suportado' using errcode='25001'; end if;
  if not pg_catalog.pg_try_advisory_xact_lock_shared(pg_catalog.hashtextextended('sso-autorizacao-confirmacao-visita',0)) then raise exception 'autorizacao_em_alteracao' using errcode='55P03'; end if;
  perform 1 from pcm.sso_ranking_consistente_gate g where g.id and g.habilitado for share;
  if not found then raise exception 'ranking_desabilitado' using errcode='55000'; end if;
  perform 1 from pcm.sso_retorno_ciclo_gate g where g.id and g.habilitado for share;
  if not found then raise exception 'retorno_desabilitado' using errcode='55000'; end if;
  perform 1 from pcm.sso_retorno_parcial_gate g where g.id and g.habilitado for share;
  if not found then raise exception 'retorno_parcial_desabilitado' using errcode='55000'; end if;
  perform 1 from pcm.sso_ciclos_backlog_gate g where g.id and g.habilitado for share;
  if not found then raise exception 'ciclos_desabilitados' using errcode='55000'; end if;
  if auth.uid() is null or p_cliente_id is null or p_limite is null or p_limite not between 1 and 50
    or (p_apos_id is null and (p_apos_tipo is not null or p_apos_score is not null or p_assinatura is not null))
    or (p_apos_id is not null and (p_apos_tipo is null or p_apos_tipo not in ('composicao','retorno','retorno_parcial') or p_assinatura is null or p_assinatura !~ '^[a-f0-9]{32}$'))
    or (p_apos_score is not null and (length(p_apos_score)>42 or p_apos_score !~ '^[0-5](\.[0-9]{1,40})?$')) then raise exception 'parametros_invalidos' using errcode='22023'; end if;
  if config.sso_autorizar_acao('execucao.validar',p_cliente_id) is distinct from true or config.sso_autorizar_acao('chamado.escopo.gerir',p_cliente_id) is distinct from true then raise exception 'sem_acesso' using errcode='42501'; end if;
  if p_apos_score is not null then v_score:=p_apos_score::numeric; end if;
  select pg_catalog.md5(
    coalesce((select pg_catalog.string_agg(pg_catalog.concat_ws(':',c.id,c.revisao,coalesce(c.gravidade::text,'-'),coalesce(c.urgencia::text,'-'),coalesce(c.tendencia::text,'-'),coalesce(c.dor_cliente::text,'-'),exists(select 1 from pcm.sso_backlog_chamado_vinculos v where v.composicao_id=c.id)),',' order by c.id) from pcm.sso_backlog_composicoes c where c.cliente_id=p_cliente_id),'')||'|'||
    coalesce((select pg_catalog.string_agg(b.composicao_id::text||':'||b.pendencia_id::text,',' order by b.composicao_id,b.pendencia_id) from pcm.sso_backlog_pendencias b join pcm.sso_backlog_composicoes c on c.id=b.composicao_id where c.cliente_id=p_cliente_id),'')||'|'||
    coalesce((select pg_catalog.string_agg(pg_catalog.concat_ws(':',r.id,r.ciclo_id,r.pendencia_id,r.estado,r.revisao),',' order by r.id) from pcm.sso_retornos_ciclo_backlog r where r.cliente_id=p_cliente_id),'')||'|'||
    coalesce((select pg_catalog.string_agg(pg_catalog.concat_ws(':',r.id,r.ciclo_id,r.pendencia_id,r.estado,r.revisao),',' order by r.id) from pcm.sso_retornos_parciais r where r.cliente_id=p_cliente_id),'')||'|'||
    coalesce((select pg_catalog.concat_ws(':',cfg.peso_gravidade,cfg.peso_urgencia,cfg.peso_tendencia,cfg.peso_dor_cliente) from config.priorizacao_gutd cfg where cfg.id=1),'ausente')) into v_assinatura;
  if p_apos_id is not null and p_assinatura is distinct from v_assinatura then raise exception 'ranking_alterado_reinicie' using errcode='40001'; end if;
  return query with itens as (
    select 'composicao'::text as tipo,c.id,c.id as composicao_id,null::uuid as pendencia_id,c.alvo_tipo,c.alvo_id,c.revisao,
      pcm.sso_score_gutd(c.gravidade,c.urgencia,c.tendencia,c.dor_cliente,cfg.peso_gravidade,cfg.peso_urgencia,cfg.peso_tendencia,cfg.peso_dor_cliente) as score
    from pcm.sso_backlog_composicoes c left join config.priorizacao_gutd cfg on cfg.id=1
    where c.cliente_id=p_cliente_id and exists(select 1 from pcm.sso_backlog_pendencias b where b.composicao_id=c.id)
      and not exists(select 1 from pcm.sso_backlog_chamado_vinculos v where v.composicao_id=c.id)
    union all
    select 'retorno'::text,r.id,c.id,r.pendencia_id,c.alvo_tipo,c.alvo_id,r.revisao,
      pcm.sso_score_gutd(c.gravidade,c.urgencia,c.tendencia,c.dor_cliente,cfg.peso_gravidade,cfg.peso_urgencia,cfg.peso_tendencia,cfg.peso_dor_cliente)
    from pcm.sso_retornos_ciclo_backlog r join pcm.sso_ciclos_backlog ci on ci.id=r.ciclo_id and ci.cliente_id=r.cliente_id and ci.pendencia_id=r.pendencia_id
    join pcm.sso_backlog_composicoes c on c.id=ci.composicao_id and c.cliente_id=r.cliente_id left join config.priorizacao_gutd cfg on cfg.id=1
    where r.cliente_id=p_cliente_id and r.estado='aguardando'
    union all
    select 'retorno_parcial'::text,r.id,c.id,r.pendencia_id,c.alvo_tipo,c.alvo_id,r.revisao,
      pcm.sso_score_gutd(c.gravidade,c.urgencia,c.tendencia,c.dor_cliente,cfg.peso_gravidade,cfg.peso_urgencia,cfg.peso_tendencia,cfg.peso_dor_cliente)
    from pcm.sso_retornos_parciais r join pcm.sso_ciclos_backlog ci on ci.id=r.ciclo_id and ci.cliente_id=r.cliente_id and ci.pendencia_id=r.pendencia_id
    join pcm.sso_backlog_composicoes c on c.id=ci.composicao_id and c.cliente_id=r.cliente_id left join config.priorizacao_gutd cfg on cfg.id=1
    where r.cliente_id=p_cliente_id and r.estado='aguardando'
  ) select i.tipo,i.id,i.composicao_id,i.pendencia_id,i.alvo_tipo,i.alvo_id,i.score::text,i.revisao,v_assinatura from itens i
    where p_apos_id is null or (v_score is null and i.score is null and (i.tipo collate "C",i.id)>(p_apos_tipo collate "C",p_apos_id))
      or (v_score is not null and (i.score is null or i.score<v_score or (i.score=v_score and (i.tipo collate "C",i.id)>(p_apos_tipo collate "C",p_apos_id))))
    order by i.score desc nulls last,i.tipo collate "C",i.id limit p_limite;
end; $function$;

CREATE OR REPLACE FUNCTION pcm.sso_ranking_backlog_com_parciais(p_ator_id uuid, p_cliente_id uuid, p_limite integer, p_apos_tipo text, p_apos_id uuid, p_apos_score text, p_assinatura text)
 RETURNS TABLE(tipo text, id uuid, composicao_id uuid, pendencia_id uuid, alvo_tipo text, alvo_id uuid, score text, revisao integer, assinatura text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_assinatura text;v_score numeric;
begin
 if current_setting('transaction_isolation')<>'read committed' then raise exception 'isolamento_nao_suportado' using errcode='25001'; end if;
 if auth.uid() is null or auth.uid() is distinct from p_ator_id or p_cliente_id is null or p_limite is null or p_limite not between 1 and 50
  or (p_apos_id is null and (p_apos_tipo is not null or p_apos_score is not null or p_assinatura is not null))
  or (p_apos_id is not null and (p_apos_tipo is null or p_apos_tipo not in ('composicao','retorno','retorno_parcial') or p_assinatura is null or length(p_assinatura)<>32))
  or (p_apos_score is not null and (length(p_apos_score)>42 or p_apos_score !~ '^[0-5](\.[0-9]{1,40})?$')) then
  raise exception 'parametros_invalidos' using errcode='22023'; end if;
 if p_apos_score is not null then v_score:=p_apos_score::numeric; end if;
 if not pg_catalog.pg_try_advisory_xact_lock_shared(pg_catalog.hashtextextended('sso-autorizacao-confirmacao-visita',0)) then raise exception 'autorizacao_em_alteracao' using errcode='55P03'; end if;
 perform 1 from pcm.sso_ranking_parciais_gate g where g.id and g.habilitado for share;
 if not found then raise exception 'ranking_parciais_desabilitado' using errcode='55000'; end if;
 perform 1 from pcm.sso_ranking_consistente_gate g where g.id and g.habilitado for share;
 if not found then raise exception 'ranking_desabilitado' using errcode='55000'; end if;
 perform 1 from pcm.sso_retorno_ciclo_gate g where g.id and g.habilitado for share;
 if not found then raise exception 'retorno_desabilitado' using errcode='55000'; end if;
 perform 1 from pcm.sso_retorno_parcial_gate g where g.id and g.habilitado for share;
 if not found then raise exception 'retorno_parcial_desabilitado' using errcode='55000'; end if;
 perform 1 from pcm.sso_ciclos_backlog_gate g where g.id and g.habilitado for share;
 if not found then raise exception 'ciclos_desabilitados' using errcode='55000'; end if;
 if config.sso_autorizar_acao('execucao.validar',p_cliente_id) is distinct from true or config.sso_autorizar_acao('chamado.escopo.gerir',p_cliente_id) is distinct from true then raise exception 'sem_acesso' using errcode='42501'; end if;
 select pg_catalog.md5(
  coalesce((select pg_catalog.string_agg(pg_catalog.concat_ws(':',c.id,c.revisao,c.alvo_tipo,c.alvo_id,c.gravidade,c.urgencia,c.tendencia,c.dor_cliente,
   exists(select 1 from pcm.sso_backlog_chamado_vinculos v where v.composicao_id=c.id)),',' order by c.id) from pcm.sso_backlog_composicoes c where c.cliente_id=p_cliente_id),'')||'|'||
  coalesce((select pg_catalog.string_agg(b.composicao_id::text||':'||b.pendencia_id::text,',' order by b.composicao_id,b.pendencia_id)
   from pcm.sso_backlog_pendencias b join pcm.sso_backlog_composicoes c on c.id=b.composicao_id where c.cliente_id=p_cliente_id),'')||'|'||
  coalesce((select pg_catalog.string_agg(pg_catalog.concat_ws(':',r.id,r.ciclo_id,r.pendencia_id,r.estado,r.revisao),',' order by r.id)
   from pcm.sso_retornos_ciclo_backlog r where r.cliente_id=p_cliente_id),'')||'|'||
  coalesce((select pg_catalog.string_agg(pg_catalog.concat_ws(':',r.id,r.ciclo_id,r.pendencia_id,r.estado,r.revisao),',' order by r.id)
   from pcm.sso_retornos_parciais r where r.cliente_id=p_cliente_id),'')||'|'||
  coalesce((select pg_catalog.string_agg(pg_catalog.concat_ws(':',c.id,c.composicao_id,c.pendencia_id,c.cliente_id),',' order by c.id)
   from pcm.sso_ciclos_backlog c where c.cliente_id=p_cliente_id),'')||'|'||
  coalesce((select pg_catalog.concat_ws(':',cfg.peso_gravidade,cfg.peso_urgencia,cfg.peso_tendencia,cfg.peso_dor_cliente) from config.priorizacao_gutd cfg where cfg.id=1),'ausente')) into v_assinatura;
 if p_apos_id is not null and p_assinatura is distinct from v_assinatura then raise exception 'ranking_alterado_reinicie' using errcode='40001'; end if;
 return query with itens as (
  select 'composicao'::text as tipo,c.id,c.id as composicao_id,null::uuid as pendencia_id,c.alvo_tipo,c.alvo_id,c.revisao,
   pcm.sso_score_gutd(c.gravidade,c.urgencia,c.tendencia,c.dor_cliente,cfg.peso_gravidade,cfg.peso_urgencia,cfg.peso_tendencia,cfg.peso_dor_cliente) as score
   from pcm.sso_backlog_composicoes c left join config.priorizacao_gutd cfg on cfg.id=1 where c.cliente_id=p_cliente_id
   and exists(select 1 from pcm.sso_backlog_pendencias b where b.composicao_id=c.id)
   and not exists(select 1 from pcm.sso_backlog_chamado_vinculos v where v.composicao_id=c.id)
  union all
  select 'retorno'::text,r.id,c.id,r.pendencia_id,c.alvo_tipo,c.alvo_id,r.revisao,
   pcm.sso_score_gutd(c.gravidade,c.urgencia,c.tendencia,c.dor_cliente,cfg.peso_gravidade,cfg.peso_urgencia,cfg.peso_tendencia,cfg.peso_dor_cliente)
   from pcm.sso_retornos_ciclo_backlog r join pcm.sso_ciclos_backlog ci on ci.id=r.ciclo_id and ci.cliente_id=r.cliente_id and ci.pendencia_id=r.pendencia_id
   join pcm.sso_backlog_composicoes c on c.id=ci.composicao_id and c.cliente_id=r.cliente_id left join config.priorizacao_gutd cfg on cfg.id=1
   where r.cliente_id=p_cliente_id and r.estado='aguardando'
  union all
  select 'retorno_parcial'::text,r.id,c.id,r.pendencia_id,c.alvo_tipo,c.alvo_id,r.revisao,
   pcm.sso_score_gutd(c.gravidade,c.urgencia,c.tendencia,c.dor_cliente,cfg.peso_gravidade,cfg.peso_urgencia,cfg.peso_tendencia,cfg.peso_dor_cliente)
   from pcm.sso_retornos_parciais r join pcm.sso_ciclos_backlog ci on ci.id=r.ciclo_id and ci.cliente_id=r.cliente_id and ci.pendencia_id=r.pendencia_id
    and ci.chamado_id=r.chamado_id and ci.parcela_id=r.parcela_id
   join pcm.sso_backlog_composicoes c on c.id=ci.composicao_id and c.cliente_id=r.cliente_id left join config.priorizacao_gutd cfg on cfg.id=1
   where r.cliente_id=p_cliente_id and r.estado='aguardando'
 ) select i.tipo,i.id,i.composicao_id,i.pendencia_id,i.alvo_tipo,i.alvo_id,i.score::text,i.revisao,v_assinatura from itens i
  where p_apos_id is null or (v_score is null and i.score is null and (i.tipo,i.id)>(p_apos_tipo,p_apos_id))
   or (v_score is not null and (i.score is null or i.score<v_score or (i.score=v_score and (i.tipo,i.id)>(p_apos_tipo,p_apos_id))))
  order by i.score desc nulls last,i.tipo,i.id limit p_limite;
end; $function$;

CREATE OR REPLACE FUNCTION pcm.sso_receber_levantamento_manual(p_request_id uuid, p_cliente_id uuid, p_origem_declarada text, p_chave_origem text, p_linhas jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_ator uuid := auth.uid();
  v_origem text := 'manual';
  v_payload jsonb;
  v_comando pcm.sso_levantamento_comandos%rowtype;
  v_lote pcm.sso_levantamentos%rowtype;
  v_linha jsonb;
  v_resultado jsonb;
  v_novo boolean := false;
begin
  if current_setting('transaction_isolation') <> 'read committed' then raise exception 'isolamento_nao_suportado' using errcode = '25001'; end if;
  if not pg_catalog.pg_try_advisory_xact_lock_shared(pg_catalog.hashtextextended('sso-autorizacao-confirmacao-visita', 0)) then raise exception 'autorizacao_em_alteracao' using errcode = '55P03'; end if;
  if not config.sso_cliente_no_escopo(p_cliente_id)
    or config.sso_autorizar_acao('cadastro.gerir', p_cliente_id) is not true then
    raise exception 'levantamento_nao_encontrado_ou_sem_acesso' using errcode = '42501';
  end if;
  if p_request_id is null or p_cliente_id is null or (p_origem_declarada is not null and p_origem_declarada not in ('planilha', 'auvo', 'campo')) or p_chave_origem is null or length(btrim(p_chave_origem)) not between 1 and 200
    or p_linhas is null then
    raise exception 'recepcao_invalida' using errcode = '22023';
  end if;
  v_payload := jsonb_build_object('clienteId', p_cliente_id, 'origem', v_origem,
    'origemDeclarada', p_origem_declarada, 'chaveOrigem', p_chave_origem, 'linhas', p_linhas);
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_request_id::text, 0));
  if exists (select 1 from pcm.sso_reservas_recepcao_manual r where r.request_id=p_request_id and (r.ator_id is distinct from v_ator or r.cliente_id is distinct from p_cliente_id or r.payload is distinct from v_payload)) then
    raise exception 'reserva_divergente' using errcode='42501';
  end if;
  if exists (select 1 from pcm.sso_recepcao_manual_cancelamentos x where x.request_id = p_request_id) then
    raise exception 'recepcao_cancelada' using errcode = '55000';
  end if;
  if config.sso_autorizar_acao('cadastro.gerir', p_cliente_id) is not true then raise exception 'levantamento_nao_encontrado_ou_sem_acesso' using errcode = '42501'; end if;
  select * into v_comando from pcm.sso_levantamento_comandos where request_id = p_request_id;
  if found then
    if v_comando.ator_id is distinct from v_ator or v_comando.payload is distinct from v_payload then
      raise exception 'request_id_conflitante' using errcode = '23505';
    end if;
    return v_comando.resultado;
  end if;
  if jsonb_typeof(p_linhas) is distinct from 'array' or octet_length(p_linhas::text) > 1048576 then
    raise exception 'linhas_invalidas' using errcode = '22023';
  end if;
  if jsonb_array_length(p_linhas) not between 1 and 1000 then
    raise exception 'quantidade_linhas_invalida' using errcode = '22023';
  end if;
  for v_linha in select value from jsonb_array_elements(p_linhas) loop
    if jsonb_typeof(v_linha) is distinct from 'object'
       or (v_linha - 'chave' - 'tipo' - 'atributos') <> '{}'::jsonb
       or jsonb_typeof(v_linha->'chave') is distinct from 'string'
       or length(btrim(v_linha->>'chave')) not between 1 and 200
       or jsonb_typeof(v_linha->'tipo') is distinct from 'string'
       or v_linha->>'tipo' not in ('area','local','sublocal','sistema','equipamento','componente','grupo_quantitativo')
       or jsonb_typeof(v_linha->'atributos') is distinct from 'object'
       or octet_length(v_linha::text) > 32768 then
      raise exception 'linha_invalida' using errcode = '22023';
    end if;
    if exists (select 1 from jsonb_each(v_linha->'atributos') a
      where a.key not in ('nome','observacoes','quantidade','codigoInformado','referenciaPai','sistemaProvisorio','localProvisorio','classificacao')
        or jsonb_typeof(a.value) not in ('string','number','boolean','null')
        or (jsonb_typeof(a.value) = 'string' and length(a.value #>> '{}') > 4000)) then
      raise exception 'atributos_invalidos' using errcode = '22023';
    end if;
  end loop;
  if exists (select 1 from jsonb_array_elements(p_linhas) l group by l->>'chave' having count(*) > 1) then
    raise exception 'chave_linha_duplicada' using errcode = '22023';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(
    jsonb_build_array(p_cliente_id, v_origem, p_chave_origem)::text, 0));
  if config.sso_autorizar_acao('cadastro.gerir', p_cliente_id) is not true then raise exception 'levantamento_nao_encontrado_ou_sem_acesso' using errcode = '42501'; end if;
  select * into v_lote from pcm.sso_levantamentos
    where cliente_id = p_cliente_id and origem = v_origem and chave_origem = p_chave_origem;
  if found then
    if v_lote.conteudo is distinct from p_linhas or v_lote.origem_declarada is distinct from p_origem_declarada then
      raise exception 'origem_conflitante' using errcode = '23505';
    end if;
  else
    insert into pcm.sso_levantamentos(cliente_id, origem, origem_declarada, meio_recepcao, chave_origem, conteudo, criado_por)
      values (p_cliente_id, v_origem, p_origem_declarada, 'manual', p_chave_origem, p_linhas, v_ator) returning * into v_lote;
    insert into pcm.sso_levantamento_linhas(lote_id, chave, tipo, atributos)
      select v_lote.id, l->>'chave', l->>'tipo', l->'atributos' from jsonb_array_elements(p_linhas) l;
    insert into audit.events(actor_id, action, entity, entity_id, payload)
      values (v_ator, 'levantamento.recebido', 'sso_levantamentos', v_lote.id,
        jsonb_build_object('requestId', p_request_id, 'clienteId', p_cliente_id, 'origem', v_origem,
          'quantidadeLinhas', jsonb_array_length(p_linhas), 'revision', 1));
    v_novo := true;
  end if;
  v_resultado := jsonb_build_object('aggregateId', v_lote.id, 'revision', v_lote.revisao,
    'state', 'pendente', 'created', v_novo, 'linkedIds', '{}'::jsonb,
    'warnings', '[]'::jsonb, 'requestId', p_request_id);
  insert into pcm.sso_levantamento_comandos(request_id, ator_id, payload, resultado)
    values (p_request_id, v_ator, v_payload, v_resultado);
  return v_resultado;
end;
$function$;

CREATE OR REPLACE FUNCTION pcm.sso_t24_fontes_preventivas_atuais(p_tentativa_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare t pcm.sso_t24_tentativas%rowtype;r pcm.sso_t24_produtor_recibos%rowtype;v pcm.visitas%rowtype;o pcm.ordens_servico%rowtype;
 f pcm.funcionarios%rowtype;b pcm.os_rotina_vinculos_explicitos%rowtype;ev pcm.os_rotina_vinculo_eventos%rowtype;c pcm.visita_confirmacoes%rowtype;
 e pcm.equipamentos%rowtype;m pcm.sso_categoria_componente%rowtype;pol pcm.sso_politica_equipment_categoria%rowtype;q pcm.questionarios%rowtype;cliente pcm.clientes%rowtype;tipo pcm.tipos_tarefa%rowtype;
 snap jsonb;atual jsonb;esperada jsonb;esperado jsonb;despacho jsonb;alvo_id uuid;alvo_tipo text;alvo bigint;questionario_id uuid;v_revisao_vinculo integer;qtd integer;
begin
 if current_setting('transaction_isolation')<>'read committed' then raise exception 'isolamento_nao_suportado' using errcode='25001'; end if;
 if auth.role() is distinct from 'service_role' or p_tentativa_id is null then raise exception 'servico_nao_autorizado' using errcode='42501'; end if;
 select * into t from pcm.sso_t24_tentativas where id=p_tentativa_id for share nowait;
 if not found then return false; end if;
 select * into r from pcm.sso_t24_produtor_recibos where tentativa_id=t.id and protocolo='preventiva' and cliente_id=t.cliente_id and visita_id=t.visita_id and os_id=t.os_id and revisao=t.revisao_visita;
 if not found then return false; end if;
 select * into v from pcm.visitas where id=t.visita_id and cliente_id=t.cliente_id and revisao=t.revisao_visita and estado='confirmada' for share nowait;
 if not found or v.inicio_em is distinct from date_trunc('milliseconds',v.inicio_em) or t.elegivel_em is distinct from v.inicio_em-interval '24 hours' then return false; end if;
 select * into o from pcm.ordens_servico where id=t.os_id and client_id=t.cliente_id and categoria='preventiva' and deleted_at is null for share nowait;
 if not found or o.status in ('finalizado','cancelado') then return false; end if;
 select * into cliente from pcm.clientes where id=v.cliente_id and ativo and deleted_at is null and auvo_id>0 for share nowait;if not found then return false;end if;
 select * into tipo from pcm.tipos_tarefa where id=o.tipo_tarefa_id and ativo and deleted_at is null and auvo_id>0 for share nowait;if not found then return false;end if;
 despacho:=jsonb_build_object('clienteId',cliente.id,'clienteAuvoId',cliente.auvo_id::text,'tipoTarefaId',tipo.id,'tipoTarefaAuvoId',tipo.auvo_id::text,'titulo',o.titulo,'descricao',o.descricao,'prioridade',o.prioridade);
 if t.despacho is distinct from despacho then return false;end if;
 perform 1 from pcm.visita_ordens_servico where visita_id=v.id and os_id=o.id and cliente_id=v.cliente_id and encerrado_em is null for share nowait;
 if not found or not pcm.sso_conteudo_basico_conferido(v.id,o.id) then return false; end if;
 if (t.operacao='criar' and o.auvo_task_id is not null) or (t.operacao='atualizar' and o.auvo_task_id::text is distinct from t.tarefa_id) then return false; end if;
 select * into c from pcm.visita_confirmacoes where visita_id=v.id and cliente_id=v.cliente_id and revisao=v.revisao;
 if not found then return false; end if;
 select * into b from pcm.os_rotina_vinculos_explicitos where os_id=o.id and cliente_id=v.cliente_id;
 if not found then return false; end if;
 select * into ev from pcm.os_rotina_vinculo_eventos where os_id=o.id order by revisao desc limit 1;
 if ev.acao='invalidar' then return false; end if;
 v_revisao_vinculo:=coalesce(ev.revisao,1);
 if v_revisao_vinculo=1 then
  esperada:=jsonb_build_object('osId',b.os_id,'ocorrenciaLegadaId',b.ocorrencia_legada_id,'ocorrenciaPreparadaId',b.ocorrencia_preparada_id,
   'planoId',b.plano_id,'versaoId',b.versao_id,'rotinaId',b.rotina_id,'alvoTipo',b.alvo_tipo,'alvoId',b.alvo_id);snap:=b.rotina_snapshot;
 else esperada:=ev.previa;snap:=ev.rotina_snapshot;end if;
 select jsonb_build_object('osId',o.id,'ocorrenciaLegadaId',o.ocorrencia_preventiva_id,'ocorrenciaPreparadaId',oc.id,'planoId',oc.plano_id,
   'versaoId',oc.versao_id,'rotinaId',oc.rotina_id,'alvoTipo',oc.alvo_tipo,'alvoId',oc.alvo_id),versao.snapshot
  into atual,esperado from pcm.ocorrencias_rotina_vinculos ponte join pcm.ocorrencias_rotina_preparadas oc on oc.id=ponte.ocorrencia_preparada_id
   join pcm.planos_manutencao plano on plano.id=oc.plano_id and plano.cliente_id=v.cliente_id
   join pcm.plano_versoes versao on versao.id=oc.versao_id and versao.plano_id=plano.id and versao.estado='aprovado'
  where ponte.ocorrencia_legada_id=o.ocorrencia_preventiva_id for share of ponte,oc,plano,versao nowait;
 if not found or atual is distinct from esperada or jsonb_typeof(esperado->'rotinas') is distinct from 'array' then return false; end if;
 select count(*),min(item::text)::jsonb into qtd,atual from jsonb_array_elements(esperado->'rotinas') item where item->>'id'=esperada->>'rotinaId';
 if qtd<>1 or atual is distinct from snap or not exists(select 1 from pcm.os_rotina_conferencias x where x.os_id=o.id and x.cliente_id=v.cliente_id
  and x.visita_id=v.id and x.revisao_visita=v.revisao-1 and x.revisao_vinculo=v_revisao_vinculo and x.previa=esperada and x.criado_em<=c.confirmado_em) then return false; end if;
 if coalesce(snap->'alvo'->>'id','') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then return false; end if;
 alvo_id:=(snap->'alvo'->>'id')::uuid;alvo_tipo:=snap->'alvo'->>'tipo';
 if alvo_tipo='sistema' then select auvo_equipment_id into alvo from pcm.sistemas where id=alvo_id and cliente_id=v.cliente_id and ativo and deleted_at is null for share nowait;
 elsif alvo_tipo='componente' then
  select * into e from pcm.equipamentos where id=alvo_id and client_id=v.cliente_id and ativo and deleted_at is null for share nowait;
  if not found then return false; end if;
  perform 1 from pcm.sso_politica_equipment_gate g where g.id and g.habilitado for share nowait;if not found then return false; end if;
  select * into m from pcm.sso_categoria_componente where componente_id=e.id and cliente_id=v.cliente_id for share nowait;
  if not found or m.texto_observado is distinct from e.categoria then return false; end if;
  perform 1 from pcm.equipamento_categorias where id=m.categoria_id and deleted_at is null for share nowait;if not found then return false; end if;
  select * into pol from pcm.sso_politica_equipment_categoria where categoria_id=m.categoria_id for share nowait;
  if not found or pol.equipamento_controlado is distinct from true then return false; end if;
  alvo:=e.auvo_equipment_id;if e.auvo_id is not null and e.auvo_id is distinct from alvo then return false; end if;
 else return false;end if;
 if alvo is null or alvo<=0 then return false; end if;
 if snap->>'questionario_id' is not null then
  if snap->>'questionario_id' !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then return false; end if;
  questionario_id:=(snap->>'questionario_id')::uuid;
  select * into q from pcm.questionarios where id=questionario_id and ativo and auvo_id>0 for share nowait;
  if not found or snap->'questionario'->>'auvo_id' is distinct from q.auvo_id::text then return false; end if;
 end if;
 select * into f from pcm.funcionarios where id=v.responsavel_id and ativo and deleted_at is null and auvo_user_id>0 for share nowait;
 if not found then return false; end if;
 esperado:=jsonb_build_object('tecnicoId',f.auvo_user_id::text,'inicio',to_char(v.inicio_em at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'),
  'alvoId',alvo::text,'questionarioId',case when questionario_id is null then null else q.auvo_id::text end);
 return t.esperado=esperado and t.questionario_obrigatorio=(questionario_id is not null);
exception when lock_not_available then return false;
end; $function$;

CREATE OR REPLACE FUNCTION pcm.sso_t24_listar_candidatas(p_ator_id uuid, p_cliente_id uuid, p_visita_id uuid, p_os_id uuid, p_apos uuid, p_limite integer)
 RETURNS TABLE(id uuid, revisao integer, estado text, elegivel_em timestamp with time zone)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if current_setting('transaction_isolation')<>'read committed' then raise exception 'isolamento_nao_suportado' using errcode='25001'; end if;
 if auth.uid() is null or auth.uid() is distinct from p_ator_id or p_cliente_id is null or p_visita_id is null or p_os_id is null
  or p_limite is null or p_limite not between 1 and 50 then raise exception 'parametros_invalidos' using errcode='22023'; end if;
 if not pg_catalog.pg_try_advisory_xact_lock_shared(pg_catalog.hashtextextended('sso-autorizacao-confirmacao-visita',0)) then raise exception 'autorizacao_em_alteracao' using errcode='55P03'; end if;
 perform 1 from pcm.sso_t24_diagnostico_gate g where g.id and g.habilitado for share;
 if not found then raise exception 'diagnostico_desabilitado' using errcode='55000'; end if;
 if config.sso_autorizar_acao('visita.confirmar',p_cliente_id) is distinct from true then raise exception 'sem_acesso' using errcode='42501'; end if;
 perform 1 from pcm.visitas v where v.id=p_visita_id and v.cliente_id=p_cliente_id for share;
 if not found then raise exception 'origem_indisponivel' using errcode='42501'; end if;
 perform 1 from pcm.ordens_servico o where o.id=p_os_id and o.client_id=p_cliente_id and o.deleted_at is null for share;
 if not found or config.sso_autorizar_acao('visita.confirmar',p_cliente_id) is distinct from true then raise exception 'origem_indisponivel' using errcode='42501'; end if;
 return query select t.id,t.revisao_visita,t.estado,t.elegivel_em from pcm.sso_t24_tentativas t
  where t.cliente_id=p_cliente_id and t.visita_id=p_visita_id and t.os_id=p_os_id and (p_apos is null or t.id>p_apos) order by t.id limit p_limite;
end; $function$;

CREATE OR REPLACE FUNCTION pcm.sso_tecnicos_despesa_visita(p_cliente_id uuid, p_visita_id uuid, p_apos uuid DEFAULT NULL::uuid)
 RETURNS TABLE(id uuid, nome text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if auth.uid() is null or p_cliente_id is null or p_visita_id is null
    or config.sso_autorizar_acao('despesa_visita.gerir', p_cliente_id) is not true
    or not exists (select 1 from pcm.visitas v where v.id = p_visita_id and v.cliente_id = p_cliente_id) then
    raise exception 'visita_nao_encontrada_ou_sem_acesso' using errcode = '42501'; end if;
  if not coalesce((select g.habilitado from pcm.sso_resumo_despesa_gate g where g.id), false) then raise exception 'relatorio_indisponivel' using errcode = '55000'; end if;
  return query select e.id, f.nome from pcm.visita_equipes e join pcm.funcionarios f on f.id = e.funcionario_id
    where e.cliente_id = p_cliente_id and e.visita_id = p_visita_id and e.encerrado_em is null
      and (p_apos is null or e.id > p_apos) order by e.id limit 20;
end;
$function$;

grant execute on function pcm.sso_historico_retirada_composicao(uuid,uuid,integer) to authenticated;

grant execute on function pcm.sso_chamados_para_backlog(uuid,uuid,integer) to authenticated;

grant execute on function pcm.sso_consultar_suspensao_chamado(uuid) to authenticated;

grant execute on function pcm.sso_prever_devolucao_backlog(uuid,uuid,integer) to authenticated;

grant execute on function pcm.sso_itens_para_vinculo_backlog(uuid,text,uuid,integer) to authenticated;
end;
$migration$;
