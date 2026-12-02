-- E00-S46_escopo_cliente_comercial_financeiro.test.sql — pgTAP da F5 (ADR-1713, migration 1941).
-- Comercial e Financeiro: positivo no A, negativo no B, contraprova com o gate desligado, e a regra
-- desta fatia: com o gate desligado ninguém vê menos — usuário só do Financeiro (sem PCM) segue
-- vendo o lançamento ligado a OS; com o gate ligado, vê no Cliente do escopo.
begin;
select plan(96);
insert into auth.users(id,instance_id,aud,role,email,encrypted_password,raw_app_meta_data,raw_user_meta_data,created_at,updated_at) values
 ('e0046500-0000-4000-8000-000000000001','00000000-0000-0000-0000-000000000000','authenticated','authenticated','s46f5-admin@test.local',crypt('x',gen_salt('bf')),'{}','{}',now(),now()),
 ('e0046500-0000-4000-8000-000000000002','00000000-0000-0000-0000-000000000000','authenticated','authenticated','s46f5-fin@test.local',crypt('x',gen_salt('bf')),'{}','{}',now(),now()),
 ('e0046500-0000-4000-8000-000000000003','00000000-0000-0000-0000-000000000000','authenticated','authenticated','s46f5-com@test.local',crypt('x',gen_salt('bf')),'{}','{}',now(),now());
insert into config.usuarios(user_id,papel,nome,ativo) values ('e0046500-0000-4000-8000-000000000001','superadmin','Admin S46 F5',true), ('e0046500-0000-4000-8000-000000000002','colaborador','Financeiro S46 F5',true), ('e0046500-0000-4000-8000-000000000003','colaborador','Comercial S46 F5',true);
insert into config.usuario_modulos(user_id,modulo,nivel) values ('e0046500-0000-4000-8000-000000000002','financeiro','escrita'), ('e0046500-0000-4000-8000-000000000003','comercial','escrita'), ('e0046500-0000-4000-8000-000000000003','marketing','escrita');
insert into pcm.clientes(id,nome,ativo,created_by) values ('e0046500-0000-4000-8000-00000000000a','[TESTE] Cliente A S46 F5',true,'e0046500-0000-4000-8000-000000000001'), ('e0046500-0000-4000-8000-00000000000b','[TESTE] Cliente B S46 F5',true,'e0046500-0000-4000-8000-000000000001');
insert into config.sso_concessoes(usuario_id,acao,cliente_id) values ('e0046500-0000-4000-8000-000000000002','cliente.acessar','e0046500-0000-4000-8000-00000000000a'), ('e0046500-0000-4000-8000-000000000003','cliente.acessar','e0046500-0000-4000-8000-00000000000a'), ('e0046500-0000-4000-8000-000000000001','cliente.acessar','e0046500-0000-4000-8000-00000000000a');
insert into financeiro.contas_bancarias(id,nome,saldo_inicial_em) values ('e0046500-0000-4000-8000-000000000100','[TESTE] Conta 1',current_date), ('e0046500-0000-4000-8000-000000000101','[TESTE] Conta 2',current_date);
insert into financeiro.regua_pontos(id,dia_offset,canal,mensagem_modelo) values ('e0046500-0000-4000-8000-000000000102',1,'email','[TESTE]');
-- massa: assessment direto na proposta (o caminho real é mediado; o trigger recusa insert cru)
alter table comercial.propostas disable trigger sso_assessment_insercao_autorizada;
alter table comercial.propostas disable trigger s181_assessment_cliente;
alter table comercial.propostas disable trigger sso_assessment_cliente_proposta;
insert into pcm.ordens_servico(id,numero,client_id,titulo,categoria,status,prioridade,origem,created_by) values ('e0046500-0000-4000-8000-000000000103','S46F5-A','e0046500-0000-4000-8000-00000000000a','[TESTE] OS A','corretiva','solicitacao','media','manual','e0046500-0000-4000-8000-000000000001');
insert into pcm.inspecoes(id,client_id,titulo,created_by,e_assessment) values ('e0046500-0000-4000-8000-000000000104','e0046500-0000-4000-8000-00000000000a','[TESTE] Assessment A','e0046500-0000-4000-8000-000000000001',true);
insert into comercial.oportunidades(id,cliente_id,etapa_id,titulo) values ('e0046500-0000-4000-8000-000000000105','e0046500-0000-4000-8000-00000000000a',(select id from comercial.etapas_funil order by ordem limit 1),'[TESTE] Oportunidade A');
insert into comercial.oportunidade_eventos(id,oportunidade_id,etapa_para) values ('e0046500-0000-4000-8000-000000000106','e0046500-0000-4000-8000-000000000105',(select id from comercial.etapas_funil order by ordem limit 1));
insert into comercial.propostas(id,tipo,oportunidade_id,assessment_id) values ('e0046500-0000-4000-8000-000000000107','simples','e0046500-0000-4000-8000-000000000105','e0046500-0000-4000-8000-000000000104');
insert into comercial.proposta_itens(id,proposta_id,tipo,descricao,quantidade,custo_unitario_centavos,total_centavos) values ('e0046500-0000-4000-8000-000000000108','e0046500-0000-4000-8000-000000000107','outro','[TESTE] item',1,1,1);
insert into comercial.proposta_versoes(id,proposta_id,versao,payload) values ('e0046500-0000-4000-8000-000000000109','e0046500-0000-4000-8000-000000000107',1,'{}');
insert into comercial.proposta_forcos_piso(id,proposta_id,preco_centavos,piso_centavos,autorizado_por) values ('e0046500-0000-4000-8000-00000000010a','e0046500-0000-4000-8000-000000000107',1,1,'e0046500-0000-4000-8000-000000000001');
insert into comercial.proposta_decisoes(id,proposta_id,cliente_id,decisao,autor_user_id) values ('e0046500-0000-4000-8000-00000000010b','e0046500-0000-4000-8000-000000000107','e0046500-0000-4000-8000-00000000000a','aceita','e0046500-0000-4000-8000-000000000001');
insert into comercial.contratos(id,proposta_id,cliente_id,tipo,vigencia_inicio,valor_mensal_centavos,created_by) values ('e0046500-0000-4000-8000-00000000010c','e0046500-0000-4000-8000-000000000107','e0046500-0000-4000-8000-00000000000a','residente',current_date,100,'e0046500-0000-4000-8000-000000000001');
insert into financeiro.contratos(id,cliente_id,valor_mensal_centavos,dia_vencimento,inicio) values ('e0046500-0000-4000-8000-00000000010d','e0046500-0000-4000-8000-00000000000a',100,10,current_date);
insert into financeiro.lancamentos(id,cliente_id,tipo,valor_centavos,data_competencia,categoria_id,os_id,contrato_id,status,data_vencimento) values ('e0046500-0000-4000-8000-00000000010e','e0046500-0000-4000-8000-00000000000a','entrada',100,current_date,(select id from financeiro.categorias where tipo='entrada' limit 1),'e0046500-0000-4000-8000-000000000103','e0046500-0000-4000-8000-00000000010d','previsto',current_date);
insert into financeiro.lancamentos(id,cliente_id,tipo,valor_centavos,data_competencia,categoria_id,status,data_vencimento) values ('e0046500-0000-4000-8000-00000000010f','e0046500-0000-4000-8000-00000000000a','saida',100,current_date,(select id from financeiro.categorias where tipo='entrada' limit 1),'previsto',current_date);
insert into financeiro.lancamentos_eventos(id,lancamento_id,tipo) values ('e0046500-0000-4000-8000-000000000110','e0046500-0000-4000-8000-00000000010e','correcao');
insert into financeiro.cobrancas(id,lancamento_id,tipo,external_id,valor_centavos) values ('e0046500-0000-4000-8000-000000000111','e0046500-0000-4000-8000-00000000010e','pix','s46f5-a',100);
insert into financeiro.cobrancas_eventos(id,cobranca_id,evento_externo_id,origem,status_recebido) values ('e0046500-0000-4000-8000-000000000112','e0046500-0000-4000-8000-000000000111','s46f5-ev-a','webhook','pago');
insert into financeiro.provisoes_imposto(lancamento_id,competencia,receita_centavos,rbt12_centavos,aliquota_efetiva,valor_centavos) values ('e0046500-0000-4000-8000-00000000010e',date '2099-01-01',1,1,0.1,1);
insert into financeiro.regua_envios(id,lancamento_id,ponto_id,status) values ('e0046500-0000-4000-8000-000000000113','e0046500-0000-4000-8000-00000000010e','e0046500-0000-4000-8000-000000000102','enviado');
insert into financeiro.extrato_transacoes(id,conta_id,fitid,data,valor_centavos,lancamento_id) values ('e0046500-0000-4000-8000-000000000114','e0046500-0000-4000-8000-000000000100','s46f5-a',current_date,100,'e0046500-0000-4000-8000-00000000010e');
insert into financeiro.transferencias(id,lancamento_saida_id,lancamento_entrada_id,conta_origem_id,conta_destino_id,valor_centavos,data) values ('e0046500-0000-4000-8000-000000000115','e0046500-0000-4000-8000-00000000010f','e0046500-0000-4000-8000-00000000010e','e0046500-0000-4000-8000-000000000100','e0046500-0000-4000-8000-000000000101',100,current_date);
insert into financeiro.regras_classificacao(id,cliente_id,padrao) values ('e0046500-0000-4000-8000-000000000116','e0046500-0000-4000-8000-00000000000a','s46f5-a');
insert into pcm.ordens_servico(id,numero,client_id,titulo,categoria,status,prioridade,origem,created_by) values ('e0046500-0000-4000-8000-000000000117','S46F5-B','e0046500-0000-4000-8000-00000000000b','[TESTE] OS B','corretiva','solicitacao','media','manual','e0046500-0000-4000-8000-000000000001');
insert into pcm.inspecoes(id,client_id,titulo,created_by,e_assessment) values ('e0046500-0000-4000-8000-000000000118','e0046500-0000-4000-8000-00000000000b','[TESTE] Assessment B','e0046500-0000-4000-8000-000000000001',true);
insert into comercial.oportunidades(id,cliente_id,etapa_id,titulo) values ('e0046500-0000-4000-8000-000000000119','e0046500-0000-4000-8000-00000000000b',(select id from comercial.etapas_funil order by ordem limit 1),'[TESTE] Oportunidade B');
insert into comercial.oportunidade_eventos(id,oportunidade_id,etapa_para) values ('e0046500-0000-4000-8000-00000000011a','e0046500-0000-4000-8000-000000000119',(select id from comercial.etapas_funil order by ordem limit 1));
insert into comercial.propostas(id,tipo,oportunidade_id,assessment_id) values ('e0046500-0000-4000-8000-00000000011b','simples','e0046500-0000-4000-8000-000000000119','e0046500-0000-4000-8000-000000000118');
insert into comercial.proposta_itens(id,proposta_id,tipo,descricao,quantidade,custo_unitario_centavos,total_centavos) values ('e0046500-0000-4000-8000-00000000011c','e0046500-0000-4000-8000-00000000011b','outro','[TESTE] item',1,1,1);
insert into comercial.proposta_versoes(id,proposta_id,versao,payload) values ('e0046500-0000-4000-8000-00000000011d','e0046500-0000-4000-8000-00000000011b',1,'{}');
insert into comercial.proposta_forcos_piso(id,proposta_id,preco_centavos,piso_centavos,autorizado_por) values ('e0046500-0000-4000-8000-00000000011e','e0046500-0000-4000-8000-00000000011b',1,1,'e0046500-0000-4000-8000-000000000001');
insert into comercial.proposta_decisoes(id,proposta_id,cliente_id,decisao,autor_user_id) values ('e0046500-0000-4000-8000-00000000011f','e0046500-0000-4000-8000-00000000011b','e0046500-0000-4000-8000-00000000000b','aceita','e0046500-0000-4000-8000-000000000001');
insert into comercial.contratos(id,proposta_id,cliente_id,tipo,vigencia_inicio,valor_mensal_centavos,created_by) values ('e0046500-0000-4000-8000-000000000120','e0046500-0000-4000-8000-00000000011b','e0046500-0000-4000-8000-00000000000b','residente',current_date,100,'e0046500-0000-4000-8000-000000000001');
insert into financeiro.contratos(id,cliente_id,valor_mensal_centavos,dia_vencimento,inicio) values ('e0046500-0000-4000-8000-000000000121','e0046500-0000-4000-8000-00000000000b',100,10,current_date);
insert into financeiro.lancamentos(id,cliente_id,tipo,valor_centavos,data_competencia,categoria_id,os_id,contrato_id,status,data_vencimento) values ('e0046500-0000-4000-8000-000000000122','e0046500-0000-4000-8000-00000000000b','entrada',100,current_date,(select id from financeiro.categorias where tipo='entrada' limit 1),'e0046500-0000-4000-8000-000000000117','e0046500-0000-4000-8000-000000000121','previsto',current_date);
insert into financeiro.lancamentos(id,cliente_id,tipo,valor_centavos,data_competencia,categoria_id,status,data_vencimento) values ('e0046500-0000-4000-8000-000000000123','e0046500-0000-4000-8000-00000000000b','saida',100,current_date,(select id from financeiro.categorias where tipo='entrada' limit 1),'previsto',current_date);
insert into financeiro.lancamentos_eventos(id,lancamento_id,tipo) values ('e0046500-0000-4000-8000-000000000124','e0046500-0000-4000-8000-000000000122','correcao');
insert into financeiro.cobrancas(id,lancamento_id,tipo,external_id,valor_centavos) values ('e0046500-0000-4000-8000-000000000125','e0046500-0000-4000-8000-000000000122','pix','s46f5-b',100);
insert into financeiro.cobrancas_eventos(id,cobranca_id,evento_externo_id,origem,status_recebido) values ('e0046500-0000-4000-8000-000000000126','e0046500-0000-4000-8000-000000000125','s46f5-ev-b','webhook','pago');
insert into financeiro.provisoes_imposto(lancamento_id,competencia,receita_centavos,rbt12_centavos,aliquota_efetiva,valor_centavos) values ('e0046500-0000-4000-8000-000000000122',date '2099-02-01',1,1,0.1,1);
insert into financeiro.regua_envios(id,lancamento_id,ponto_id,status) values ('e0046500-0000-4000-8000-000000000127','e0046500-0000-4000-8000-000000000122','e0046500-0000-4000-8000-000000000102','enviado');
insert into financeiro.extrato_transacoes(id,conta_id,fitid,data,valor_centavos,lancamento_id) values ('e0046500-0000-4000-8000-000000000128','e0046500-0000-4000-8000-000000000100','s46f5-b',current_date,100,'e0046500-0000-4000-8000-000000000122');
insert into financeiro.transferencias(id,lancamento_saida_id,lancamento_entrada_id,conta_origem_id,conta_destino_id,valor_centavos,data) values ('e0046500-0000-4000-8000-000000000129','e0046500-0000-4000-8000-000000000123','e0046500-0000-4000-8000-000000000122','e0046500-0000-4000-8000-000000000100','e0046500-0000-4000-8000-000000000101',100,current_date);
insert into financeiro.regras_classificacao(id,cliente_id,padrao) values ('e0046500-0000-4000-8000-00000000012a','e0046500-0000-4000-8000-00000000000b','s46f5-b');
-- legado incoerente (oportunidade do A, assessment do B): só existe com a guarda de vínculo desligada
insert into comercial.propostas(id,tipo,oportunidade_id,assessment_id) values ('e0046500-0000-4000-8000-00000000012b','simples','e0046500-0000-4000-8000-000000000105','e0046500-0000-4000-8000-000000000118');
-- (o trigger fica desligado até o rollback: reativar na mesma transação falha por eventos pendentes;
--  as asserções de proposta com assessment aceitam a recusa pelo RLS)
insert into financeiro.lancamentos(id,tipo,valor_centavos,data_competencia,categoria_id,status,data_vencimento) values ('e0046500-0000-4000-8000-00000000012c','entrada',100,current_date,(select id from financeiro.categorias where tipo='entrada' limit 1),'previsto',current_date);
insert into financeiro.regras_classificacao(id,padrao) values ('e0046500-0000-4000-8000-00000000012d','s46f5-geral');
-- RPCs da revisão do #214: contrato comercial ativo, comprovante e plano preventivo por lado
insert into storage.buckets(id,name) values ('financeiro-comprovantes','financeiro-comprovantes') on conflict (id) do nothing;
insert into pcm.questionarios(id,auvo_id,nome,ativo) values ('e0046500-0000-4000-8000-00000000012e',994650001,'[TESTE] Questionário S46 F5',true);
insert into pcm.tipos_tarefa(id,nome,created_by,updated_by) values ('e0046500-0000-4000-8000-00000000012f','[TESTE] Tipo S46 F5','e0046500-0000-4000-8000-000000000001','e0046500-0000-4000-8000-000000000001');
insert into comercial.propostas(id,tipo,oportunidade_id) values ('e0046500-0000-4000-8000-000000000130','simples','e0046500-0000-4000-8000-000000000105'), ('e0046500-0000-4000-8000-000000000131','simples','e0046500-0000-4000-8000-000000000105');
insert into comercial.contratos(id,proposta_id,cliente_id,tipo,vigencia_inicio,valor_mensal_centavos,status,created_by) values ('e0046500-0000-4000-8000-000000000132','e0046500-0000-4000-8000-000000000130','e0046500-0000-4000-8000-00000000000a','residente',current_date,100,'ativo','e0046500-0000-4000-8000-000000000001');
update financeiro.lancamentos set comprovante_path='s46f5/a.pdf' where id='e0046500-0000-4000-8000-00000000010e';
insert into storage.objects(bucket_id,name) values ('financeiro-comprovantes','s46f5/a.pdf');
insert into pcm.sistemas(id,cliente_id,nome) values ('e0046500-0000-4000-8000-000000000133','e0046500-0000-4000-8000-00000000000a','[TESTE] Sistema A');
insert into pcm.planos_preventivos(id,cliente_id,sistema_id,questionario_id,tipo_tarefa_id,nome,primeira_data,intervalo_unidade,intervalo_n,created_by,estado) values ('e0046500-0000-4000-8000-000000000134','e0046500-0000-4000-8000-00000000000a','e0046500-0000-4000-8000-000000000133','e0046500-0000-4000-8000-00000000012e','e0046500-0000-4000-8000-00000000012f','[TESTE] Plano A',current_date,'meses',1,'e0046500-0000-4000-8000-000000000001','ativo');
insert into comercial.propostas(id,tipo,oportunidade_id) values ('e0046500-0000-4000-8000-000000000135','simples','e0046500-0000-4000-8000-000000000119'), ('e0046500-0000-4000-8000-000000000136','simples','e0046500-0000-4000-8000-000000000119');
insert into comercial.contratos(id,proposta_id,cliente_id,tipo,vigencia_inicio,valor_mensal_centavos,status,created_by) values ('e0046500-0000-4000-8000-000000000137','e0046500-0000-4000-8000-000000000135','e0046500-0000-4000-8000-00000000000b','residente',current_date,100,'ativo','e0046500-0000-4000-8000-000000000001');
update financeiro.lancamentos set comprovante_path='s46f5/b.pdf' where id='e0046500-0000-4000-8000-000000000122';
insert into storage.objects(bucket_id,name) values ('financeiro-comprovantes','s46f5/b.pdf');
insert into pcm.sistemas(id,cliente_id,nome) values ('e0046500-0000-4000-8000-000000000138','e0046500-0000-4000-8000-00000000000b','[TESTE] Sistema B');
insert into pcm.planos_preventivos(id,cliente_id,sistema_id,questionario_id,tipo_tarefa_id,nome,primeira_data,intervalo_unidade,intervalo_n,created_by,estado) values ('e0046500-0000-4000-8000-000000000139','e0046500-0000-4000-8000-00000000000b','e0046500-0000-4000-8000-000000000138','e0046500-0000-4000-8000-00000000012e','e0046500-0000-4000-8000-00000000012f','[TESTE] Plano B',current_date,'meses',1,'e0046500-0000-4000-8000-000000000001','ativo');
insert into financeiro.lancamentos(id,tipo,valor_centavos,data_competencia,categoria_id,status,data_vencimento,os_id) values ('e0046500-0000-4000-8000-00000000013a','entrada',100,current_date,(select id from financeiro.categorias where tipo='entrada' limit 1),'previsto',current_date,'e0046500-0000-4000-8000-000000000117');

-- Nit do #214: usuário com escopo em A e C (o baixo (c) exige o MESMO Cliente mesmo vendo os dois).
-- O trigger de origem do contrato (0955) recusa antes; aqui fica desligado para provar a policy.
alter table comercial.contratos disable trigger e03_s07_validar_origem_contrato;
insert into auth.users(id,instance_id,aud,role,email,encrypted_password,raw_app_meta_data,raw_user_meta_data,created_at,updated_at) values
 ('e0046500-0000-4000-8000-0000000000c2','00000000-0000-0000-0000-000000000000','authenticated','authenticated','s46f5-com2@test.local',crypt('x',gen_salt('bf')),'{}','{}',now(),now());
insert into config.usuarios(user_id,papel,nome,ativo) values ('e0046500-0000-4000-8000-0000000000c2','colaborador','Comercial A e C S46 F5',true);
insert into config.usuario_modulos(user_id,modulo,nivel) values ('e0046500-0000-4000-8000-0000000000c2','comercial','escrita');
insert into pcm.clientes(id,nome,ativo,created_by) values ('e0046500-0000-4000-8000-00000000000c','[TESTE] Cliente C S46 F5',true,'e0046500-0000-4000-8000-000000000001');
insert into config.sso_concessoes(usuario_id,acao,cliente_id) values ('e0046500-0000-4000-8000-0000000000c2','cliente.acessar','e0046500-0000-4000-8000-00000000000a'), ('e0046500-0000-4000-8000-0000000000c2','cliente.acessar','e0046500-0000-4000-8000-00000000000c');
insert into comercial.oportunidades(id,cliente_id,etapa_id,titulo) values ('e0046500-0000-4000-8000-0000000c0c01','e0046500-0000-4000-8000-00000000000c',(select id from comercial.etapas_funil order by ordem limit 1),'[TESTE] Oportunidade C');
insert into comercial.propostas(id,tipo,oportunidade_id) values ('e0046500-0000-4000-8000-0000000c0c02','simples','e0046500-0000-4000-8000-0000000c0c01'), ('e0046500-0000-4000-8000-0000000c0c03','simples','e0046500-0000-4000-8000-0000000c0c01');

create function pg_temp.como(p_id uuid, p_papel text, p_mod jsonb) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', jsonb_build_object('sub',p_id,'role','authenticated','user_role',p_papel,'user_modulos',p_mod)::text, true);
  execute 'set local role authenticated';
end $$;
create function pg_temp.sair() returns void language plpgsql as $$
begin execute 'reset role'; perform set_config('request.jwt.claims','',true); end $$;
create function pg_temp.ve(p_sql text) returns integer language plpgsql as $$
declare n integer; begin execute 'select count(*) from (' || p_sql || ') x' into n; return n; end $$;

-- Contraprova: gate desligado — ninguém vê menos
select pg_temp.como('e0046500-0000-4000-8000-000000000002','colaborador','{"financeiro":"escrita"}');
select is(pg_temp.ve($$select 1 from financeiro.lancamentos where id in ('e0046500-0000-4000-8000-00000000010e','e0046500-0000-4000-8000-000000000122')$$), 2, 'gate desligado: financeiro.lancamentos do A e do B (usuário só do Financeiro)');
select is(pg_temp.ve($$select 1 from financeiro.lancamentos_eventos where id in ('e0046500-0000-4000-8000-000000000110','e0046500-0000-4000-8000-000000000124')$$), 2, 'gate desligado: financeiro.lancamentos_eventos do A e do B (usuário só do Financeiro)');
select is(pg_temp.ve($$select 1 from financeiro.cobrancas where id in ('e0046500-0000-4000-8000-000000000111','e0046500-0000-4000-8000-000000000125')$$), 2, 'gate desligado: financeiro.cobrancas do A e do B (usuário só do Financeiro)');
select is(pg_temp.ve($$select 1 from financeiro.cobrancas_eventos where id in ('e0046500-0000-4000-8000-000000000112','e0046500-0000-4000-8000-000000000126')$$), 2, 'gate desligado: financeiro.cobrancas_eventos do A e do B (usuário só do Financeiro)');
select is(pg_temp.ve($$select 1 from financeiro.provisoes_imposto where lancamento_id in ('e0046500-0000-4000-8000-00000000010e','e0046500-0000-4000-8000-000000000122')$$), 2, 'gate desligado: financeiro.provisoes_imposto do A e do B (usuário só do Financeiro)');
select is(pg_temp.ve($$select 1 from financeiro.regua_envios where id in ('e0046500-0000-4000-8000-000000000113','e0046500-0000-4000-8000-000000000127')$$), 2, 'gate desligado: financeiro.regua_envios do A e do B (usuário só do Financeiro)');
select is(pg_temp.ve($$select 1 from financeiro.extrato_transacoes where id in ('e0046500-0000-4000-8000-000000000114','e0046500-0000-4000-8000-000000000128')$$), 2, 'gate desligado: financeiro.extrato_transacoes do A e do B (usuário só do Financeiro)');
select is(pg_temp.ve($$select 1 from financeiro.transferencias where id in ('e0046500-0000-4000-8000-000000000115','e0046500-0000-4000-8000-000000000129')$$), 2, 'gate desligado: financeiro.transferencias do A e do B (usuário só do Financeiro)');
select is(pg_temp.ve($$select 1 from financeiro.contratos where id in ('e0046500-0000-4000-8000-00000000010d','e0046500-0000-4000-8000-000000000121')$$), 2, 'gate desligado: financeiro.contratos do A e do B (usuário só do Financeiro)');
select is(pg_temp.ve($$select 1 from financeiro.regras_classificacao where id in ('e0046500-0000-4000-8000-000000000116','e0046500-0000-4000-8000-00000000012a')$$), 2, 'gate desligado: financeiro.regras_classificacao do A e do B (usuário só do Financeiro)');
select is(financeiro.sso_comprovante_autorizado('e0046500-0000-4000-8000-000000000122'), 's46f5/b.pdf', 'gate desligado: comprovante do B como antes');
select is(pg_temp.ve($$select 1 from financeiro.lancamentos where os_id is not null and id in ('e0046500-0000-4000-8000-00000000010e','e0046500-0000-4000-8000-000000000122')$$), 2, 'gate desligado: lançamento ligado a OS segue visível para quem não lê PCM');
select pg_temp.sair();
select pg_temp.como('e0046500-0000-4000-8000-000000000003','colaborador','{"comercial":"escrita"}');
select is(pg_temp.ve($$select 1 from comercial.oportunidades where id in ('e0046500-0000-4000-8000-000000000105','e0046500-0000-4000-8000-000000000119')$$), 2, 'gate desligado: comercial.oportunidades do A e do B (Comercial)');
select is(pg_temp.ve($$select 1 from comercial.oportunidade_eventos where id in ('e0046500-0000-4000-8000-000000000106','e0046500-0000-4000-8000-00000000011a')$$), 2, 'gate desligado: comercial.oportunidade_eventos do A e do B (Comercial)');
select is(pg_temp.ve($$select 1 from comercial.proposta_decisoes where id in ('e0046500-0000-4000-8000-00000000010b','e0046500-0000-4000-8000-00000000011f')$$), 2, 'gate desligado: comercial.proposta_decisoes do A e do B (Comercial)');
select is(pg_temp.ve($$select 1 from comercial.contratos where id in ('e0046500-0000-4000-8000-00000000010c','e0046500-0000-4000-8000-000000000120')$$), 2, 'gate desligado: comercial.contratos do A e do B (Comercial)');
select throws_ok($$select marketing.fn_vincular_oportunidade('e0046500-0000-4000-8000-0000000000ee','e0046500-0000-4000-8000-0000000c0cff')$$, '22023', 'oportunidade_inexistente', 'gate desligado: oportunidade inexistente segue oportunidade_inexistente (como antes)');
select pg_temp.sair();
select pg_temp.como('e0046500-0000-4000-8000-000000000001','superadmin','{}');
select is(pg_temp.ve($$select 1 from comercial.propostas where id in ('e0046500-0000-4000-8000-000000000107','e0046500-0000-4000-8000-00000000011b')$$), 2, 'gate desligado: comercial.propostas do A e do B (superadmin)');
select is(pg_temp.ve($$select 1 from comercial.proposta_itens where id in ('e0046500-0000-4000-8000-000000000108','e0046500-0000-4000-8000-00000000011c')$$), 2, 'gate desligado: comercial.proposta_itens do A e do B (superadmin)');
select is(pg_temp.ve($$select 1 from comercial.proposta_versoes where id in ('e0046500-0000-4000-8000-000000000109','e0046500-0000-4000-8000-00000000011d')$$), 2, 'gate desligado: comercial.proposta_versoes do A e do B (superadmin)');
select is(pg_temp.ve($$select 1 from comercial.proposta_forcos_piso where id in ('e0046500-0000-4000-8000-00000000010a','e0046500-0000-4000-8000-00000000011e')$$), 2, 'gate desligado: comercial.proposta_forcos_piso do A e do B (superadmin)');
select pg_temp.sair();
update config.sso_escopo_cliente_config set habilitado = true where id;

-- Gate ligado: usuário só do Financeiro com escopo no A
select pg_temp.como('e0046500-0000-4000-8000-000000000002','colaborador','{"financeiro":"escrita"}');
select is(pg_temp.ve($$select 1 from financeiro.lancamentos where id='e0046500-0000-4000-8000-00000000010e'$$), 1, 'financeiro.lancamentos positivo: A visível');
select is(pg_temp.ve($$select 1 from financeiro.lancamentos where id='e0046500-0000-4000-8000-000000000122'$$), 0, 'financeiro.lancamentos negativo: B invisível');
select is(pg_temp.ve($$select 1 from financeiro.lancamentos_eventos where id='e0046500-0000-4000-8000-000000000110'$$), 1, 'financeiro.lancamentos_eventos positivo: A visível');
select is(pg_temp.ve($$select 1 from financeiro.lancamentos_eventos where id='e0046500-0000-4000-8000-000000000124'$$), 0, 'financeiro.lancamentos_eventos negativo: B invisível');
select is(pg_temp.ve($$select 1 from financeiro.cobrancas where id='e0046500-0000-4000-8000-000000000111'$$), 1, 'financeiro.cobrancas positivo: A visível');
select is(pg_temp.ve($$select 1 from financeiro.cobrancas where id='e0046500-0000-4000-8000-000000000125'$$), 0, 'financeiro.cobrancas negativo: B invisível');
select is(pg_temp.ve($$select 1 from financeiro.cobrancas_eventos where id='e0046500-0000-4000-8000-000000000112'$$), 1, 'financeiro.cobrancas_eventos positivo: A visível');
select is(pg_temp.ve($$select 1 from financeiro.cobrancas_eventos where id='e0046500-0000-4000-8000-000000000126'$$), 0, 'financeiro.cobrancas_eventos negativo: B invisível');
select is(pg_temp.ve($$select 1 from financeiro.provisoes_imposto where lancamento_id='e0046500-0000-4000-8000-00000000010e'$$), 1, 'financeiro.provisoes_imposto positivo: A visível');
select is(pg_temp.ve($$select 1 from financeiro.provisoes_imposto where lancamento_id='e0046500-0000-4000-8000-000000000122'$$), 0, 'financeiro.provisoes_imposto negativo: B invisível');
select is(pg_temp.ve($$select 1 from financeiro.regua_envios where id='e0046500-0000-4000-8000-000000000113'$$), 1, 'financeiro.regua_envios positivo: A visível');
select is(pg_temp.ve($$select 1 from financeiro.regua_envios where id='e0046500-0000-4000-8000-000000000127'$$), 0, 'financeiro.regua_envios negativo: B invisível');
select is(pg_temp.ve($$select 1 from financeiro.extrato_transacoes where id='e0046500-0000-4000-8000-000000000114'$$), 1, 'financeiro.extrato_transacoes positivo: A visível');
select is(pg_temp.ve($$select 1 from financeiro.extrato_transacoes where id='e0046500-0000-4000-8000-000000000128'$$), 0, 'financeiro.extrato_transacoes negativo: B invisível');
select is(pg_temp.ve($$select 1 from financeiro.transferencias where id='e0046500-0000-4000-8000-000000000115'$$), 1, 'financeiro.transferencias positivo: A visível');
select is(pg_temp.ve($$select 1 from financeiro.transferencias where id='e0046500-0000-4000-8000-000000000129'$$), 0, 'financeiro.transferencias negativo: B invisível');
select is(pg_temp.ve($$select 1 from financeiro.contratos where id='e0046500-0000-4000-8000-00000000010d'$$), 1, 'financeiro.contratos positivo: A visível');
select is(pg_temp.ve($$select 1 from financeiro.contratos where id='e0046500-0000-4000-8000-000000000121'$$), 0, 'financeiro.contratos negativo: B invisível');
select is(pg_temp.ve($$select 1 from financeiro.regras_classificacao where id='e0046500-0000-4000-8000-000000000116'$$), 1, 'financeiro.regras_classificacao positivo: A visível');
select is(pg_temp.ve($$select 1 from financeiro.regras_classificacao where id='e0046500-0000-4000-8000-00000000012a'$$), 0, 'financeiro.regras_classificacao negativo: B invisível');
select is(pg_temp.ve($$select 1 from financeiro.lancamentos where id='e0046500-0000-4000-8000-00000000010e' and os_id is not null$$), 1, 'regra da fatia: lançamento do A ligado a OS visível a quem não lê PCM (helper sem RLS do PCM)');
select is(pg_temp.ve($$select 1 from financeiro.lancamentos where id='e0046500-0000-4000-8000-00000000012c'$$), 1, 'lançamento sem Cliente: segue só na regra de módulo');
select is(pg_temp.ve($$select 1 from financeiro.lancamentos where id='e0046500-0000-4000-8000-00000000013a'$$), 0, 'lançamento sem Cliente ligado a OS do B: invisível para quem só tem o A (referência conferida na leitura)');
select is(pg_temp.ve($$select 1 from financeiro.regras_classificacao where id='e0046500-0000-4000-8000-00000000012d'$$), 1, 'regra de classificação geral (sem Cliente): segue visível');
select throws_ok($$insert into financeiro.lancamentos(cliente_id,tipo,valor_centavos,data_competencia,categoria_id,status,data_vencimento) values ('e0046500-0000-4000-8000-00000000000b','entrada',1,current_date,(select id from financeiro.categorias where tipo='entrada' limit 1),'previsto',current_date)$$, '42501', null, 'lancamentos negativo: não lança no B');
select throws_ok($$insert into financeiro.lancamentos(cliente_id,tipo,valor_centavos,data_competencia,categoria_id,status,data_vencimento,os_id) values ('e0046500-0000-4000-8000-00000000000a','entrada',1,current_date,(select id from financeiro.categorias where tipo='entrada' limit 1),'previsto',current_date,'e0046500-0000-4000-8000-000000000117')$$, '42501', null, 'lancamentos negativo: cliente_id=A com OS do B');
select throws_ok($$insert into financeiro.lancamentos(cliente_id,tipo,valor_centavos,data_competencia,categoria_id,status,data_vencimento,contrato_id) values ('e0046500-0000-4000-8000-00000000000a','entrada',1,current_date,(select id from financeiro.categorias where tipo='entrada' limit 1),'previsto',current_date,'e0046500-0000-4000-8000-000000000121')$$, '42501', null, 'lancamentos negativo: cliente_id=A com contrato do B');
select lives_ok($$insert into financeiro.lancamentos(cliente_id,tipo,valor_centavos,data_competencia,categoria_id,status,data_vencimento,os_id,contrato_id) values ('e0046500-0000-4000-8000-00000000000a','entrada',1,current_date,(select id from financeiro.categorias where tipo='entrada' limit 1),'previsto',current_date,'e0046500-0000-4000-8000-000000000103','e0046500-0000-4000-8000-00000000010d')$$, 'lancamentos positivo: lança no A com OS e contrato do A');
select throws_ok($$insert into financeiro.cobrancas(lancamento_id,tipo,external_id,valor_centavos) values ('e0046500-0000-4000-8000-000000000122','pix','s46f5-x',1)$$, '42501', null, 'cobrancas negativo: não cobra lançamento do B');
select throws_ok($$insert into financeiro.transferencias(lancamento_saida_id,lancamento_entrada_id,conta_origem_id,conta_destino_id,valor_centavos,data) values ('e0046500-0000-4000-8000-00000000010f','e0046500-0000-4000-8000-000000000122','e0046500-0000-4000-8000-000000000100','e0046500-0000-4000-8000-000000000101',1,current_date)$$, '42501', null, 'transferencias negativo: perna de entrada do B');
select throws_ok($$select financeiro.fn_criar_plano_faturamento('e0046500-0000-4000-8000-00000000000b','[TESTE] plano B',100,10,current_date,null,null)$$, '42501', 'sem_acesso', 'fn_criar_plano_faturamento negativo: Cliente B');
select lives_ok($$select financeiro.fn_criar_plano_faturamento('e0046500-0000-4000-8000-00000000000a','[TESTE] plano A',100,10,current_date,null,null)$$, 'fn_criar_plano_faturamento positivo: Cliente A');
select throws_ok($$select financeiro.fn_encerrar_plano_faturamento('e0046500-0000-4000-8000-000000000121', current_date)$$, '42501', 'sem_acesso', 'MÉDIO-1 fn_encerrar_plano_faturamento negativo: plano do B');
select lives_ok($$select financeiro.fn_encerrar_plano_faturamento('e0046500-0000-4000-8000-00000000010d', current_date)$$, 'fn_encerrar_plano_faturamento positivo: plano do A');
select throws_ok($$select financeiro.sso_comprovante_autorizado('e0046500-0000-4000-8000-000000000122')$$, '42501', 'comprovante_nao_encontrado_ou_sem_acesso', 'MÉDIO-2 sso_comprovante_autorizado negativo: comprovante do B (mesma mensagem de não encontrado)');
select is(financeiro.sso_comprovante_autorizado('e0046500-0000-4000-8000-00000000010e'), 's46f5/a.pdf', 'sso_comprovante_autorizado positivo: comprovante do A');
select pg_temp.sair();

-- Gate ligado: Comercial com escopo no A
select pg_temp.como('e0046500-0000-4000-8000-000000000003','colaborador','{"comercial":"escrita"}');
select is(pg_temp.ve($$select 1 from comercial.oportunidades where id='e0046500-0000-4000-8000-000000000105'$$), 1, 'comercial.oportunidades positivo: A visível');
select is(pg_temp.ve($$select 1 from comercial.oportunidades where id='e0046500-0000-4000-8000-000000000119'$$), 0, 'comercial.oportunidades negativo: B invisível');
select is(pg_temp.ve($$select 1 from comercial.oportunidade_eventos where id='e0046500-0000-4000-8000-000000000106'$$), 1, 'comercial.oportunidade_eventos positivo: A visível');
select is(pg_temp.ve($$select 1 from comercial.oportunidade_eventos where id='e0046500-0000-4000-8000-00000000011a'$$), 0, 'comercial.oportunidade_eventos negativo: B invisível');
select is(pg_temp.ve($$select 1 from comercial.proposta_decisoes where id='e0046500-0000-4000-8000-00000000010b'$$), 1, 'comercial.proposta_decisoes positivo: A visível');
select is(pg_temp.ve($$select 1 from comercial.proposta_decisoes where id='e0046500-0000-4000-8000-00000000011f'$$), 0, 'comercial.proposta_decisoes negativo: B invisível');
select is(pg_temp.ve($$select 1 from comercial.contratos where id='e0046500-0000-4000-8000-00000000010c'$$), 1, 'comercial.contratos positivo: A visível');
select is(pg_temp.ve($$select 1 from comercial.contratos where id='e0046500-0000-4000-8000-000000000120'$$), 0, 'comercial.contratos negativo: B invisível');
select throws_ok($$insert into comercial.oportunidades(cliente_id,etapa_id,titulo) values ('e0046500-0000-4000-8000-00000000000b',(select id from comercial.etapas_funil order by ordem limit 1),'[TESTE] nova B')$$, '42501', null, 'oportunidades negativo: não cria oportunidade no B');
select throws_ok($$select * from pcm.fn_listar_assessments_conta('e0046500-0000-4000-8000-00000000000b')$$, '42501', 'sem_acesso', 'fn_listar_assessments_conta negativo: Cliente B');
select is((select count(*)::int from pcm.fn_listar_assessments_conta('e0046500-0000-4000-8000-00000000000a')), 1, 'fn_listar_assessments_conta positivo: assessment do A');
select throws_ok($$select * from pcm.fn_listar_itens_assessment('e0046500-0000-4000-8000-000000000118','e0046500-0000-4000-8000-00000000000b')$$, '42501', 'sem_acesso', 'fn_listar_itens_assessment negativo: Cliente B');
select throws_ok($$select pcm.fn_criar_assessment_pre_venda('e0046500-0000-4000-8000-00000000000b')$$, '42501', 'sem_acesso', 'fn_criar_assessment_pre_venda negativo: Cliente B');
select lives_ok($$select pcm.fn_criar_assessment_pre_venda('e0046500-0000-4000-8000-00000000000a')$$, 'fn_criar_assessment_pre_venda positivo: Cliente A');
select throws_ok($$select comercial.fn_ativar_contrato('e0046500-0000-4000-8000-000000000120')$$, '42501', 'sem_acesso', 'fn_ativar_contrato negativo: contrato do B (guarda pela linha travada)');
select throws_ok($$select comercial.fn_encerrar_contrato('e0046500-0000-4000-8000-000000000137','[TESTE] motivo', current_date)$$, '42501', 'sem_acesso', 'MÉDIO-1 fn_encerrar_contrato negativo: contrato do B');
select lives_ok($$select comercial.fn_encerrar_contrato('e0046500-0000-4000-8000-000000000132','[TESTE] motivo', current_date)$$, 'fn_encerrar_contrato positivo: contrato do A');
select throws_ok($$select marketing.fn_vincular_oportunidade('e0046500-0000-4000-8000-0000000000ee','e0046500-0000-4000-8000-000000000119')$$, '42501', 'sem_acesso', 'fn_vincular_oportunidade negativo: oportunidade do B');
select throws_ok($$select marketing.fn_vincular_oportunidade('e0046500-0000-4000-8000-0000000000ee','e0046500-0000-4000-8000-000000000105')$$, '22023', 'entrada_inexistente', 'fn_vincular_oportunidade positivo: oportunidade do A passa pela guarda (falha só por não haver entrada)');
select throws_matching($$insert into comercial.contratos(proposta_id,cliente_id,tipo,vigencia_inicio,created_by) values ('e0046500-0000-4000-8000-000000000136','e0046500-0000-4000-8000-00000000000a','residente',current_date,'e0046500-0000-4000-8000-000000000003')$$, 'row-level security|contrato_indisponivel', 'baixo (c): contrato do A com proposta do B recusado (policy de mesmo Cliente ou guarda do contrato)');
select throws_ok($$select marketing.fn_vincular_oportunidade('e0046500-0000-4000-8000-0000000000ee','e0046500-0000-4000-8000-0000000c0cff')$$, '42501', 'sem_acesso', 'nit #214: oportunidade inexistente dá o mesmo erro que a de outro Cliente (sem oráculo)');
select pg_temp.sair();
select pg_temp.como('e0046500-0000-4000-8000-0000000000c2','colaborador','{"comercial":"escrita"}');
select throws_ok($$insert into comercial.contratos(proposta_id,cliente_id,tipo,vigencia_inicio,created_by) values ('e0046500-0000-4000-8000-0000000c0c02','e0046500-0000-4000-8000-00000000000a','residente',current_date,'e0046500-0000-4000-8000-0000000000c2')$$, '42501', null, 'nit #214 / baixo (c): quem vê A e C não grava contrato do A com proposta do C (mesmo Cliente)');
select lives_ok($$insert into comercial.contratos(proposta_id,cliente_id,tipo,vigencia_inicio,created_by) values ('e0046500-0000-4000-8000-0000000c0c03','e0046500-0000-4000-8000-00000000000c','residente',current_date,'e0046500-0000-4000-8000-0000000000c2')$$, 'baixo (c) positivo: contrato do C com proposta do C');
select pg_temp.sair();

-- Propostas e custos (só superadmin hoje): prova com papeis_globais sem superadmin
update config.sso_escopo_cliente_config set papeis_globais = '{}' where id;
select pg_temp.como('e0046500-0000-4000-8000-000000000001','superadmin','{}');
select is(pg_temp.ve($$select 1 from comercial.propostas where id='e0046500-0000-4000-8000-000000000107'$$), 1, 'comercial.propostas positivo: A');
select is(pg_temp.ve($$select 1 from comercial.propostas where id='e0046500-0000-4000-8000-00000000011b'$$), 0, 'comercial.propostas negativo: B');
select is(pg_temp.ve($$select 1 from comercial.proposta_itens where id='e0046500-0000-4000-8000-000000000108'$$), 1, 'comercial.proposta_itens positivo: A');
select is(pg_temp.ve($$select 1 from comercial.proposta_itens where id='e0046500-0000-4000-8000-00000000011c'$$), 0, 'comercial.proposta_itens negativo: B');
select is(pg_temp.ve($$select 1 from comercial.proposta_versoes where id='e0046500-0000-4000-8000-000000000109'$$), 1, 'comercial.proposta_versoes positivo: A');
select is(pg_temp.ve($$select 1 from comercial.proposta_versoes where id='e0046500-0000-4000-8000-00000000011d'$$), 0, 'comercial.proposta_versoes negativo: B');
select is(pg_temp.ve($$select 1 from comercial.proposta_forcos_piso where id='e0046500-0000-4000-8000-00000000010a'$$), 1, 'comercial.proposta_forcos_piso positivo: A');
select is(pg_temp.ve($$select 1 from comercial.proposta_forcos_piso where id='e0046500-0000-4000-8000-00000000011e'$$), 0, 'comercial.proposta_forcos_piso negativo: B');
select is(pg_temp.ve($$select 1 from comercial.propostas where id='e0046500-0000-4000-8000-00000000012b'$$), 0, 'propostas negativo: legado com oportunidade do A e assessment do B fica invisível (helper confere os dois)');
select throws_ok($$select pcm.materializar_ocorrencias_preventivas('e0046500-0000-4000-8000-000000000139', current_date)$$, '42501', 'sem_acesso', 'materializar_ocorrencias_preventivas negativo: plano do B');
select lives_ok($$select pcm.materializar_ocorrencias_preventivas('e0046500-0000-4000-8000-000000000134', current_date)$$, 'materializar_ocorrencias_preventivas positivo: plano do A');
select throws_ok($$select pcm.fn_recalcular_totais_inspecao('e0046500-0000-4000-8000-000000000118')$$, '42501', 'sem_acesso', 'fn_recalcular_totais_inspecao negativo: inspeção do B');
select lives_ok($$select pcm.fn_recalcular_totais_inspecao('e0046500-0000-4000-8000-000000000104')$$, 'fn_recalcular_totais_inspecao positivo: inspeção do A');
select throws_ok($$insert into comercial.propostas(tipo,oportunidade_id) values ('simples','e0046500-0000-4000-8000-000000000119')$$, '42501', null, 'propostas negativo: proposta na oportunidade do B');
select throws_matching($$insert into comercial.propostas(tipo,oportunidade_id,assessment_id) values ('simples','e0046500-0000-4000-8000-000000000105','e0046500-0000-4000-8000-000000000118')$$, 'row-level security|vinculo_assessment|proposta_indisponivel', 'propostas negativo: oportunidade do A com assessment do B (RLS ou guarda de vínculo do assessment)');
select pg_temp.sair();
update config.sso_escopo_cliente_config set papeis_globais = array['superadmin'] where id;
select pg_temp.como('e0046500-0000-4000-8000-000000000001','superadmin','{}');
select is(pg_temp.ve($$select 1 from comercial.propostas where id in ('e0046500-0000-4000-8000-000000000107','e0046500-0000-4000-8000-00000000011b')$$), 2, 'superadmin global (padrão): propostas do A e do B');
select pg_temp.sair();

select * from finish();
rollback;
