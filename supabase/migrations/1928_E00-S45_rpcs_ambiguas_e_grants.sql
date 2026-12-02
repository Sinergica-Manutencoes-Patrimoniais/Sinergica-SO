-- E00-S45 — defeitos A e B da execução local do caderno do Fabrício (2026-12-01). ADR-1712.
--
-- A) 42702 "column reference … is ambiguous" em execução. Em PL/pgSQL, as colunas de
--    `returns table(id …)` são variáveis; uma consulta sem qualificação que cite a coluna homônima
--    de uma tabela (`select habilitado from pcm.X_gate where id`, `… where id = p_lote_id`) não
--    compila e a RPC responde 400 sempre que chega àquele comando. O erro só aparece em execução
--    (a criação aceita), por isso passou por gate e pgTAP de privilégio. Correção função a função,
--    qualificando a referência com alias — NÃO `#variable_conflict use_column` em massa: em
--    sso_listar_destinos_chamado_campo a intenção era a VARIÁVEL `origem` (o Chamado de origem),
--    não a coluna `pcm.chamados.origem`; ela passa a se chamar v_origem.
--    14 funções redefinidas: 11 das 13 RPCs do relatório + 3 internas de que elas dependem
--    (sso_listar_fotos_cadastrais_grupo, sso_listar_documentos_levantamento,
--    sso_listar_fotos_staging_grupo). As outras 2 do relatório só repassam e não são redefinidas:
--    sso_listar_fotos_cadastrais_grupo_v2 (`sql`, lê a interna) e
--    sso_documentos_levantamento_autorizados (plpgsql sem referência ambígua própria). Corpo
--    idêntico ao vigente (pg_get_functiondef da main) salvo a qualificação; `create or replace`
--    preserva dono e ACL.
--
-- B) 42501 "permission denied for function": 5 RPCs chamadas por telas vivas sem `execute` para
--    authenticated + sso_saidas_para_conferencia (segundo passo da mesma tela ConferirEstornos,
--    mesmo defeito) = 6 GRANTs. Todas checam a capacidade no próprio corpo
--    (config.sso_autorizar_acao) antes de ler; anon/public seguem revogados. Substitui em parte os
--    ADRs 0218, 0232, 1050, 0147 e 0181 (ver ADR-1712). pgTAP positivo e negativo em
--    supabase/tests/E00-S45_rpcs_ambiguas_e_grants.test.sql.
--
-- Gate da classe: scripts/check-rpcs-sso.mjs (plpgsql_check 42702 + `.rpc()` do front sem
-- execute para authenticated), com baseline que só encolhe.

CREATE OR REPLACE FUNCTION pcm.sso_historico_resolucao_ativo(p_cliente_id uuid, p_alvo_tipo text, p_alvo_id uuid, p_antes timestamp with time zone, p_antes_id uuid, p_limite integer)
 RETURNS TABLE(id uuid, pendencia_id uuid, revisao integer, decisao text, motivo text, ator_id uuid, ocorrido_em timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not coalesce((select g.habilitado from pcm.sso_historico_resolucao_ativo_gate g where g.id),false) then raise exception 'historico_desabilitado' using errcode='55000'; end if;
  if auth.uid() is null or p_cliente_id is null or p_alvo_tipo is null or p_alvo_tipo not in ('sistema','componente','grupo') or p_alvo_id is null or p_limite is null or p_limite not between 1 and 100 or ((p_antes is null)<>(p_antes_id is null)) then raise exception 'parametros_invalidos' using errcode='22023'; end if;
  if config.sso_autorizar_acao('execucao.validar',p_cliente_id) is not true then raise exception 'sem_acesso' using errcode='42501'; end if;
  return query select d.id,d.pendencia_id,d.revisao,d.decisao,d.motivo,d.ator_id,d.ocorrido_em from pcm.sso_pendencias_decisoes d join pcm.sso_pendencias_tecnicas p on p.id=d.pendencia_id where p.cliente_id=p_cliente_id and p.alvo_tipo=p_alvo_tipo and p.alvo_id=p_alvo_id and d.decisao in ('resolvida','reaberta') and (p_antes is null or (d.ocorrido_em,d.id)<(p_antes,p_antes_id)) order by d.ocorrido_em desc,d.id desc limit p_limite;
end;
$function$;

CREATE OR REPLACE FUNCTION pcm.sso_listar_evidencias_resolucao(p_pendencia_id uuid, p_revision integer, p_apos uuid, p_limite integer)
 RETURNS TABLE(id uuid, tipo text, referencia text, descricao text, os_id uuid, criado_em timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_p pcm.sso_pendencias_tecnicas%rowtype;
begin
  if not coalesce((select g.habilitado from pcm.sso_resolucao_pendencia_gate g where g.id),false) or not coalesce((select g.habilitado from pcm.sso_pendencias_gate g where g.id),false) then raise exception 'resolucao_desabilitada' using errcode='55000'; end if;
  if auth.uid() is null or p_pendencia_id is null or p_revision is null or p_revision<1 or p_limite is null or p_limite not between 1 and 100 then raise exception 'parametros_invalidos' using errcode='22023'; end if;
  select pt.* into v_p from pcm.sso_pendencias_tecnicas pt where pt.id=p_pendencia_id;
  if not found or config.sso_autorizar_acao('execucao.validar',v_p.cliente_id) is not true then raise exception 'sem_acesso' using errcode='42501'; end if;
  if v_p.revisao<>p_revision then raise exception 'revisao_obsoleta' using errcode='40001'; end if;
  return query select e.id,e.tipo,e.referencia,e.descricao,o.id,e.criado_em from pcm.sso_backlog_parcelas b join pcm.sso_atribuicoes_parcela a on a.parcela_id=b.parcela_id and a.cliente_id=b.cliente_id and a.chamado_id=b.chamado_id join pcm.ordens_servico o on o.id=a.os_id and o.client_id=b.cliente_id and o.chamado_id=b.chamado_id and o.deleted_at is null and o.status='finalizado' join pcm.retorno_os_preparado r on r.os_id=o.id and r.cliente_id=v_p.cliente_id join pcm.retorno_evidencias_declaradas e on e.retorno_id=r.id and e.criado_em>v_p.criado_em
    where b.pendencia_id=v_p.id and b.cliente_id=v_p.cliente_id and (p_apos is null or e.id>p_apos) and (select count(*) from pcm.decisoes_validacao_os d where d.retorno_id=r.id and d.created_at=(select max(x.created_at) from pcm.decisoes_validacao_os x where x.retorno_id=r.id))=1 and (select d.decisao from pcm.decisoes_validacao_os d where d.retorno_id=r.id order by d.created_at desc limit 1)='aprovar' order by e.id limit p_limite;
end;
$function$;

CREATE OR REPLACE FUNCTION pcm.sso_listar_evidencias_origem_pendencia(p_pendencia_id uuid, p_antes integer, p_limite integer)
 RETURNS TABLE(id uuid, revisao integer, mime_declarado text, justificativa text, ator_id uuid, criado_em timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_p pcm.sso_pendencias_tecnicas%rowtype;
begin
 if not coalesce((select g.habilitado from pcm.sso_evidencia_origem_pendencia_gate g where g.id),false) or not coalesce((select g.habilitado from pcm.validacao_os_gate g where g.id),false) or not coalesce((select g.habilitado from pcm.sso_upload_evidencia_resposta_gate g where g.id),false) then raise exception 'evidencia_desabilitada' using errcode='55000'; end if;
 if auth.uid() is null or p_pendencia_id is null or p_limite is null or p_limite not between 1 and 100 or (p_antes is not null and p_antes<1) then raise exception 'parametros_invalidos' using errcode='22023'; end if;
 select pt.* into v_p from pcm.sso_pendencias_tecnicas pt where pt.id=p_pendencia_id;
 if not found or config.sso_autorizar_acao('execucao.validar',v_p.cliente_id) is not true then raise exception 'sem_acesso' using errcode='42501'; end if;
 return query select e.id,e.revisao,e.mime_declarado,e.justificativa,e.ator_id,e.criado_em
 from pcm.sso_uploads_evidencia_resposta e join pcm.respostas_os_preparadas resp on resp.id=e.resposta_id and resp.retorno_id=e.retorno_id
 join pcm.retorno_os_preparado r on r.id=e.retorno_id and r.cliente_id=v_p.cliente_id and r.os_id=v_p.os_id
 join pcm.ordens_servico os on os.id=r.os_id and os.client_id=r.cliente_id and os.deleted_at is null
 join storage.objects o on o.id=e.objeto_id and o.name=e.caminho and o.bucket_id='sso-retorno-evidencias' and split_part(o.name,'/',1)=r.cliente_id::text and split_part(o.name,'/',2)=r.id::text and o.metadata->>'mimetype'=e.mime_declarado
 join storage.buckets bucket on bucket.id=o.bucket_id and bucket.public is false
 where e.resposta_id=v_p.resposta_id and e.retorno_id=v_p.retorno_id and (p_antes is null or e.revisao<p_antes) order by e.revisao desc limit p_limite;
end; $function$;

CREATE OR REPLACE FUNCTION pcm.sso_listar_itens_aptidao_chamado(p_cliente_id uuid, p_chamado_id uuid, p_tipo text, p_apos uuid, p_limite integer)
 RETURNS TABLE(id uuid, descricao text, situacao text, referencia_os uuid, diagnostico text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_legado uuid;
begin
 if not coalesce((select g.habilitado from pcm.chamado_os_gate g where g.id),false) or not coalesce((select g.habilitado from pcm.sso_encerramento_chamado_gate g where g.id),false) then raise exception 'diagnostico_chamado_bloqueado' using errcode='55000'; end if;
 if auth.uid() is null or config.sso_autorizar_acao('chamado.encerrar',p_cliente_id) is distinct from true or not exists(select 1 from pcm.chamados c where c.id=p_chamado_id and c.cliente_id=p_cliente_id and c.deleted_at is null) then raise exception 'sem_acesso' using errcode='42501'; end if;
 v_legado:=pcm.sso_exigir_vinculo_chamado_consistente(p_cliente_id,p_chamado_id);
 if p_tipo is null or p_tipo not in ('parcela','continuacao','os') or p_limite is null or p_limite not between 1 and 100 then raise exception 'consulta_invalida' using errcode='22023'; end if;
 if p_tipo='parcela' then
  return query select p.id,p.descricao,p.situacao,o.id,case when p.situacao<>'atendida' then 'parcela_pendente' when o.id is null then 'os_ausente_ou_inconsistente' when o.status<>'finalizado' then 'os_nao_finalizada' else 'atendida_por_os_finalizada' end from pcm.chamado_escopo_parcelas p left join pcm.ordens_servico o on o.id=p.os_atendimento_id and (o.chamado_id=p_chamado_id or (o.id=v_legado and o.chamado_id is null)) and o.client_id=p_cliente_id and o.deleted_at is null where p.chamado_id=p_chamado_id and (p_apos is null or p.id>p_apos) order by p.id limit p_limite;
 elsif p_tipo='continuacao' then
  return query select c.id,c.descricao_restante,c.situacao,o.id,case when c.situacao='pendente' then 'decisao_pendente' when c.situacao='executada' and o.id is null then 'os_continuacao_ausente_ou_inconsistente' when c.situacao='executada' and o.status<>'finalizado' then 'os_continuacao_nao_finalizada' else 'decisao_registrada' end from pcm.chamado_continuacoes_propostas c left join pcm.ordens_servico o on o.id=c.os_continuacao_id and (o.chamado_id=p_chamado_id or (o.id=v_legado and o.chamado_id is null)) and o.client_id=p_cliente_id and o.deleted_at is null where c.chamado_id=p_chamado_id and (p_apos is null or c.id>p_apos) order by c.id limit p_limite;
 else
  return query select o.id,null::text,o.status,o.id,case when o.status='finalizado' then 'finalizada' else 'nao_finalizada' end from pcm.ordens_servico o where (o.chamado_id=p_chamado_id or (o.id=v_legado and o.chamado_id is null)) and o.client_id=p_cliente_id and o.deleted_at is null and (p_apos is null or o.id>p_apos) order by o.id limit p_limite;
 end if;
end; $function$;

CREATE OR REPLACE FUNCTION pcm.sso_listar_destinos_chamado_campo(p_ator_id uuid, p_cliente_id uuid, p_os_id uuid, p_apos uuid, p_limite integer)
 RETURNS TABLE(chamado_id uuid, numero text, titulo text, revisao bigint)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_origem uuid;
begin
  if auth.uid() is null or auth.uid() is distinct from p_ator_id or p_cliente_id is null or p_os_id is null or p_limite is null or p_limite not between 1 and 50 then raise exception 'parametros_invalidos' using errcode='22023'; end if;
  if not pg_catalog.pg_try_advisory_xact_lock_shared(pg_catalog.hashtextextended('sso-autorizacao-confirmacao-visita',0)) then raise exception 'autorizacao_em_alteracao' using errcode='55P03'; end if;
  perform 1 from pcm.sso_uniao_chamado_campo_gate g where g.id and g.habilitado for share;
  if not found then raise exception 'uniao_desabilitada' using errcode='55000'; end if;
  if config.sso_autorizar_acao('execucao.validar',p_cliente_id) is distinct from true or config.sso_autorizar_acao('chamado.escopo.gerir',p_cliente_id) is distinct from true then raise exception 'sem_acesso' using errcode='42501'; end if;
  select p.chamado_id into v_origem from pcm.sso_origem_campo_processamentos p join pcm.ordens_servico o on o.id=p.os_id and o.client_id=p.cliente_id and o.chamado_id=p.chamado_id and o.deleted_at is null where p.os_id=p_os_id and p.cliente_id=p_cliente_id and p.provisorio;
  if v_origem is null then raise exception 'origem_indisponivel' using errcode='42501'; end if;
  return query select c.id,c.numero,c.titulo,c.sso_revisao from pcm.chamados c where c.cliente_id=p_cliente_id and c.id<>v_origem and c.deleted_at is null
    and c.status in ('aberto','convertido_os') and c.sso_encerrado_em is null and (p_apos is null or c.id>p_apos) order by c.id limit p_limite;
end; $function$;

CREATE OR REPLACE FUNCTION comercial.sso_listar_fontes_aquisicao(p_ator_id uuid, p_cliente_id uuid, p_lista_id uuid, p_apos uuid, p_limite integer)
 RETURNS TABLE(id uuid, lista_revisao integer, tipo text, descricao text, valor_centavos bigint, criado_em timestamp with time zone)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if current_setting('transaction_isolation')<>'read committed' then raise exception 'isolamento_nao_suportado' using errcode='25001'; end if;
 if auth.uid() is null or auth.uid() is distinct from p_ator_id or p_cliente_id is null or p_lista_id is null or p_limite is null or p_limite not between 1 and 100 then raise exception 'parametros_invalidos' using errcode='22023'; end if;
 if not pg_catalog.pg_try_advisory_xact_lock_shared(pg_catalog.hashtextextended('sso-autorizacao-confirmacao-visita',0)) then raise exception 'autorizacao_em_alteracao' using errcode='55P03'; end if;
 perform 1 from comercial.sso_fonte_aquisicao_gate g where g.id and g.habilitado for share;
 if not found then raise exception 'fonte_aquisicao_desabilitada' using errcode='55000'; end if;
 if config.sso_autorizar_acao('material.gerir',p_cliente_id) is distinct from true or config.sso_autorizar_acao('orcamento.emitir',p_cliente_id) is distinct from true
   or config.sso_autorizar_acao('custo.ler',p_cliente_id) is distinct from true then raise exception 'sem_acesso' using errcode='42501'; end if;
 perform 1 from pcm.listas_materiais l join pcm.ordens_servico os on os.id=l.ordem_servico_id and os.client_id=l.cliente_id and os.deleted_at is null
   where l.id=p_lista_id and l.cliente_id=p_cliente_id and l.responsavel='sinergica' for share of l,os;
 if not found then raise exception 'lista_indisponivel' using errcode='42501'; end if;
 return query select f.id,f.lista_revisao,f.tipo,f.descricao,f.valor_centavos,f.criado_em
   from comercial.sso_fontes_custo_aquisicao f where f.cliente_id=p_cliente_id and f.lista_id=p_lista_id and not exists(select 1 from comercial.sso_retificacoes_fonte_aquisicao r where r.fonte_anterior_id=f.id) and (p_apos is null or f.id>p_apos) order by f.id limit p_limite;
end; $function$;

CREATE OR REPLACE FUNCTION pcm.sso_consultar_lote_recebido(p_ator_id uuid, p_cliente_id uuid, p_lote_id uuid)
 RETURNS TABLE(id uuid, origem text, chave_origem text, revisao integer, criado_em timestamp with time zone)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if pg_catalog.current_setting('transaction_isolation')<>'read committed' then raise exception 'isolamento_nao_suportado' using errcode='25001'; end if;
  if auth.uid() is null or auth.uid() is distinct from p_ator_id or p_cliente_id is null or p_lote_id is null then raise exception 'parametros_invalidos' using errcode='22023'; end if;
  if not pg_catalog.pg_try_advisory_xact_lock_shared(pg_catalog.hashtextextended('sso-autorizacao-confirmacao-visita',0)) then raise exception 'autorizacao_em_alteracao' using errcode='55P03'; end if;
  perform 1 from pcm.sso_consulta_lote_recebido_gate g where g.id and g.habilitado for share;
  if not found then raise exception 'consulta_desabilitada' using errcode='55000'; end if;
  if config.sso_autorizar_acao('cadastro.gerir',p_cliente_id) is distinct from true then raise exception 'levantamento_nao_encontrado_ou_sem_acesso' using errcode='42501'; end if;
  return query select b.id,b.origem,b.chave_origem,b.revisao,b.criado_em from pcm.sso_levantamentos b where b.id=p_lote_id and b.cliente_id=p_cliente_id;
  if not found then raise exception 'levantamento_nao_encontrado_ou_sem_acesso' using errcode='42501'; end if;
end; $function$;

CREATE OR REPLACE FUNCTION pcm.sso_listar_documentos_levantamento(p_lote_id uuid, p_chave text, p_apos uuid, p_limite integer)
 RETURNS TABLE(id uuid, titulo text, criado_em timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_cliente uuid;
begin
  if not coalesce((select g.habilitado from pcm.sso_documentos_levantamento_gate g where g.id),false) then raise exception 'documentos_desabilitados' using errcode='55000'; end if;
  if auth.uid() is null or p_lote_id is null or p_chave is null or length(btrim(p_chave)) not between 1 and 200 or p_limite is null or p_limite not between 1 and 100 then raise exception 'parametros_invalidos' using errcode='22023'; end if;
  select l.cliente_id into v_cliente from pcm.sso_levantamentos l where l.id=p_lote_id;
  if v_cliente is null or config.sso_autorizar_acao('cadastro.aprovar',v_cliente) is not true then raise exception 'sem_acesso' using errcode='42501'; end if;
  return query select d.id,d.titulo,d.criado_em from pcm.sso_documentos_levantamento d where d.cliente_id=v_cliente and d.lote_id=p_lote_id and d.linha_chave=p_chave and (p_apos is null or d.id>p_apos) order by d.id limit p_limite;
end;
$function$;

CREATE OR REPLACE FUNCTION pcm.sso_listar_conferencias_levantamento(p_lote_id uuid, p_chave_linha text, p_apos_revision integer, p_limite integer)
 RETURNS TABLE(id uuid, revisao_lote integer, observacao text, ator_id uuid, criado_em timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_cliente uuid;
begin
  select l.cliente_id into v_cliente from pcm.sso_levantamentos l where l.id = p_lote_id;
  if v_cliente is null or not config.sso_autorizar_acao('cadastro.aprovar', v_cliente) then
    raise exception 'levantamento_nao_encontrado_ou_sem_acesso' using errcode = '42501';
  end if;
  if p_limite is null or p_limite not between 1 and 100 or p_chave_linha is null
    or length(btrim(p_chave_linha)) not between 1 and 200 or (p_apos_revision is not null and p_apos_revision < 0) then
    raise exception 'paginacao_invalida' using errcode = '22023';
  end if;
  return query select c.id, c.revisao_lote, c.observacao, c.ator_id, c.criado_em
    from pcm.sso_levantamento_conferencias c where c.lote_id = p_lote_id and c.chave_linha = p_chave_linha
    and (p_apos_revision is null or c.revisao_lote > p_apos_revision) order by c.revisao_lote limit p_limite;
end;
$function$;

CREATE OR REPLACE FUNCTION pcm.sso_listar_fotos_cadastrais_grupo(p_ator uuid, p_cliente uuid, p_grupo uuid, p_apos uuid, p_limite integer)
 RETURNS TABLE(id uuid, criado_em timestamp with time zone)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if pg_catalog.current_setting('transaction_isolation')<>'read committed' then raise exception 'isolamento_nao_suportado' using errcode='25001'; end if;
 if auth.uid() is distinct from p_ator or p_ator is null or p_cliente is null or p_grupo is null or p_limite is null or p_limite not between 1 and 100 then raise exception 'parametros_invalidos' using errcode='22023'; end if;
 if not pg_catalog.pg_try_advisory_xact_lock_shared(pg_catalog.hashtextextended('sso-autorizacao-confirmacao-visita',0)) then raise exception 'autorizacao_em_alteracao' using errcode='55P03'; end if;
 perform 1 from pcm.sso_foto_cadastral_grupo_leitura_gate g where g.id and g.habilitado for share;
 if not found then raise exception 'fotos_desabilitadas' using errcode='55000'; end if;
 perform 1 from pcm.sso_grupo_fotos_gate g where g.id and g.habilitado for share;
 if not found then raise exception 'fotos_desabilitadas' using errcode='55000'; end if;
 if config.sso_autorizar_acao('cadastro.ler',p_cliente) is distinct from true and config.sso_autorizar_acao('cadastro.gerir',p_cliente) is distinct from true then raise exception 'sem_acesso' using errcode='42501'; end if;
 perform 1 from pcm.grupos_quantitativos g where g.id=p_grupo and g.cliente_id=p_cliente and g.ativo and g.deleted_at is null for share;
 if not found then raise exception 'sem_acesso' using errcode='42501'; end if;
 return query select f.id,f.criado_em from pcm.sso_grupo_fotos f where f.grupo_id=p_grupo and f.cliente_id=p_cliente and (p_apos is null or f.id>p_apos) order by f.id limit p_limite;
end; $function$;

CREATE OR REPLACE FUNCTION pcm.sso_listar_fotos_staging_grupo(p_grupo_id uuid, p_apos uuid, p_limite integer)
 RETURNS TABLE(id uuid, criado_em timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_cliente uuid;
begin
  if not coalesce((select g.habilitado from pcm.sso_foto_staging_grupo_gate g where g.id),false) or not coalesce((select g.habilitado from pcm.sso_fotos_levantamento_gate g where g.id),false) then raise exception 'fotos_desabilitadas' using errcode='55000'; end if;
  if auth.uid() is null or p_grupo_id is null or p_limite is null or p_limite not between 1 and 100 then raise exception 'parametros_invalidos' using errcode='22023'; end if;
  select g.cliente_id into v_cliente from pcm.grupos_quantitativos g where g.id=p_grupo_id and g.ativo and g.deleted_at is null;
  if v_cliente is null or (config.sso_autorizar_acao('cadastro.ler',v_cliente) is not true and config.sso_autorizar_acao('cadastro.gerir',v_cliente) is not true) then raise exception 'sem_acesso' using errcode='42501'; end if;
  return query select x.id,x.criado_em from pcm.sso_foto_staging_grupo x join lateral (select d.decisao from pcm.sso_decisoes_foto_levantamento d where d.foto_id=x.foto_id order by d.revisao desc limit 1) u on u.decisao='aceita'
    where x.grupo_id=p_grupo_id and x.cliente_id=v_cliente and (p_apos is null or x.id>p_apos) order by x.id limit p_limite;
end;
$function$;

CREATE OR REPLACE FUNCTION pcm.sso_listar_fotos_staging_grupo_mediado(p_ator_id uuid, p_cliente_id uuid, p_grupo_id uuid, p_apos uuid, p_limite integer)
 RETURNS TABLE(id uuid, criado_em timestamp with time zone)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if pg_catalog.current_setting('transaction_isolation')<>'read committed' then raise exception 'isolamento_nao_suportado' using errcode='25001'; end if;
 if auth.uid() is null or auth.uid() is distinct from p_ator_id or p_cliente_id is null or p_grupo_id is null
   or p_limite is null or p_limite not between 1 and 100 then raise exception 'parametros_invalidos' using errcode='22023'; end if;
 if not pg_catalog.pg_try_advisory_xact_lock_shared(pg_catalog.hashtextextended('sso-autorizacao-confirmacao-visita',0)) then
   raise exception 'autorizacao_em_alteracao' using errcode='55P03'; end if;
 perform 1 from pcm.sso_foto_staging_grupo_gate g where g.id and g.habilitado for share;
 if not found then raise exception 'fotos_desabilitadas' using errcode='55000'; end if;
 perform 1 from pcm.sso_fotos_levantamento_gate g where g.id and g.habilitado for share;
 if not found then raise exception 'fotos_desabilitadas' using errcode='55000'; end if;
 if config.sso_autorizar_acao('cadastro.ler',p_cliente_id) is distinct from true
   and config.sso_autorizar_acao('cadastro.gerir',p_cliente_id) is distinct from true then raise exception 'sem_acesso' using errcode='42501'; end if;
 perform 1 from pcm.grupos_quantitativos g where g.id=p_grupo_id and g.cliente_id=p_cliente_id and g.ativo and g.deleted_at is null for share;
 if not found then raise exception 'sem_acesso' using errcode='42501'; end if;
 return query select * from pcm.sso_listar_fotos_staging_grupo(p_grupo_id,p_apos,p_limite);
end; $function$;

CREATE OR REPLACE FUNCTION pcm.sso_listar_fotos_verificadas_grupo(p_ator_id uuid, p_cliente_id uuid, p_grupo_id uuid, p_apos uuid, p_limite integer)
 RETURNS TABLE(id uuid, criado_em timestamp with time zone)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if pg_catalog.current_setting('transaction_isolation')<>'read committed' then raise exception 'isolamento_nao_suportado' using errcode='25001'; end if;
 if auth.uid() is null or auth.uid() is distinct from p_ator_id or p_cliente_id is null or p_grupo_id is null
   or p_limite is null or p_limite not between 1 and 100 then raise exception 'parametros_invalidos' using errcode='22023'; end if;
 if not pg_catalog.pg_try_advisory_xact_lock_shared(pg_catalog.hashtextextended('sso-autorizacao-confirmacao-visita',0)) then raise exception 'autorizacao_em_alteracao' using errcode='55P03'; end if;
 perform 1 from pcm.sso_foto_verificada_grupo_gate g where g.id and g.habilitado for share;
 if not found then raise exception 'fotos_desabilitadas' using errcode='55000'; end if;
 perform 1 from pcm.sso_ingestao_foto_gate g where g.id and g.habilitado for share;
 if not found then raise exception 'fotos_desabilitadas' using errcode='55000'; end if;
 perform 1 from pcm.sso_fotos_levantamento_gate g where g.id and g.habilitado for share;
 if not found then raise exception 'fotos_desabilitadas' using errcode='55000'; end if;
 if config.sso_autorizar_acao('cadastro.ler',p_cliente_id) is distinct from true
   and config.sso_autorizar_acao('cadastro.gerir',p_cliente_id) is distinct from true then raise exception 'sem_acesso' using errcode='42501'; end if;
 perform 1 from pcm.grupos_quantitativos g where g.id=p_grupo_id and g.cliente_id=p_cliente_id and g.ativo and g.deleted_at is null for share;
 if not found then raise exception 'sem_acesso' using errcode='42501'; end if;
 return query select v.id,v.criado_em from pcm.sso_foto_verificada_grupo v
   join pcm.sso_fotos_levantamento f on f.id=v.foto_id and f.cliente_id=v.cliente_id
   join pcm.sso_ingestao_foto_reservas r on r.foto_id=f.id and r.cliente_id=f.cliente_id and r.objeto_id=f.objeto_id and r.confirmado_em is not null
   join lateral (select d.decisao from pcm.sso_decisoes_foto_levantamento d where d.foto_id=f.id order by d.revisao desc limit 1) u on u.decisao='aceita'
   where v.grupo_id=p_grupo_id and v.cliente_id=p_cliente_id and (p_apos is null or v.id>p_apos)
     and not pcm.sso_foto_inadequada(f.id) and not exists(select 1 from pcm.sso_retiradas_anexo a where a.tipo='foto' and a.anexo_id=f.id)
   order by v.id limit p_limite;
end; $function$;

CREATE OR REPLACE FUNCTION pcm.sso_historico_codigo_grupo(p_cliente_id uuid, p_grupo_id uuid, p_apos timestamp with time zone, p_apos_id uuid, p_limite integer)
 RETURNS TABLE(id uuid, codigo text, atual boolean, ator_id uuid, criado_em timestamp with time zone)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if auth.uid() is null or p_cliente_id is null or p_grupo_id is null or p_limite is null or p_limite not between 1 and 100
    or (p_apos is null) <> (p_apos_id is null) then raise exception 'parametros_invalidos' using errcode = '22023'; end if;
  perform 1 from pcm.sso_historico_codigo_grupo_gate g where g.id and g.habilitado for share;
  if not found then raise exception 'consulta_desabilitada' using errcode = '55000'; end if;
  if config.sso_autorizar_acao('cadastro.ler', p_cliente_id) is not true or not exists
    (select 1 from pcm.grupos_quantitativos g where g.id = p_grupo_id and g.cliente_id = p_cliente_id and g.deleted_at is null) then
    raise exception 'sem_acesso' using errcode = '42501';
  end if;
  if not pg_catalog.pg_try_advisory_xact_lock_shared(pg_catalog.hashtextextended('sso-codigos-publicos', 0)) then
    raise exception 'codigo_em_alteracao' using errcode = '55P03';
  end if;
  return query select c.id, c.codigo, c.atual, c.ator_id, c.criado_em from pcm.sso_codigos_grupo_quantitativo c
    where c.cliente_id = p_cliente_id and c.grupo_id = p_grupo_id
      and (p_apos is null or (c.criado_em, c.id) < (p_apos, p_apos_id))
    order by c.criado_em desc, c.id desc limit p_limite;
end $function$;

-- B) concessões — só authenticated; a autorização real é a capacidade checada no corpo.
grant execute on function pcm.sso_contexto_vinculo_backlog(uuid) to authenticated;
grant execute on function pcm.sso_os_para_atribuicao_parcela(uuid, uuid, integer) to authenticated;
grant execute on function pcm.sso_catalogo_tecnicos_agenda(uuid, text, text, uuid, integer) to authenticated;
grant execute on function pcm.sso_consultar_rateio_despesa(uuid) to authenticated;
grant execute on function financeiro.sso_estornos_para_conferencia(uuid, uuid) to authenticated;
grant execute on function financeiro.sso_saidas_para_conferencia(uuid, uuid) to authenticated;
