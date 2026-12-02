-- E00-S45 — defeitos A (42702 em execução) e B (sem GRANT) do caderno do Fabrício, migration 1928.
--
-- Cobre as 13 RPCs do relatório (A) + as 6 do GRANT (B) = 19 chamadas com massa.
--
-- O erro de ambiguidade só existe em EXECUÇÃO: a função é criada sem erro e só falha quando o
-- comando ambíguo roda. Por isso cada RPC é CHAMADA aqui com dados reais até a linha que devolve
-- resultado (gates abertos dentro desta transação) e o resultado é conferido; a contraprova é o
-- mesmo chamado por um superadmin SEM concessão no Cliente → 42501 da checagem interna (não
-- "permission denied", que seria falta de GRANT).
--
-- Massa: inserida como postgres com session_replication_role = replica (sem triggers de negócio
-- nem FKs) — o alvo é a leitura, não as invariantes de escrita, que têm testes próprios. As
-- chamadas rodam como `authenticated`, com triggers e RLS normais. Fixtures sintéticas; rollback.
begin;
select plan(92);

-- ───────────────────────────── atores, Cliente e concessões ─────────────────────────────
insert into auth.users(id,instance_id,aud,role,email,encrypted_password,raw_app_meta_data,raw_user_meta_data,created_at,updated_at) values
 ('45000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000000','authenticated','authenticated','s45-u@test.local',crypt('x',gen_salt('bf')),'{}','{}',now(),now()),
 ('45000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000000','authenticated','authenticated','s45-v@test.local',crypt('x',gen_salt('bf')),'{}','{}',now(),now()),
 ('45000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000000','authenticated','authenticated','s45-gestor@test.local',crypt('x',gen_salt('bf')),'{}','{}',now(),now());
insert into config.usuarios(user_id,papel,nome,ativo) values
 ('45000000-0000-0000-0000-000000000001','superadmin','S45 com concessão',true),
 ('45000000-0000-0000-0000-000000000002','superadmin','S45 sem concessão',true),
 ('45000000-0000-0000-0000-000000000003','supervisor','S45 Gestor',true);
insert into config.usuario_modulos(user_id,modulo,nivel)
values ('45000000-0000-0000-0000-000000000003','pcm','escrita');
insert into pcm.clientes(id,nome,ativo,created_by) values ('45000000-0000-0000-0000-00000000000a','Cliente S45',true,'45000000-0000-0000-0000-000000000001');
insert into config.sso_concessoes(usuario_id,acao,cliente_id)
select '45000000-0000-0000-0000-000000000001', a, '45000000-0000-0000-0000-00000000000a'
  from unnest(array['execucao.validar','chamado.escopo.gerir','chamado.encerrar','material.gerir','orcamento.emitir','custo.ler',
                    'cadastro.gerir','cadastro.aprovar','cadastro.ler','capacidade.gerir','despesa_visita.gerir','faturavel.efetivar']) a;

-- todos os gates abertos, só nesta transação
set local session_replication_role = replica;
do $$ declare t regclass; begin
  for t in select a.attrelid::regclass from pg_attribute a join pg_attribute h on h.attrelid=a.attrelid and h.attname='habilitado' and not h.attisdropped
    join pg_class c on c.oid=a.attrelid join pg_namespace n on n.oid=c.relnamespace
    where a.attname='id' and a.atttypid='boolean'::regtype and not a.attisdropped and c.relkind='r' and c.relname like '%gate' and n.nspname in ('pcm','comercial','financeiro','config')
  loop execute format('update %s set habilitado=true', t); end loop;
end $$;

-- ───────────────────────────── massa (ids 45…) ─────────────────────────────
-- ch1 = Chamado com OS finalizada (o1) e OS aberta (o3); ch2 = Chamado provisório do Campo (o2)
insert into pcm.chamados(id,numero,cliente_id,titulo,status) values
 ('45000000-0000-0000-0000-0000000000c1','CH-S45-1','45000000-0000-0000-0000-00000000000a','Chamado destino','aberto'),
 ('45000000-0000-0000-0000-0000000000c2','CH-S45-2','45000000-0000-0000-0000-00000000000a','Chamado do Campo','aberto');
insert into pcm.ordens_servico(id,client_id,numero,titulo,categoria,created_by,status,chamado_id,updated_at) values
 ('45000000-0000-0000-0000-0000000000f1','45000000-0000-0000-0000-00000000000a','OS-S45-1','OS finalizada','corretiva','45000000-0000-0000-0000-000000000001','finalizado','45000000-0000-0000-0000-0000000000c1',now()),
 ('45000000-0000-0000-0000-0000000000f2','45000000-0000-0000-0000-00000000000a','OS-S45-2','OS do Campo','corretiva','45000000-0000-0000-0000-000000000001','solicitacao','45000000-0000-0000-0000-0000000000c2',now()),
 ('45000000-0000-0000-0000-0000000000f3','45000000-0000-0000-0000-00000000000a','OS-S45-3','OS aberta','corretiva','45000000-0000-0000-0000-000000000001','solicitacao','45000000-0000-0000-0000-0000000000c1',now());

-- Pendência técnica pd1 (origem: resposta resp1 do retorno r1 da OS o1), resolvida
insert into pcm.retorno_os_preparado(id,cliente_id,os_id,versao_id,rotina_id,chave_evento,origem) values
 ('45000000-0000-0000-0000-000000000101','45000000-0000-0000-0000-00000000000a','45000000-0000-0000-0000-0000000000f1','45000000-0000-0000-0000-000000000901','45000000-0000-0000-0000-000000000902','s45-evento','manual_declarado');
insert into pcm.respostas_os_preparadas(id,retorno_id,chave_pergunta,resultado,obrigatoria) values
 ('45000000-0000-0000-0000-000000000102','45000000-0000-0000-0000-000000000101','p1','nao_ok',true);
insert into pcm.sso_pendencias_tecnicas(id,cliente_id,resposta_id,retorno_id,os_id,rotina_id,alvo_tipo,alvo_id,pergunta,ocorrencia_id,criado_em) values
 ('45000000-0000-0000-0000-000000000103','45000000-0000-0000-0000-00000000000a','45000000-0000-0000-0000-000000000102','45000000-0000-0000-0000-000000000101','45000000-0000-0000-0000-0000000000f1','45000000-0000-0000-0000-000000000902','sistema','45000000-0000-0000-0000-000000000903','Extintor vencido?','45000000-0000-0000-0000-000000000904','2026-01-01');
insert into pcm.sso_pendencias_decisoes(pendencia_id,revisao,decisao,motivo,ator_id,request_id) values
 ('45000000-0000-0000-0000-000000000103',2,'resolvida','trocado','45000000-0000-0000-0000-000000000001','45000000-0000-0000-0000-000000000104');
-- parcela pa1 do Backlog atribuída à OS o1, com evidência declarada e validação aprovada
insert into pcm.sso_backlog_composicoes(id,cliente_id,alvo_tipo,alvo_id,criado_por) values
 ('45000000-0000-0000-0000-000000000201','45000000-0000-0000-0000-00000000000a','sistema','45000000-0000-0000-0000-000000000903','45000000-0000-0000-0000-000000000001');
insert into pcm.chamado_escopo_parcelas(id,chamado_id,descricao,created_by,situacao) values
 ('45000000-0000-0000-0000-000000000202','45000000-0000-0000-0000-0000000000c1','Trocar extintor','45000000-0000-0000-0000-000000000001','atendida'),
 ('45000000-0000-0000-0000-000000000203','45000000-0000-0000-0000-0000000000c1','Parcela sem OS','45000000-0000-0000-0000-000000000001','pendente');
insert into pcm.chamado_escopo_composicoes(chamado_id) values ('45000000-0000-0000-0000-0000000000c1');
insert into pcm.sso_backlog_parcelas(parcela_id,composicao_id,chamado_id,cliente_id,ator_id,request_id,payload,pendencia_id,origem) values
 ('45000000-0000-0000-0000-000000000202','45000000-0000-0000-0000-000000000201','45000000-0000-0000-0000-0000000000c1','45000000-0000-0000-0000-00000000000a','45000000-0000-0000-0000-000000000001','45000000-0000-0000-0000-000000000204','{}','45000000-0000-0000-0000-000000000103','pendencia_tecnica'),
 ('45000000-0000-0000-0000-000000000203','45000000-0000-0000-0000-000000000201','45000000-0000-0000-0000-0000000000c1','45000000-0000-0000-0000-00000000000a','45000000-0000-0000-0000-000000000001','45000000-0000-0000-0000-000000000205','{}',null,'chamado_devolvido');
insert into pcm.sso_atribuicoes_parcela(parcela_id,os_id,chamado_id,cliente_id,ator_id,request_id,payload) values
 ('45000000-0000-0000-0000-000000000202','45000000-0000-0000-0000-0000000000f1','45000000-0000-0000-0000-0000000000c1','45000000-0000-0000-0000-00000000000a','45000000-0000-0000-0000-000000000001','45000000-0000-0000-0000-000000000206','{}');
insert into pcm.retorno_evidencias_declaradas(id,retorno_id,revisao,tipo,referencia,descricao,request_id,ator_id) values
 ('45000000-0000-0000-0000-000000000207','45000000-0000-0000-0000-000000000101',1,'observacao','foto 1','Extintor trocado','45000000-0000-0000-0000-000000000208','45000000-0000-0000-0000-000000000001');
insert into pcm.decisoes_validacao_os(id,retorno_id,request_id,decisao,actor_id) values
 ('45000000-0000-0000-0000-000000000209','45000000-0000-0000-0000-000000000101','45000000-0000-0000-0000-00000000020a','aprovar','45000000-0000-0000-0000-000000000001');
-- evidência de origem da Pendência: upload da resposta resp1, objeto no bucket privado
insert into storage.objects(id,bucket_id,name,metadata) values
 ('45000000-0000-0000-0000-000000000301','sso-retorno-evidencias','45000000-0000-0000-0000-00000000000a/45000000-0000-0000-0000-000000000101/s45.jpg','{"mimetype":"image/jpeg"}');
insert into pcm.sso_uploads_evidencia_resposta(request_id,retorno_id,resposta_id,objeto_id,caminho,mime_declarado,revisao,justificativa,payload,ator_id) values
 ('45000000-0000-0000-0000-000000000302','45000000-0000-0000-0000-000000000101','45000000-0000-0000-0000-000000000102','45000000-0000-0000-0000-000000000301',
  '45000000-0000-0000-0000-00000000000a/45000000-0000-0000-0000-000000000101/s45.jpg','image/jpeg',1,'foto do defeito','{}','45000000-0000-0000-0000-000000000001');
-- Campo a conciliar: OS o2 provisória no Chamado ch2
insert into pcm.sso_origem_campo_processamentos(integracao,task_id,envelope_id,contrato_id,cliente_id,chamado_id,os_id,provisorio,motivo,projecao,resultado) values
 ('auvo',4500001,'45000000-0000-0000-0000-000000000401','45000000-0000-0000-0000-000000000402','45000000-0000-0000-0000-00000000000a','45000000-0000-0000-0000-0000000000c2','45000000-0000-0000-0000-0000000000f2',true,'sem chamado','{}','{}');
-- lista de materiais l1 da OS o1 com uma fonte de custo
insert into pcm.listas_materiais(id,cliente_id,ordem_servico_id,responsavel,texto_original,criado_por) values
 ('45000000-0000-0000-0000-000000000501','45000000-0000-0000-0000-00000000000a','45000000-0000-0000-0000-0000000000f1','sinergica','2 extintores','45000000-0000-0000-0000-000000000001');
insert into comercial.sso_fontes_custo_aquisicao(id,cliente_id,lista_id,os_id,lista_revisao,tipo,descricao,valor_centavos,request_id,ator_id,payload,resultado) values
 ('45000000-0000-0000-0000-000000000502','45000000-0000-0000-0000-00000000000a','45000000-0000-0000-0000-000000000501','45000000-0000-0000-0000-0000000000f1',1,'material','Extintor 6kg',15000,'45000000-0000-0000-0000-000000000503','45000000-0000-0000-0000-000000000001','{}','{}');
-- levantamento lt1, linha L1: documento, conferência e fotos
insert into pcm.sso_levantamentos(id,cliente_id,origem,chave_origem,conteudo,criado_por) values
 ('45000000-0000-0000-0000-000000000601','45000000-0000-0000-0000-00000000000a','planilha','s45-lote','{}','45000000-0000-0000-0000-000000000001');
insert into pcm.sso_documentos_levantamento(cliente_id,lote_id,linha_chave,objeto_id,titulo,ator_id,request_id) values
 ('45000000-0000-0000-0000-00000000000a','45000000-0000-0000-0000-000000000601','L1','45000000-0000-0000-0000-000000000602','Laudo','45000000-0000-0000-0000-000000000001','45000000-0000-0000-0000-000000000603');
insert into pcm.sso_levantamento_conferencias(lote_id,chave_linha,revisao_lote,observacao,ator_id) values
 ('45000000-0000-0000-0000-000000000601','L1',2,'conferido','45000000-0000-0000-0000-000000000001');
insert into pcm.grupos_quantitativos(id,cliente_id,local_id,categoria_id,nome,quantidade,created_by,updated_by) values
 ('45000000-0000-0000-0000-000000000701','45000000-0000-0000-0000-00000000000a','45000000-0000-0000-0000-000000000905','45000000-0000-0000-0000-000000000906','Luminárias S45',3,'45000000-0000-0000-0000-000000000001','45000000-0000-0000-0000-000000000001');
insert into pcm.sso_grupo_fotos(grupo_id,cliente_id,objeto_id,criado_por) values
 ('45000000-0000-0000-0000-000000000701','45000000-0000-0000-0000-00000000000a','45000000-0000-0000-0000-000000000702','45000000-0000-0000-0000-000000000001');
insert into pcm.sso_fotos_levantamento(id,cliente_id,lote_id,linha_chave,objeto_id,ator_id,request_id) values
 ('45000000-0000-0000-0000-000000000711','45000000-0000-0000-0000-00000000000a','45000000-0000-0000-0000-000000000601','L1','45000000-0000-0000-0000-000000000712','45000000-0000-0000-0000-000000000001','45000000-0000-0000-0000-000000000713'),
 ('45000000-0000-0000-0000-000000000721','45000000-0000-0000-0000-00000000000a','45000000-0000-0000-0000-000000000601','L1','45000000-0000-0000-0000-000000000722','45000000-0000-0000-0000-000000000001','45000000-0000-0000-0000-000000000723');
insert into pcm.sso_decisoes_foto_levantamento(foto_id,revisao,decisao,motivo,ator_id,request_id) values
 ('45000000-0000-0000-0000-000000000711',1,'aceita','nítida','45000000-0000-0000-0000-000000000001','45000000-0000-0000-0000-000000000714'),
 ('45000000-0000-0000-0000-000000000721',1,'aceita','nítida','45000000-0000-0000-0000-000000000001','45000000-0000-0000-0000-000000000724');
insert into pcm.sso_foto_staging_grupo(foto_id,grupo_id,cliente_id,decisao_revision,ator_id,request_id) values
 ('45000000-0000-0000-0000-000000000711','45000000-0000-0000-0000-000000000701','45000000-0000-0000-0000-00000000000a',1,'45000000-0000-0000-0000-000000000001','45000000-0000-0000-0000-000000000715');
insert into pcm.sso_ingestao_foto_reservas(request_id,ator_id,cliente_id,lote_id,linha_chave,digest,nome,foto_id,objeto_id,confirmado_em) values
 ('45000000-0000-0000-0000-000000000725','45000000-0000-0000-0000-000000000001','45000000-0000-0000-0000-00000000000a','45000000-0000-0000-0000-000000000601','L1',
  repeat('a',64),'s45-foto-verificada.jpg','45000000-0000-0000-0000-000000000721','45000000-0000-0000-0000-000000000722',now());
insert into pcm.sso_foto_verificada_grupo(request_id,foto_id,grupo_id,cliente_id,decisao_revision,ator_id,payload,resultado) values
 ('45000000-0000-0000-0000-000000000726','45000000-0000-0000-0000-000000000721','45000000-0000-0000-0000-000000000701','45000000-0000-0000-0000-00000000000a',1,'45000000-0000-0000-0000-000000000001','{}','{}');
insert into pcm.sso_codigos_grupo_quantitativo(grupo_id,cliente_id,codigo,request_id,ator_id) values
 ('45000000-0000-0000-0000-000000000701','45000000-0000-0000-0000-00000000000a','LUM-S45','45000000-0000-0000-0000-000000000731','45000000-0000-0000-0000-000000000001');
-- B: técnico, rateio de despesa, estorno faturável e saída realizada
insert into pcm.funcionarios(id,nome,ativo) values ('45000000-0000-0000-0000-000000000801','Técnico S45 Catálogo',true);
insert into pcm.visita_ordens_servico(id,visita_id,os_id,cliente_id,sequencia,created_by) values
 ('45000000-0000-0000-0000-000000000811','45000000-0000-0000-0000-000000000812','45000000-0000-0000-0000-0000000000f1','45000000-0000-0000-0000-00000000000a',1,'45000000-0000-0000-0000-000000000001');
insert into pcm.despesas_visita(id,visita_id,cliente_id,categoria_id,data,descricao,previsto_centavos,created_by) values
 ('45000000-0000-0000-0000-000000000813','45000000-0000-0000-0000-000000000812','45000000-0000-0000-0000-00000000000a','45000000-0000-0000-0000-000000000814','2026-11-01','Pedágio',1000,'45000000-0000-0000-0000-000000000001');
insert into pcm.despesa_visita_rateios(despesa_id,revisao,ator_id,request_id) values
 ('45000000-0000-0000-0000-000000000813',2,'45000000-0000-0000-0000-000000000001','45000000-0000-0000-0000-000000000815');
insert into pcm.despesa_visita_rateio_parcelas(despesa_id,revisao,vinculo_id,valor_centavos) values
 ('45000000-0000-0000-0000-000000000813',2,'45000000-0000-0000-0000-000000000811',1000);
insert into financeiro.itens_faturaveis(id,cliente_id,origem_tipo,origem_id,valor_original_centavos,competencia) values
 ('45000000-0000-0000-0000-000000000821','45000000-0000-0000-0000-00000000000a','os','45000000-0000-0000-0000-0000000000f1',5000,'2026-11-01');
insert into financeiro.sso_faturavel_estornos(id,alocacao_id,item_id,valor_centavos,motivo,revisao_item,ator_id,request_id) values
 ('45000000-0000-0000-0000-000000000822','45000000-0000-0000-0000-000000000823','45000000-0000-0000-0000-000000000821',5000,'cobrado em dobro',2,'45000000-0000-0000-0000-000000000001','45000000-0000-0000-0000-000000000824');
insert into financeiro.lancamentos(id,tipo,valor_centavos,data_competencia,categoria_id,status,data_pagamento,cliente_id,descricao) values
 ('45000000-0000-0000-0000-000000000825','saida',5000,'2026-11-01','45000000-0000-0000-0000-000000000826','realizado','2026-11-05','45000000-0000-0000-0000-00000000000a','Devolução S45');
set local session_replication_role = origin;

-- ───────────────────────────── B: privilégios ─────────────────────────────
select ok(has_function_privilege('authenticated',f,'execute') and not has_function_privilege('anon',f,'execute') and not has_function_privilege('public',f,'execute'),
          'B: '||f||' executável por authenticated, nunca por anon/public')
  from unnest(array['pcm.sso_contexto_vinculo_backlog(uuid)','pcm.sso_os_para_atribuicao_parcela(uuid,uuid,integer)',
    'pcm.sso_catalogo_tecnicos_agenda(uuid,text,text,uuid,integer)','pcm.sso_consultar_rateio_despesa(uuid)',
    'financeiro.sso_estornos_para_conferencia(uuid,uuid)','financeiro.sso_saidas_para_conferencia(uuid,uuid)']::regprocedure[]) f;

-- ───────────────────────────── chamadas com concessão (positivo) ─────────────────────────────
set local request.jwt.claims = '{"sub":"45000000-0000-0000-0000-000000000001","role":"authenticated","user_role":"superadmin"}';
set local role authenticated;

-- A
select is((select array_agg(decisao) from pcm.sso_historico_resolucao_ativo('45000000-0000-0000-0000-00000000000a','sistema','45000000-0000-0000-0000-000000000903',null,null,10)),
  array['resolvida'],'A: sso_historico_resolucao_ativo devolve a resolução do ativo');
select is((select array_agg(descricao) from pcm.sso_listar_evidencias_resolucao('45000000-0000-0000-0000-000000000103',1,null,10)),
  array['Extintor trocado'],'A: sso_listar_evidencias_resolucao devolve a evidência da OS aprovada');
select is((select array_agg(justificativa) from pcm.sso_listar_evidencias_origem_pendencia('45000000-0000-0000-0000-000000000103',null,10)),
  array['foto do defeito'],'A: sso_listar_evidencias_origem_pendencia devolve o upload da resposta');
select is((select array_agg(diagnostico order by id) from pcm.sso_listar_itens_aptidao_chamado('45000000-0000-0000-0000-00000000000a','45000000-0000-0000-0000-0000000000c1','os',null,10)),
  array['finalizada','nao_finalizada'],'A: sso_listar_itens_aptidao_chamado diagnostica as OS do Chamado');
select is((select array_agg(chamado_id) from pcm.sso_listar_destinos_chamado_campo('45000000-0000-0000-0000-000000000001','45000000-0000-0000-0000-00000000000a','45000000-0000-0000-0000-0000000000f2',null,10)),
  array['45000000-0000-0000-0000-0000000000c1'::uuid],'A: sso_listar_destinos_chamado_campo lista os destinos e exclui o Chamado de origem (variável, não a coluna origem)');
select is((select array_agg(descricao) from comercial.sso_listar_fontes_aquisicao('45000000-0000-0000-0000-000000000001','45000000-0000-0000-0000-00000000000a','45000000-0000-0000-0000-000000000501',null,10)),
  array['Extintor 6kg'],'A: sso_listar_fontes_aquisicao devolve a fonte de custo da lista');
select is((select array_agg(chave_origem) from pcm.sso_consultar_lote_recebido('45000000-0000-0000-0000-000000000001','45000000-0000-0000-0000-00000000000a','45000000-0000-0000-0000-000000000601')),
  array['s45-lote'],'A: sso_consultar_lote_recebido devolve o lote');
select is((select array_agg(titulo) from pcm.sso_documentos_levantamento_autorizados('45000000-0000-0000-0000-000000000601','L1',null,10)),
  array['Laudo'],'A: sso_documentos_levantamento_autorizados devolve o documento da linha');
select is((select array_agg(observacao) from pcm.sso_listar_conferencias_levantamento('45000000-0000-0000-0000-000000000601','L1',null,10)),
  array['conferido'],'A: sso_listar_conferencias_levantamento devolve a conferência da linha');
select is((select count(*)::int from pcm.sso_listar_fotos_cadastrais_grupo_v2('45000000-0000-0000-0000-000000000001','45000000-0000-0000-0000-00000000000a','45000000-0000-0000-0000-000000000701',null,10)),
  1,'A: sso_listar_fotos_cadastrais_grupo_v2 devolve a foto cadastral do Grupo');
select is((select count(*)::int from pcm.sso_listar_fotos_staging_grupo_mediado('45000000-0000-0000-0000-000000000001','45000000-0000-0000-0000-00000000000a','45000000-0000-0000-0000-000000000701',null,10)),
  1,'A: sso_listar_fotos_staging_grupo_mediado devolve a foto aceita em staging');
select is((select count(*)::int from pcm.sso_listar_fotos_verificadas_grupo('45000000-0000-0000-0000-000000000001','45000000-0000-0000-0000-00000000000a','45000000-0000-0000-0000-000000000701',null,10)),
  1,'A: sso_listar_fotos_verificadas_grupo devolve a foto verificada');
select is((select array_agg(codigo) from pcm.sso_historico_codigo_grupo('45000000-0000-0000-0000-00000000000a','45000000-0000-0000-0000-000000000701',null,null,10)),
  array['LUM-S45'],'A: sso_historico_codigo_grupo devolve o código do Grupo');
-- B
select is(pcm.sso_contexto_vinculo_backlog('45000000-0000-0000-0000-000000000201')->>'vinculado','false','B: sso_contexto_vinculo_backlog responde para quem tem as capacidades');
select is((select array_agg(numero) from pcm.sso_os_para_atribuicao_parcela('45000000-0000-0000-0000-000000000203',null,10)),
  array['OS-S45-3'],'B: sso_os_para_atribuicao_parcela lista a OS aberta do Chamado');
select is((select array_agg(nome) from pcm.sso_catalogo_tecnicos_agenda('45000000-0000-0000-0000-00000000000a','S45 Catálogo',null,null,10)),
  array['Técnico S45 Catálogo'],'B: sso_catalogo_tecnicos_agenda lista o técnico');
select is((select sum(valor_centavos)::bigint from pcm.sso_consultar_rateio_despesa('45000000-0000-0000-0000-000000000813')),
  1000::bigint,'B: sso_consultar_rateio_despesa devolve o rateio');
select is((select array_agg(id) from financeiro.sso_estornos_para_conferencia('45000000-0000-0000-0000-00000000000a',null)),
  array['45000000-0000-0000-0000-000000000822'::uuid],'B: sso_estornos_para_conferencia lista o estorno a conferir');
select is((select array_agg(descricao) from financeiro.sso_saidas_para_conferencia('45000000-0000-0000-0000-000000000822',null)),
  array['Devolução S45'],'B: sso_saidas_para_conferencia lista a saída de mesmo valor');

-- ───────────────────────────── contraprova: superadmin SEM concessão → 42501 interno ─────────────────────────────
set local request.jwt.claims = '{"sub":"45000000-0000-0000-0000-000000000002","role":"authenticated","user_role":"superadmin"}';
select throws_ok($$ select * from pcm.sso_historico_resolucao_ativo('45000000-0000-0000-0000-00000000000a','sistema','45000000-0000-0000-0000-000000000903',null,null,10) $$,'42501','sem_acesso','A: sso_historico_resolucao_ativo recusa sem concessão');
select throws_ok($$ select * from pcm.sso_listar_evidencias_resolucao('45000000-0000-0000-0000-000000000103',1,null,10) $$,'42501','sem_acesso','A: sso_listar_evidencias_resolucao recusa sem concessão');
select throws_ok($$ select * from pcm.sso_listar_evidencias_origem_pendencia('45000000-0000-0000-0000-000000000103',null,10) $$,'42501','sem_acesso','A: sso_listar_evidencias_origem_pendencia recusa sem concessão');
select throws_ok($$ select * from pcm.sso_listar_itens_aptidao_chamado('45000000-0000-0000-0000-00000000000a','45000000-0000-0000-0000-0000000000c1','os',null,10) $$,'42501','sem_acesso','A: sso_listar_itens_aptidao_chamado recusa sem concessão');
select throws_ok($$ select * from pcm.sso_listar_destinos_chamado_campo('45000000-0000-0000-0000-000000000002','45000000-0000-0000-0000-00000000000a','45000000-0000-0000-0000-0000000000f2',null,10) $$,'42501','sem_acesso','A: sso_listar_destinos_chamado_campo recusa sem concessão');
select throws_ok($$ select * from comercial.sso_listar_fontes_aquisicao('45000000-0000-0000-0000-000000000002','45000000-0000-0000-0000-00000000000a','45000000-0000-0000-0000-000000000501',null,10) $$,'42501','sem_acesso','A: sso_listar_fontes_aquisicao recusa sem concessão');
select throws_ok($$ select * from pcm.sso_consultar_lote_recebido('45000000-0000-0000-0000-000000000002','45000000-0000-0000-0000-00000000000a','45000000-0000-0000-0000-000000000601') $$,'42501','levantamento_nao_encontrado_ou_sem_acesso','A: sso_consultar_lote_recebido recusa sem concessão');
select throws_ok($$ select * from pcm.sso_documentos_levantamento_autorizados('45000000-0000-0000-0000-000000000601','L1',null,10) $$,'42501','sem_acesso','A: sso_documentos_levantamento_autorizados recusa sem concessão');
select throws_ok($$ select * from pcm.sso_listar_conferencias_levantamento('45000000-0000-0000-0000-000000000601','L1',null,10) $$,'42501','levantamento_nao_encontrado_ou_sem_acesso','A: sso_listar_conferencias_levantamento recusa sem concessão');
select throws_ok($$ select * from pcm.sso_listar_fotos_cadastrais_grupo_v2('45000000-0000-0000-0000-000000000002','45000000-0000-0000-0000-00000000000a','45000000-0000-0000-0000-000000000701',null,10) $$,'42501','sem_acesso','A: sso_listar_fotos_cadastrais_grupo_v2 recusa sem concessão');
select throws_ok($$ select * from pcm.sso_listar_fotos_staging_grupo_mediado('45000000-0000-0000-0000-000000000002','45000000-0000-0000-0000-00000000000a','45000000-0000-0000-0000-000000000701',null,10) $$,'42501','sem_acesso','A: sso_listar_fotos_staging_grupo_mediado recusa sem concessão');
select throws_ok($$ select * from pcm.sso_listar_fotos_verificadas_grupo('45000000-0000-0000-0000-000000000002','45000000-0000-0000-0000-00000000000a','45000000-0000-0000-0000-000000000701',null,10) $$,'42501','sem_acesso','A: sso_listar_fotos_verificadas_grupo recusa sem concessão');
select throws_ok($$ select * from pcm.sso_historico_codigo_grupo('45000000-0000-0000-0000-00000000000a','45000000-0000-0000-0000-000000000701',null,null,10) $$,'42501','sem_acesso','A: sso_historico_codigo_grupo recusa sem concessão');
select throws_ok($$ select pcm.sso_contexto_vinculo_backlog('45000000-0000-0000-0000-000000000201') $$,'42501','sem_acesso','B: sso_contexto_vinculo_backlog recusa sem concessão (checagem interna, não falta de GRANT)');
select throws_ok($$ select * from pcm.sso_os_para_atribuicao_parcela('45000000-0000-0000-0000-000000000203',null,10) $$,'42501','sem_acesso','B: sso_os_para_atribuicao_parcela recusa sem concessão');
select throws_ok($$ select * from pcm.sso_catalogo_tecnicos_agenda('45000000-0000-0000-0000-00000000000a','S45 Catálogo',null,null,10) $$,'42501','sem_acesso','B: sso_catalogo_tecnicos_agenda recusa sem concessão');
select throws_ok($$ select * from pcm.sso_consultar_rateio_despesa('45000000-0000-0000-0000-000000000813') $$,'42501','despesa_nao_encontrada_ou_sem_acesso','B: sso_consultar_rateio_despesa recusa sem concessão');
select throws_ok($$ select * from financeiro.sso_estornos_para_conferencia('45000000-0000-0000-0000-00000000000a',null) $$,'42501','cliente_nao_encontrado_ou_sem_acesso','B: sso_estornos_para_conferencia recusa sem concessão');
select throws_ok($$ select * from financeiro.sso_saidas_para_conferencia('45000000-0000-0000-0000-000000000822',null) $$,'42501','estorno_nao_encontrado_ou_sem_acesso','B: sso_saidas_para_conferencia recusa sem concessão');

-- anon não chega nem à função: o Postgres recusa no schema (anon não tem usage em pcm/financeiro) ou
-- na função (sem execute) — nunca a recusa interna `sem_acesso`, que provaria acesso concedido
reset role;
set local role anon;
select throws_matching($$ select pcm.sso_contexto_vinculo_backlog('45000000-0000-0000-0000-000000000201') $$,'^permission denied for (schema|function) ','B: anon não executa sso_contexto_vinculo_backlog');
select throws_matching($$ select * from financeiro.sso_estornos_para_conferencia('45000000-0000-0000-0000-00000000000a',null) $$,'^permission denied for (schema|function) ','B: anon não executa sso_estornos_para_conferencia');
select throws_matching($$ select * from pcm.sso_historico_codigo_grupo('45000000-0000-0000-0000-00000000000a','45000000-0000-0000-0000-000000000701',null,null,10) $$,'^permission denied for (schema|function) ','A: anon não executa sso_historico_codigo_grupo');
reset role;

-- nenhuma referência ambígua nas 15 funções plpgsql envolvidas: as 14 redefinidas pela 1928 + o wrapper
-- plpgsql sso_documentos_levantamento_autorizados (o _v2 é `sql` e não passa pelo plpgsql_check)
create extension if not exists plpgsql_check;
select is((select count(*)::int from pg_proc p cross join lateral plpgsql_check_function_tb(p.oid, fatal_errors=>false) c
  where p.oid in ('pcm.sso_historico_resolucao_ativo(uuid,text,uuid,timestamptz,uuid,integer)'::regprocedure,'pcm.sso_listar_evidencias_resolucao(uuid,integer,uuid,integer)'::regprocedure,
    'pcm.sso_listar_evidencias_origem_pendencia(uuid,integer,integer)'::regprocedure,'pcm.sso_listar_itens_aptidao_chamado(uuid,uuid,text,uuid,integer)'::regprocedure,
    'pcm.sso_listar_destinos_chamado_campo(uuid,uuid,uuid,uuid,integer)'::regprocedure,'comercial.sso_listar_fontes_aquisicao(uuid,uuid,uuid,uuid,integer)'::regprocedure,
    'pcm.sso_consultar_lote_recebido(uuid,uuid,uuid)'::regprocedure,'pcm.sso_documentos_levantamento_autorizados(uuid,text,uuid,integer)'::regprocedure,
    'pcm.sso_listar_documentos_levantamento(uuid,text,uuid,integer)'::regprocedure,'pcm.sso_listar_conferencias_levantamento(uuid,text,integer,integer)'::regprocedure,
    'pcm.sso_listar_fotos_cadastrais_grupo(uuid,uuid,uuid,uuid,integer)'::regprocedure,'pcm.sso_listar_fotos_staging_grupo_mediado(uuid,uuid,uuid,uuid,integer)'::regprocedure,
    'pcm.sso_listar_fotos_staging_grupo(uuid,uuid,integer)'::regprocedure,'pcm.sso_listar_fotos_verificadas_grupo(uuid,uuid,uuid,uuid,integer)'::regprocedure,
    'pcm.sso_historico_codigo_grupo(uuid,uuid,timestamptz,uuid,integer)'::regprocedure)
  and c.sqlstate='42702'),0,'A: plpgsql_check sem 42702 nas funções corrigidas');

-- Reteste do caderno. O Gestor tem as ações no Cliente A. O Cliente B existe e está
-- fora do escopo. O papel nunca suprime a checagem de capacidade dentro da RPC.
insert into pcm.clientes(id,nome,ativo,created_by)
values ('45000000-0000-0000-0000-00000000000b','Cliente B S45',true,'45000000-0000-0000-0000-000000000001');
insert into config.sso_concessoes(usuario_id,acao,cliente_id)
select '45000000-0000-0000-0000-000000000003', acao, '45000000-0000-0000-0000-00000000000a'
from unnest(array['chamado.escopo.gerir','execucao.validar','cadastro.gerir','cadastro.ler','cadastro.aprovar','custo.ler']) acao;
update config.sso_escopo_cliente_config set habilitado=true where id;
update pcm.sso_retirar_pendencia_composicao_gate set habilitado=true where id;
set local session_replication_role = replica;
insert into pcm.chamados(id,numero,cliente_id,titulo,status)
values ('45000000-0000-0000-0000-0000000000c3','CH-S45-B','45000000-0000-0000-0000-00000000000b','Chamado fora de escopo','aberto');
insert into pcm.sso_backlog_composicoes(id,cliente_id,alvo_tipo,alvo_id,criado_por)
values ('45000000-0000-0000-0000-000000000231','45000000-0000-0000-0000-00000000000b','sistema','45000000-0000-0000-0000-000000000903','45000000-0000-0000-0000-000000000001');
insert into pcm.sso_backlog_chamado_vinculos(composicao_id,chamado_id,cliente_id,revisao_composicao,revisao_chamado,ator_id,request_id) values
 ('45000000-0000-0000-0000-000000000201','45000000-0000-0000-0000-0000000000c1','45000000-0000-0000-0000-00000000000a',1,1,'45000000-0000-0000-0000-000000000001','45000000-0000-0000-0000-000000000211'),
 ('45000000-0000-0000-0000-000000000231','45000000-0000-0000-0000-0000000000c3','45000000-0000-0000-0000-00000000000b',1,1,'45000000-0000-0000-0000-000000000001','45000000-0000-0000-0000-000000000232');
insert into pcm.chamado_escopo_parcelas(id,chamado_id,descricao,created_by,situacao)
values ('45000000-0000-0000-0000-000000000212','45000000-0000-0000-0000-0000000000c1','Parcela ainda sem vínculo','45000000-0000-0000-0000-000000000001','pendente');
insert into pcm.sso_retiradas_pendencia_composicao(composicao_id,pendencia_id,cliente_id,revisao_origem,revisao_composicao,motivo,ator_id,request_id,payload,resultado)
values ('45000000-0000-0000-0000-000000000201','45000000-0000-0000-0000-000000000103','45000000-0000-0000-0000-00000000000a',1,1,'Retirada de teste','45000000-0000-0000-0000-000000000001','45000000-0000-0000-0000-000000000213','{}','{}');
set local session_replication_role = origin;

select ok(has_function_privilege('authenticated',f,'execute') and not has_function_privilege('anon',f,'execute')
          and not has_function_privilege('public',f,'execute') and not has_function_privilege('service_role',f,'execute'),
          'Reteste: '||f||' executável somente por authenticated entre os papéis da API')
  from unnest(array['pcm.sso_historico_retirada_composicao(uuid,uuid,integer)','pcm.sso_chamados_para_backlog(uuid,uuid,integer)',
    'pcm.sso_consultar_suspensao_chamado(uuid)','pcm.sso_prever_devolucao_backlog(uuid,uuid,integer)',
    'pcm.sso_itens_para_vinculo_backlog(uuid,text,uuid,integer)']::regprocedure[]) f;
select ok(not has_function_privilege('authenticated','pcm.sso_receber_levantamento(uuid,uuid,text,text,jsonb)','execute'),
  'INT-01: entrada legada de staging continua privada');

set local request.jwt.claims = '{"sub":"45000000-0000-0000-0000-000000000003","role":"authenticated","user_role":"supervisor"}';
set local role authenticated;
select is((select array_agg(motivo) from pcm.sso_historico_retirada_composicao('45000000-0000-0000-0000-000000000201',null,10)),
  array['Retirada de teste'],'Gestor lê o histórico da composição no Cliente A');
select is((select array_agg(numero order by numero) from pcm.sso_chamados_para_backlog('45000000-0000-0000-0000-00000000000a',null,10)),
  array['CH-S45-1','CH-S45-2'],'Gestor lista os Chamados do Cliente A');
select is(pcm.sso_consultar_suspensao_chamado('45000000-0000-0000-0000-0000000000c1')->>'revision',
  '0','Gestor lê a situação de suspensão do Chamado do Cliente A');
select is((select count(*) from pcm.sso_prever_devolucao_backlog('45000000-0000-0000-0000-000000000201',null,10)),
  2::bigint,'Gestor consegue visualizar a prévia de devolução do Cliente A');
select is((select array_agg(descricao) from pcm.sso_itens_para_vinculo_backlog('45000000-0000-0000-0000-000000000201','parcela',null,10)),
  array['Parcela ainda sem vínculo'],'Gestor lista apenas a parcela disponível no Cliente A');
select throws_ok($$ select * from pcm.sso_historico_retirada_composicao('45000000-0000-0000-0000-000000000231',null,10) $$,
  '42501','sem_acesso','Gestor não lê histórico do Cliente B');
select throws_ok($$ select * from pcm.sso_chamados_para_backlog('45000000-0000-0000-0000-00000000000b',null,10) $$,
  '42501','sem_acesso','Gestor não lista Chamados do Cliente B');
select throws_ok($$ select pcm.sso_consultar_suspensao_chamado('45000000-0000-0000-0000-0000000000c3') $$,
  '42501','sem_acesso','Gestor não lê suspensão do Cliente B');
select throws_ok($$ select * from pcm.sso_prever_devolucao_backlog('45000000-0000-0000-0000-000000000231',null,10) $$,
  '42501','sem_acesso','Gestor não vê prévia do Cliente B');
select throws_ok($$ select * from pcm.sso_itens_para_vinculo_backlog('45000000-0000-0000-0000-000000000231','parcela',null,10) $$,
  '42501','sem_acesso','Gestor não lista parcelas do Cliente B');
select is((select count(*) from pcm.sso_fotos_levantamento_autorizadas('45000000-0000-0000-0000-000000000601','L1',null,10)),
  2::bigint,'EST-03: consulta mediada chega às fotos sem ambiguidade no núcleo');
select pcm.sso_receber_levantamento_manual('45000000-0000-0000-0000-000000000241','45000000-0000-0000-0000-00000000000a',
  'auvo','int-01-reteste','[{"chave":"INT-01-A","tipo":"area","atributos":{"nome":"Área sintética"}}]') as recibo \gset
select is(pcm.sso_receber_levantamento_manual('45000000-0000-0000-0000-000000000241','45000000-0000-0000-0000-00000000000a',
  'auvo','int-01-reteste','[{"chave":"INT-01-A","tipo":"area","atributos":{"nome":"Área sintética"}}]'),
  :'recibo'::jsonb,'INT-01: entrada ativa é idempotente no Cliente A');
select throws_ok($$ select pcm.sso_receber_levantamento_manual('45000000-0000-0000-0000-000000000242','45000000-0000-0000-0000-00000000000b',
  'auvo','int-01-reteste','[{"chave":"INT-01-A","tipo":"area","atributos":{"nome":"Área sintética"}}]') $$,
  '42501','levantamento_nao_encontrado_ou_sem_acesso','INT-01: entrada ativa recusa o Cliente B');
reset role;
select results_eq($$ select origem, origem_declarada from pcm.sso_levantamentos where id = (select (resultado->>'aggregateId')::uuid
                    from pcm.sso_levantamento_comandos where request_id='45000000-0000-0000-0000-000000000241') $$,
  $$ values ('manual'::text,'auvo'::text) $$,'INT-01: origem declarada não se torna procedência verificada');

-- Um bloqueio por vez. O Gestor permanece no Cliente A pelas outras concessões.
update pcm.sso_retirar_pendencia_composicao_gate set habilitado=false where id;
set local role authenticated;
select throws_ok($$ select * from pcm.sso_historico_retirada_composicao('45000000-0000-0000-0000-000000000201',null,10) $$,
  '55000','retirada_desabilitada','Histórico recusa Gestor autorizado quando gate de retirada está fechado');
reset role;
update pcm.sso_retirar_pendencia_composicao_gate set habilitado=true where id;

update config.sso_concessoes set ativa=false
 where usuario_id='45000000-0000-0000-0000-000000000003' and acao='chamado.escopo.gerir';
set local role authenticated;
select ok(config.sso_cliente_no_escopo('45000000-0000-0000-0000-00000000000a')
  and config.sso_autorizar_acao('execucao.validar','45000000-0000-0000-0000-00000000000a'),
  'Cliente A e execucao.validar continuam disponíveis sem chamado.escopo.gerir');
select throws_ok(comando,'42501','sem_acesso',nome||' recusa sem chamado.escopo.gerir no Cliente A')
from (values
  ('Histórico de retirada', $$ select * from pcm.sso_historico_retirada_composicao('45000000-0000-0000-0000-000000000201',null,10) $$),
  ('Seleção de Chamados', $$ select * from pcm.sso_chamados_para_backlog('45000000-0000-0000-0000-00000000000a',null,10) $$),
  ('Consulta de suspensão', $$ select pcm.sso_consultar_suspensao_chamado('45000000-0000-0000-0000-0000000000c1') $$),
  ('Prévia de devolução', $$ select * from pcm.sso_prever_devolucao_backlog('45000000-0000-0000-0000-000000000201',null,10) $$),
  ('Seleção de itens', $$ select * from pcm.sso_itens_para_vinculo_backlog('45000000-0000-0000-0000-000000000201','parcela',null,10) $$)
) casos(nome,comando);
reset role;

update config.sso_concessoes set ativa=(acao='chamado.escopo.gerir')
 where usuario_id='45000000-0000-0000-0000-000000000003' and acao in ('chamado.escopo.gerir','execucao.validar');
set local role authenticated;
select ok(config.sso_cliente_no_escopo('45000000-0000-0000-0000-00000000000a')
  and config.sso_autorizar_acao('chamado.escopo.gerir','45000000-0000-0000-0000-00000000000a'),
  'Cliente A e chamado.escopo.gerir continuam disponíveis sem execucao.validar');
select throws_ok(comando,'42501','sem_acesso',nome||' recusa sem execucao.validar no Cliente A')
from (values
  ('Histórico de retirada', $$ select * from pcm.sso_historico_retirada_composicao('45000000-0000-0000-0000-000000000201',null,10) $$),
  ('Seleção de Chamados', $$ select * from pcm.sso_chamados_para_backlog('45000000-0000-0000-0000-00000000000a',null,10) $$),
  ('Prévia de devolução', $$ select * from pcm.sso_prever_devolucao_backlog('45000000-0000-0000-0000-000000000201',null,10) $$),
  ('Seleção de itens', $$ select * from pcm.sso_itens_para_vinculo_backlog('45000000-0000-0000-0000-000000000201','parcela',null,10) $$)
) casos(nome,comando);
select lives_ok($$ select pcm.sso_consultar_suspensao_chamado('45000000-0000-0000-0000-0000000000c1') $$,
  'Consulta de suspensão exige apenas chamado.escopo.gerir no Cliente A');
reset role;

insert into config.sso_concessoes(usuario_id,acao,cliente_id)
select '45000000-0000-0000-0000-000000000003', acao, null
from unnest(array['chamado.escopo.gerir','execucao.validar','cadastro.gerir']) acao;
set local role authenticated;
select ok(config.sso_cliente_no_escopo('45000000-0000-0000-0000-00000000000b'),
  'P-12: a concessão global também dá escopo global no cálculo real');
select lives_ok($$ select pcm.sso_consultar_suspensao_chamado('45000000-0000-0000-0000-0000000000c3') $$,
  'Com capacidade e escopo globais o Chamado do Cliente B é consultável');
reset role;

-- A configuração real do P-12 torna capacidade global e escopo restrito mutuamente exclusivos.
-- Substitui só o cálculo de escopo nesta transação para isolar a guarda usada pelas RPCs.
-- As concessões e config.sso_autorizar_acao continuam reais. O rollback restaura a função.
create or replace function config.sso_escopo_cliente_calcular(
  p_usuario uuid, out escopo_global boolean, out clientes uuid[]
) language sql stable security definer set search_path = '' as $$
  select false, case when p_usuario='45000000-0000-0000-0000-000000000003'::uuid
    then array['45000000-0000-0000-0000-00000000000a'::uuid] else '{}'::uuid[] end;
$$;
set local role authenticated;
select ok(config.sso_cliente_no_escopo('45000000-0000-0000-0000-00000000000a')
     and not config.sso_cliente_no_escopo('45000000-0000-0000-0000-00000000000b'),
  'Controle do teste: escopo restrito contém A e exclui B');
select ok(
  config.sso_autorizar_acao('chamado.escopo.gerir','45000000-0000-0000-0000-00000000000b')
  and config.sso_autorizar_acao('execucao.validar','45000000-0000-0000-0000-00000000000b')
  and config.sso_autorizar_acao('cadastro.gerir','45000000-0000-0000-0000-00000000000b'),
  'Controle do teste: as três capacidades passam no Cliente B pela concessão global');
select throws_ok(comando,'42501','sem_acesso',nome||' recusa Cliente B somente pela guarda de escopo')
from (values
  ('Histórico de retirada', $$ select * from pcm.sso_historico_retirada_composicao('45000000-0000-0000-0000-000000000231',null,10) $$),
  ('Seleção de Chamados', $$ select * from pcm.sso_chamados_para_backlog('45000000-0000-0000-0000-00000000000b',null,10) $$),
  ('Consulta de suspensão', $$ select pcm.sso_consultar_suspensao_chamado('45000000-0000-0000-0000-0000000000c3') $$),
  ('Prévia de devolução', $$ select * from pcm.sso_prever_devolucao_backlog('45000000-0000-0000-0000-000000000231',null,10) $$),
  ('Seleção de itens', $$ select * from pcm.sso_itens_para_vinculo_backlog('45000000-0000-0000-0000-000000000231','parcela',null,10) $$)
) casos(nome,comando);
select throws_ok($$ select pcm.sso_receber_levantamento_manual('45000000-0000-0000-0000-000000000242','45000000-0000-0000-0000-00000000000b',
  'auvo','int-01-reteste','[{"chave":"INT-01-A","tipo":"area","atributos":{"nome":"Área sintética"}}]') $$,
  '42501','levantamento_nao_encontrado_ou_sem_acesso','INT-01 recusa Cliente B somente pela guarda de escopo');
select lives_ok($$ select * from pcm.sso_chamados_para_backlog('45000000-0000-0000-0000-00000000000a',null,10) $$,
  'A mesma guarda permite a consulta no Cliente A');
reset role;

select * from finish();
rollback;
