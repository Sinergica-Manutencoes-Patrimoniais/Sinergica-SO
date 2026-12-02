-- E00-S34 · Massa FICTÍCIA do caderno de teste de negócio do Fabrício (01/12/2026).
-- Aplicada SÓ na pilha Supabase local "sso-caderno" por `subir-caderno-local.sh`, depois das
-- migrations da main. Nenhum dado real. Não é migration nem `db.seed`: não entra no pgTAP do CI
-- nem em produção. Mapa caso → dados → perfil: `MAPA.md` (mesma pasta).
--
-- Travas (todas antes da primeira escrita):
--   T1. `app.caderno_permitir_seed=sim` (só o script define, via PGOPTIONS no docker exec).
--   T2. Banco "virgem de dado real": todo e-mail em auth.users termina em .invalid.
--   T3. Nenhum secret no Vault (sem `*_project_url`/service key, os gatilhos pg_net do Auvo, do
--       Portal e do Zé não têm para onde chamar: integrações mortas por construção).
--   T4. Integrações desligadas: nenhuma linha ativa em config.integracoes.
--   T5. Conexão local: socket unix (docker exec) ou IP privado/loopback.
--
-- Ids fixos: prefixo `cade0000-…`. Idempotente: se o Cliente A já existe, não recria nada (para
-- uma massa limpa, `subir-caderno-local.sh --reset`).
\set ON_ERROR_STOP on

do $$
declare v_addr inet := inet_server_addr();
begin
  if coalesce(current_setting('app.caderno_permitir_seed', true), '') <> 'sim' then
    raise exception 'seed-caderno.sql só roda via subir-caderno-local.sh (app.caderno_permitir_seed=sim)';
  end if;
  if exists (select 1 from auth.users where email is null or lower(email) !~ '\.invalid$') then
    raise exception 'trava_anti_producao: há usuário com e-mail fora de .invalid; este banco não é a pilha local do caderno';
  end if;
  if exists (select 1 from vault.secrets) then
    raise exception 'trava_anti_producao: o Vault tem secrets; pilha do caderno precisa de Vault vazio (integrações mortas)';
  end if;
  if exists (select 1 from config.integracoes where ativo) then
    raise exception 'trava_anti_producao: há integração ativa em config.integracoes';
  end if;
  if v_addr is not null and not (v_addr << '10.0.0.0/8'::inet or v_addr << '172.16.0.0/12'::inet
      or v_addr << '192.168.0.0/16'::inet or v_addr << '127.0.0.0/8'::inet or v_addr = '::1'::inet) then
    raise exception 'trava_anti_producao: servidor % não é local', v_addr;
  end if;
end $$;

select exists (select 1 from pcm.clientes where id = 'cade0000-0000-4000-8000-00000000c00a') as caderno_ja_semeado \gset
\if :caderno_ja_semeado
  \echo '[caderno] massa já existe neste banco: nada recriado (use --reset para massa limpa).'
\else

\o /dev/null
begin;

-- ---------------------------------------------------------------------------------------------
-- 0) Ajudantes (pg_temp: somem no fim da sessão)
-- ---------------------------------------------------------------------------------------------
create function pg_temp.usuario(p_id uuid, p_email text, p_nome text, p_papel text, p_modulos text[])
returns void language plpgsql as $f$
declare m text;
begin
  insert into auth.users (id, instance_id, aud, role, email, encrypted_password, email_confirmed_at,
    raw_app_meta_data, raw_user_meta_data, created_at, updated_at, confirmation_token, recovery_token,
    email_change_token_new, email_change, email_change_token_current, phone_change, phone_change_token,
    reauthentication_token)
  values (p_id, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', p_email,
    extensions.crypt('caderno-local-somente', extensions.gen_salt('bf')), now(),
    '{"provider":"email","providers":["email"]}', jsonb_build_object('nome', p_nome), now(), now(),
    '', '', '', '', '', '', '', '');
  insert into auth.identities (id, user_id, provider_id, provider, identity_data, created_at, updated_at, last_sign_in_at)
  values (p_id, p_id, p_id, 'email',
    jsonb_build_object('sub', p_id, 'email', p_email, 'email_verified', true), now(), now(), now());
  insert into config.usuarios (user_id, papel, nome, ativo) values (p_id, p_papel, p_nome, true);
  foreach m in array coalesce(p_modulos, '{}') loop
    insert into config.usuario_modulos (user_id, modulo, nivel)
    values (p_id, split_part(m, ':', 1), split_part(m, ':', 2));
  end loop;
end $f$;

create function pg_temp.conceder(p_usuario uuid, p_acoes text[], p_cliente uuid)
returns void language sql as $f$
  insert into config.sso_concessoes (usuario_id, acao, cliente_id, ativa)
  select p_usuario, a, p_cliente, true from unnest(p_acoes) a
  on conflict (usuario_id, perfil_id, acao, cliente_id) do update set ativa = true;
$f$;

-- Age como o usuário (claims do hook de login), para RLS, gatilhos e matriz valerem como na tela.
create function pg_temp.como(p_usuario uuid) returns void language plpgsql as $f$
declare v_claims jsonb;
begin
  v_claims := config.custom_access_token_hook(jsonb_build_object('user_id', p_usuario,
    'claims', jsonb_build_object('sub', p_usuario, 'role', 'authenticated', 'aud', 'authenticated'))) -> 'claims';
  perform set_config('request.jwt.claims', v_claims::text, true);
  execute 'set local role authenticated';
end $f$;
create function pg_temp.sair() returns void language plpgsql as $f$
begin
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
end $f$;

-- Chamado + OS pelo caminho da tela "Nova OS" (mesmo desenho de E01-S188), e as fases só pelo RPC
-- do Kanban, uma transição permitida por vez. Roda como o ator (chamar entre como()/sair()).
create function pg_temp.chamado_os(p_ch uuid, p_os uuid, p_cliente uuid, p_titulo text, p_fases text[],
  p_categoria text default 'corretiva')
returns text language plpgsql as $f$
declare v_numero text; v_passo text; v_res record; v_ator uuid := auth.uid();
begin
  v_numero := pcm.fn_proximo_numero_chamado();
  insert into pcm.chamados (id, numero, cliente_id, titulo, descricao, origem, created_by, updated_by)
    values (p_ch, v_numero, p_cliente, p_titulo, 'Massa fictícia do caderno (pilha local). Não executar em campo.', 'manual', v_ator, v_ator);
  insert into pcm.chamados_eventos (chamado_id, tipo, metadata)
    values (p_ch, 'criado', jsonb_build_object('numero', v_numero, 'auto', true));
  insert into pcm.ordens_servico (id, numero, client_id, titulo, descricao, categoria, status, prioridade,
      gravidade, urgencia, tendencia, origem, created_by, chamado_id)
    values (p_os, v_numero, p_cliente, p_titulo, 'Massa fictícia do caderno (pilha local).', p_categoria,
      'solicitacao', 'media', 3, 3, 3, 'solicitacao_cliente', v_ator, p_ch);
  update pcm.chamados set status = 'convertido_os', ordem_servico_id = p_os, updated_at = now(), updated_by = v_ator
    where id = p_ch;
  insert into pcm.chamados_eventos (chamado_id, tipo, metadata)
    values (p_ch, 'os_gerada', jsonb_build_object('ordemServicoId', p_os));
  foreach v_passo in array coalesce(p_fases, '{}') loop
    select * into v_res from pcm.fn_operacao_alterar_status_lote(array[p_os], v_passo);
    if v_res.sucesso is not true then
      raise exception 'transicao_recusada: % para %: %', p_titulo, v_passo, v_res.erro;
    end if;
  end loop;
  return v_numero;
end $f$;

-- Cadeia preventiva fictícia (mesmo desenho de seed-backlog-e2e.sql / E01-S193): plano aprovado →
-- rotina no sistema → ocorrência → retorno com respostas Não OK → Pendências técnicas.
create function pg_temp.cadeia_pendencias(
  p_cliente uuid, p_sistema uuid, p_perguntas text[], p_semente integer, p_tarefa_campo bigint default null
)
returns uuid language plpgsql as $f$
declare
  ator constant uuid := 'cade0000-0000-4000-8000-000000000001';
  qst uuid := gen_random_uuid(); tip uuid := gen_random_uuid();
  pla uuid := gen_random_uuid(); ver uuid := gen_random_uuid(); rot uuid := gen_random_uuid();
  rlog uuid := gen_random_uuid(); leg uuid := gen_random_uuid(); oco uuid := gen_random_uuid();
  prep uuid := gen_random_uuid(); cic uuid := gen_random_uuid(); os uuid := gen_random_uuid();
  ret uuid := gen_random_uuid(); resp uuid; perguntas jsonb;
  contratos_perguntas jsonb; contratos_evidencias jsonb; i integer;
  auvo_base integer := 1990000000 + p_semente * 10;
begin
  select jsonb_agg(jsonb_build_object('id', 'p' || n, 'texto', t) order by n),
         jsonb_agg(jsonb_build_object('rotinaId', rot, 'questionarioId', qst, 'perguntaId', 'p' || n, 'obrigatoria', true) order by n),
         jsonb_agg(jsonb_build_object('rotinaId', rot, 'questionarioId', qst, 'perguntaId', 'p' || n, 'exigida', n = 2) order by n)
    into perguntas, contratos_perguntas, contratos_evidencias
    from unnest(p_perguntas) with ordinality as x(t, n);
  insert into pcm.questionarios(id, auvo_id, nome, ativo) values (qst, auvo_base, 'Inspeção de quadro (Caderno)', true);
  insert into pcm.tipos_tarefa(id, nome, auvo_id, created_by, updated_by) values (tip, 'Preventiva (Caderno)', auvo_base + 1, ator, ator);
  insert into pcm.planos_manutencao(id, cliente_id, nome, created_by) values (pla, p_cliente, 'Plano aprovado fictício (Caderno)', ator);
  insert into pcm.plano_versoes(id, plano_id, numero, estado, snapshot, created_by) values (ver, pla, 1, 'aprovado',
    jsonb_build_object('rotinas', jsonb_build_array(jsonb_build_object(
      'id', rot, 'rotina_logica_id', rlog, 'alvo_tipo', 'sistema', 'sistema_id', p_sistema,
      'modo', 'calendario', 'questionario_id', qst,
      'questionario', jsonb_build_object('id', qst, 'perguntas', perguntas))),
      'contratos_perguntas', contratos_perguntas, 'contratos_evidencias', contratos_evidencias), ator);
  insert into pcm.rotinas_manutencao(id, rotina_logica_id, plano_id, versao_id, nome, alvo_tipo, sistema_id, modo, created_by)
    values (rot, rlog, pla, ver, 'Inspeção mensal do quadro (Caderno)', 'sistema', p_sistema, 'calendario', ator);
  insert into pcm.planos_preventivos(id, cliente_id, sistema_id, questionario_id, tipo_tarefa_id, nome, primeira_data, intervalo_unidade, intervalo_n, created_by)
    values (leg, p_cliente, p_sistema, qst, tip, 'Preventiva mensal do quadro (Caderno)', current_date, 'meses', 1, ator);
  insert into pcm.ocorrencias_preventivas(id, plano_id, indice, vencimento, chave_externa)
    values (oco, leg, 0, current_date, 'caderno-' || oco);
  insert into pcm.ocorrencias_rotina_preparadas(id, plano_id, versao_id, rotina_id, rotina_logica_id, alvo_tipo, alvo_id, ciclo, vencimento_original, tolerancia_antes, tolerancia_depois, created_by)
    values (prep, pla, ver, rot, rlog, 'sistema', p_sistema, 0, current_date, 0, 0, ator);
  insert into pcm.ciclos_rotina_identidades(id, rotina_logica_id, alvo_tipo, alvo_id, created_by) values (cic, rlog, 'sistema', p_sistema, ator);
  insert into pcm.ocorrencias_rotina_vinculos(ocorrencia_preparada_id, ciclo_id, ocorrencia_legada_id, created_by) values (prep, cic, oco, ator);
  if p_tarefa_campo is not null then
    -- PLN-02: OS legada sem Chamado, sem retorno e sem achado pré-gravados.
    insert into pcm.ordens_servico(id, client_id, numero, titulo, categoria, status, prioridade, origem,
      created_by, updated_at, ocorrencia_preventiva_id, auvo_task_id)
      values (os, p_cliente, 'CAD-PREV-' || p_semente, 'Preventiva em execução do QD-01 (Caderno)', 'preventiva',
        'em_execucao', 'media', 'manual', ator, now(), oco, p_tarefa_campo);
    return os;
  end if;
  insert into pcm.ordens_servico(id, client_id, numero, titulo, categoria, status, prioridade, origem, created_by, ocorrencia_preventiva_id)
    values (os, p_cliente, 'CAD-PREV-' || p_semente, 'Preventiva executada com Não OK (Caderno)', 'corretiva', 'finalizado', 'media', 'manual', ator, oco);
  insert into pcm.retorno_os_preparado(id, cliente_id, os_id, versao_id, rotina_id, chave_evento, origem)
    values (ret, p_cliente, os, ver, rot, 'caderno-' || ret, 'manual_declarado');
  for i in 1 .. cardinality(p_perguntas) loop
    resp := gen_random_uuid();
    insert into pcm.respostas_os_preparadas(id, retorno_id, chave_pergunta, resultado, obrigatoria) values (resp, ret, 'p' || i, 'nao_ok', true);
    insert into pcm.sso_pendencias_tecnicas(id, cliente_id, resposta_id, retorno_id, os_id, ocorrencia_id, rotina_id, alvo_tipo, alvo_id, pergunta)
      values (gen_random_uuid(), p_cliente, resp, ret, os, oco, rot, 'sistema', p_sistema, 'p' || i);
  end loop;
  return os;
end $f$;

-- ---------------------------------------------------------------------------------------------
-- 1) Usuários por perfil (domínio .invalid; senha única, só vale nesta pilha local)
-- ---------------------------------------------------------------------------------------------
select pg_temp.usuario('cade0000-0000-4000-8000-000000000001', 'caderno-admin@sinergica.invalid',
  'Administrador (Caderno)', 'superadmin', null);
select pg_temp.usuario('cade0000-0000-4000-8000-000000000002', 'caderno-gestor-pcm@sinergica.invalid',
  'Gestor PCM (Caderno)', 'supervisor',
  array['pcm:escrita','operacao:escrita','comercial:escrita','financeiro:escrita','gestao:leitura']);
select pg_temp.usuario('cade0000-0000-4000-8000-000000000003', 'caderno-operador-pcm@sinergica.invalid',
  'Operador PCM (Caderno)', 'colaborador', array['pcm:escrita','operacao:escrita']);
select pg_temp.usuario('cade0000-0000-4000-8000-000000000004', 'caderno-inspetor@sinergica.invalid',
  'Inspetor (Caderno)', 'colaborador', array['pcm:escrita']);
select pg_temp.usuario('cade0000-0000-4000-8000-000000000005', 'caderno-financeiro@sinergica.invalid',
  'Financeiro (Caderno)', 'colaborador', array['financeiro:escrita','pcm:escrita']);
select pg_temp.usuario('cade0000-0000-4000-8000-000000000006', 'caderno-comercial@sinergica.invalid',
  'Comercial (Caderno)', 'colaborador', array['comercial:escrita','pcm:leitura']);
select pg_temp.usuario('cade0000-0000-4000-8000-000000000007', 'caderno-revogavel@sinergica.invalid',
  'Conta a revogar (Caderno)', 'colaborador', array['pcm:leitura']);
select pg_temp.usuario('cade0000-0000-4000-8000-000000000008', 'caderno-sindico-a@condominio-a.invalid',
  'Síndico do Cliente A (Caderno)', 'cliente-sindico', null);
select pg_temp.usuario('cade0000-0000-4000-8000-000000000009', 'caderno-sindico-b@condominio-b.invalid',
  'Síndico do Cliente B (Caderno)', 'cliente-sindico', null);

-- ---------------------------------------------------------------------------------------------
-- 2) Clientes fictícios (sem CNPJ). auvo_id fictício (99000000x) só para o simulador de retorno
--    resolver o cliente; o outbox do Auvo pode ganhar linha, mas nada drena (Vault vazio, T3).
-- ---------------------------------------------------------------------------------------------
insert into pcm.clientes (id, nome, sigla, tipo, status_comercial, ativo, cidade, estado, auvo_id,
  contato_nome, contato_email, created_by)
values
  ('cade0000-0000-4000-8000-00000000c00a', 'Cliente A — Condomínio Fictício Aurora (Caderno)', 'CAA', 'cliente', 'ativo', true,
   'Cidade Fictícia', 'SP', 990000001, 'Síndico A (fictício)', 'contato@condominio-a.invalid', 'cade0000-0000-4000-8000-000000000001'),
  ('cade0000-0000-4000-8000-00000000c00b', 'Cliente B — Condomínio Fictício Boreal (Caderno)', 'CAB', 'cliente', 'ativo', true,
   'Cidade Fictícia', 'SP', 990000002, 'Síndico B (fictício)', 'contato@condominio-b.invalid', 'cade0000-0000-4000-8000-000000000001'),
  ('cade0000-0000-4000-8000-00000000c00c', 'Cliente C — Cadastro vazio para EST-01 (Caderno)', 'CAC', 'cliente', 'ativo', true,
   'Cidade Fictícia', 'SP', null, null, 'contato@condominio-c.invalid', 'cade0000-0000-4000-8000-000000000001');

insert into config.usuario_cliente (user_id, cliente_id) values
  ('cade0000-0000-4000-8000-000000000008', 'cade0000-0000-4000-8000-00000000c00a'),
  ('cade0000-0000-4000-8000-000000000009', 'cade0000-0000-4000-8000-00000000c00b');

-- ---------------------------------------------------------------------------------------------
-- 3) Concessões de capacidade. Gestor: todas as ações do PCM/Comercial no Cliente A e no C, nada
--    no B (ADM-01: "Cliente B fora do escopo"). Operador: só leitura de cadastro (é a conta "sem a
--    capacidade em teste"). Financeiro e Comercial: concessões no A. Para FIN-01, Gestor e
--    Financeiro têm no A as duas capacidades exigidas pelo ADR-0135 para declarar o repasse.
-- ---------------------------------------------------------------------------------------------
select pg_temp.conceder('cade0000-0000-4000-8000-000000000002', array[
  'anexo_os.publicar','backlog.promover','cadastro.aprovar','cadastro.gerir','cadastro.ler','capacidade.gerir',
  'chamado.continuacao.sugerir','chamado.encerrar','chamado.escopo.gerir','chamado.os.criar','codigo.substituir',
  'custo.ler','despesa_visita.gerir','execucao.contingencia_auvo','execucao.validar','integracao.reconciliar',
  'material.gerir','orcamento.dispensar','orcamento.emitir','orcamento.excecao_preco','orcamento.operacional.ler',
  'plano.gerir','visita.cancelar','visita.confirmar'], c.id)
from (values ('cade0000-0000-4000-8000-00000000c00a'::uuid), ('cade0000-0000-4000-8000-00000000c00c'::uuid)) c(id);
select pg_temp.conceder('cade0000-0000-4000-8000-000000000002', array['faturavel.efetivar'], 'cade0000-0000-4000-8000-00000000c00a');
select pg_temp.conceder('cade0000-0000-4000-8000-000000000003', array['cadastro.ler'], 'cade0000-0000-4000-8000-00000000c00a');
select pg_temp.conceder('cade0000-0000-4000-8000-000000000004', array['cadastro.ler','cadastro.gerir'], 'cade0000-0000-4000-8000-00000000c00a');
select pg_temp.conceder('cade0000-0000-4000-8000-000000000005', array['faturavel.efetivar','custo.ler','orcamento.operacional.ler','despesa_visita.gerir'], 'cade0000-0000-4000-8000-00000000c00a');
select pg_temp.conceder('cade0000-0000-4000-8000-000000000006', array['orcamento.emitir','orcamento.operacional.ler','orcamento.dispensar','custo.ler'], 'cade0000-0000-4000-8000-00000000c00a');
-- O administrador (superadmin) recebe as mesmas do Gestor no A: papel não basta nas RPCs mediadas.
select pg_temp.conceder('cade0000-0000-4000-8000-000000000001', array(select codigo from config.sso_acoes), 'cade0000-0000-4000-8000-00000000c00a');
-- PLN-02: a triagem global fica com o administrador de teste.
select pg_temp.conceder('cade0000-0000-4000-8000-000000000001', array['integracao.reconciliar'], null);

-- ---------------------------------------------------------------------------------------------
-- 4) Estrutura do Cliente A (EST-01/EST-02, INS-01, BKL-01)
--    Torre A → 6º andar → Hall (sub-local) · Torre A → Casa de Bombas
--    Hall: sistema QD-01, sistema Extintores Torre A (EXT-05, EXT-06), grupo Luminárias (qtd 3)
--    Cobertura: sistema VRF Torre A (condensadora + 2 evaporadoras)
-- ---------------------------------------------------------------------------------------------
insert into pcm.areas (id, cliente_id, nome, sigla, ordem, created_by) values
  ('cade0000-0000-4000-8000-0000000a0001', 'cade0000-0000-4000-8000-00000000c00a', 'Torre A', 'TRA', 1, 'cade0000-0000-4000-8000-000000000001');
insert into pcm.locais (id, area_id, parent_id, nome, ordem, created_by) values
  ('cade0000-0000-4000-8000-0000000b0001', 'cade0000-0000-4000-8000-0000000a0001', null, '6º andar', 1, 'cade0000-0000-4000-8000-000000000001'),
  ('cade0000-0000-4000-8000-0000000b0002', 'cade0000-0000-4000-8000-0000000a0001', 'cade0000-0000-4000-8000-0000000b0001', 'Hall', 1, 'cade0000-0000-4000-8000-000000000001'),
  ('cade0000-0000-4000-8000-0000000b0003', 'cade0000-0000-4000-8000-0000000a0001', null, 'Casa de Bombas', 2, 'cade0000-0000-4000-8000-000000000001'),
  ('cade0000-0000-4000-8000-0000000b0004', 'cade0000-0000-4000-8000-0000000a0001', null, 'Cobertura', 3, 'cade0000-0000-4000-8000-000000000001');

insert into pcm.sistemas (id, cliente_id, area_id, local_id, nome, codigo, categoria_id, descricao, created_by)
select v.id, 'cade0000-0000-4000-8000-00000000c00a', 'cade0000-0000-4000-8000-0000000a0001', v.local_id, v.nome, v.codigo,
       (select id from pcm.equipamento_categorias where nome = v.cat and deleted_at is null limit 1), v.descr,
       'cade0000-0000-4000-8000-000000000001'
from (values
  ('cade0000-0000-4000-8000-0000000d0001'::uuid, 'cade0000-0000-4000-8000-0000000b0002'::uuid, 'QD-01', 'QD-01', 'Elétrica', 'Quadro de distribuição do Hall (fictício)'),
  ('cade0000-0000-4000-8000-0000000d0002'::uuid, 'cade0000-0000-4000-8000-0000000b0002'::uuid, 'Extintores Torre A', 'EXT-TRA', 'PCI (Prevenção e Combate a Incêndio)', 'Sistema de extintores da Torre A (fictício)'),
  ('cade0000-0000-4000-8000-0000000d0003'::uuid, 'cade0000-0000-4000-8000-0000000b0004'::uuid, 'VRF Torre A', 'VRF-TRA', 'Climatização', 'Sistema VRF: 1 condensadora e 2 evaporadoras (fictício)'),
  ('cade0000-0000-4000-8000-0000000d0004'::uuid, 'cade0000-0000-4000-8000-0000000b0003'::uuid, 'Bombas de recalque', 'BOM-TRA', null, 'Conjunto de bombas da Casa de Bombas (fictício)')
) v(id, local_id, nome, codigo, cat, descr);

-- EST-02/AUV-01: correspondências da fixture /v2/equipments do stub local.
update pcm.sistemas
set auvo_equipment_id = case codigo when 'QD-01' then 990300001 when 'EXT-TRA' then 990300002 end
where id in ('cade0000-0000-4000-8000-0000000d0001', 'cade0000-0000-4000-8000-0000000d0002');

insert into pcm.equipamentos (id, client_id, area_id, local_id, nome, identificador, tipo, categoria_id, created_by)
select v.id, 'cade0000-0000-4000-8000-00000000c00a', 'cade0000-0000-4000-8000-0000000a0001', v.local_id, v.nome, v.ident, 'equipamento',
       (select id from pcm.equipamento_categorias where nome = v.cat and deleted_at is null limit 1), 'cade0000-0000-4000-8000-000000000001'
from (values
  ('cade0000-0000-4000-8000-0000000e0005'::uuid, 'cade0000-0000-4000-8000-0000000b0002'::uuid, 'Extintor PQS 6 kg', 'EXT-05', 'PCI (Prevenção e Combate a Incêndio)'),
  ('cade0000-0000-4000-8000-0000000e0006'::uuid, 'cade0000-0000-4000-8000-0000000b0002'::uuid, 'Extintor CO2 6 kg', 'EXT-06', 'PCI (Prevenção e Combate a Incêndio)'),
  ('cade0000-0000-4000-8000-0000000e0010'::uuid, 'cade0000-0000-4000-8000-0000000b0004'::uuid, 'Condensadora VRF', 'VRF-CD-01', 'Climatização'),
  ('cade0000-0000-4000-8000-0000000e0011'::uuid, 'cade0000-0000-4000-8000-0000000b0001'::uuid, 'Evaporadora VRF 6º andar 1', 'VRF-EV-01', 'Climatização'),
  ('cade0000-0000-4000-8000-0000000e0012'::uuid, 'cade0000-0000-4000-8000-0000000b0001'::uuid, 'Evaporadora VRF 6º andar 2', 'VRF-EV-02', 'Climatização')
) v(id, local_id, nome, ident, cat);

insert into pcm.sistema_itens (sistema_id, item_id, created_by) values
  ('cade0000-0000-4000-8000-0000000d0002', 'cade0000-0000-4000-8000-0000000e0005', 'cade0000-0000-4000-8000-000000000001'),
  ('cade0000-0000-4000-8000-0000000d0002', 'cade0000-0000-4000-8000-0000000e0006', 'cade0000-0000-4000-8000-000000000001'),
  ('cade0000-0000-4000-8000-0000000d0003', 'cade0000-0000-4000-8000-0000000e0010', 'cade0000-0000-4000-8000-000000000001'),
  ('cade0000-0000-4000-8000-0000000d0003', 'cade0000-0000-4000-8000-0000000e0011', 'cade0000-0000-4000-8000-000000000001'),
  ('cade0000-0000-4000-8000-0000000d0003', 'cade0000-0000-4000-8000-0000000e0012', 'cade0000-0000-4000-8000-000000000001');

insert into pcm.grupos_quantitativos (id, cliente_id, local_id, categoria_id, nome, quantidade, created_by, updated_by)
select 'cade0000-0000-4000-8000-0000000f0001', 'cade0000-0000-4000-8000-00000000c00a', 'cade0000-0000-4000-8000-0000000b0002',
       id, 'Luminárias do Hall (sem etiqueta individual)', 3, 'cade0000-0000-4000-8000-000000000001', 'cade0000-0000-4000-8000-000000000001'
from pcm.equipamento_categorias where nome = 'Elétrica' and deleted_at is null limit 1;

-- Cliente B: um sistema próprio (isolamento por cliente).
insert into pcm.areas (id, cliente_id, nome, ordem, created_by) values
  ('cade0000-0000-4000-8000-0000000a000b', 'cade0000-0000-4000-8000-00000000c00b', 'Bloco Único B', 1, 'cade0000-0000-4000-8000-000000000001');
insert into pcm.sistemas (id, cliente_id, area_id, nome, codigo, created_by) values
  ('cade0000-0000-4000-8000-0000000d000b', 'cade0000-0000-4000-8000-00000000c00b', 'cade0000-0000-4000-8000-0000000a000b', 'QD-B', 'QD-B', 'cade0000-0000-4000-8000-000000000001');

-- ---------------------------------------------------------------------------------------------
-- 5) Inspeções (INS-01): Diagnóstico Inicial (antigo Assessment) e Inspeção predial com
--    inconformidades a encaminhar. Fotos: caminho fictício (não há arquivo; ver MAPA.md).
-- ---------------------------------------------------------------------------------------------
insert into pcm.inspecoes (id, client_id, titulo, codigo, data_inspecao, status, inspetor, escopo, e_assessment, motivo_assessment,
  total_itens, itens_conformes, itens_nao_conformes, created_by)
values
  ('cade0000-0000-4000-8000-000000001001', 'cade0000-0000-4000-8000-00000000c00a', 'Diagnóstico Inicial — Cliente A (Caderno)', 'DI-CAD-01',
   current_date - 20, 'concluida', 'Inspetor (Caderno)', 'Levantamento inicial do contrato', true, 'inicio', 2, 1, 1, 'cade0000-0000-4000-8000-000000000004'),
  ('cade0000-0000-4000-8000-000000001002', 'cade0000-0000-4000-8000-00000000c00a', 'Inspeção Predial — Torre A (Caderno)', 'IP-CAD-01',
   current_date - 5, 'concluida', 'Inspetor (Caderno)', 'Inspeção predial periódica', false, null, 3, 1, 2, 'cade0000-0000-4000-8000-000000000004');
insert into pcm.inspecao_itens (id, inspecao_id, client_id, sistema, localizacao, identificacao, descricao, resultado, severidade,
  recomendacao, foto_urls, ordem, gravidade, urgencia, tendencia, created_by)
values
  ('cade0000-0000-4000-8000-000000001101', 'cade0000-0000-4000-8000-000000001001', 'cade0000-0000-4000-8000-00000000c00a', 'eletrico',
   'Torre A / 6º andar / Hall', 'QD-01', 'Quadro QD-01 sem identificação dos circuitos', 'nao_conforme', 'media',
   'Identificar os circuitos', '["caderno/ficticio/qd-01-diagnostico.jpg"]', 1, 4, 4, 3, 'cade0000-0000-4000-8000-000000000004'),
  ('cade0000-0000-4000-8000-000000001102', 'cade0000-0000-4000-8000-000000001001', 'cade0000-0000-4000-8000-00000000c00a', 'incendio',
   'Torre A / 6º andar / Hall', 'EXT-05', 'Extintor dentro da validade', 'conforme', 'baixa', null, '[]', 2, null, null, null, 'cade0000-0000-4000-8000-000000000004'),
  ('cade0000-0000-4000-8000-000000001201', 'cade0000-0000-4000-8000-000000001002', 'cade0000-0000-4000-8000-00000000c00a', 'hidrossanitario',
   'Torre A / Casa de Bombas', 'Bombas de recalque', 'Vazamento no barrilete da bomba 2', 'nao_conforme', 'alta',
   'Substituir a vedação do barrilete', '["caderno/ficticio/barrilete.jpg"]', 1, 4, 4, 3, 'cade0000-0000-4000-8000-000000000004'),
  ('cade0000-0000-4000-8000-000000001202', 'cade0000-0000-4000-8000-000000001002', 'cade0000-0000-4000-8000-00000000c00a', 'areas_comuns',
   'Torre A / 6º andar / Hall', 'Porta de acesso', 'Mola aérea da porta do Hall desregulada', 'nao_conforme', 'media',
   'Regular a mola aérea', '[]', 2, 2, 3, 2, 'cade0000-0000-4000-8000-000000000004'),
  ('cade0000-0000-4000-8000-000000001203', 'cade0000-0000-4000-8000-000000001002', 'cade0000-0000-4000-8000-00000000c00a', 'eletrico',
   'Torre A / 6º andar / Hall', 'QD-01', 'Aterramento do QD-01 conferido', 'conforme', 'baixa', null, '[]', 3, null, null, null, 'cade0000-0000-4000-8000-000000000004');

-- ---------------------------------------------------------------------------------------------
-- 6) Quatro achados do QD-01 (BKL-01/BKL-02, PLN-02): Pendências técnicas de uma preventiva Não OK.
--    Cliente B tem uma Pendência própria, sem concessão ao Gestor (isolamento).
-- ---------------------------------------------------------------------------------------------
select pg_temp.cadeia_pendencias('cade0000-0000-4000-8000-00000000c00a', 'cade0000-0000-4000-8000-0000000d0001', array[
  'Disjuntor geral com aquecimento', 'Diagrama unifilar ausente',
  'Identificação dos circuitos ilegível', 'Aterramento sem continuidade'], 1);
select pg_temp.cadeia_pendencias('cade0000-0000-4000-8000-00000000c00b', 'cade0000-0000-4000-8000-0000000d000b',
  array['Pendência do Cliente B (não deve aparecer no A)'], 2);
select pg_temp.cadeia_pendencias('cade0000-0000-4000-8000-00000000c00a', 'cade0000-0000-4000-8000-0000000d0001',
  array['Aperto dos bornes', 'Identificação ausente no QD-01', 'Verificação opcional', 'Limpeza do filtro'], 3, 990200003);

-- ---------------------------------------------------------------------------------------------
-- 7) Técnicos fictícios (sem Auvo real: auvo_user_id fictício só para o simulador de retorno)
-- ---------------------------------------------------------------------------------------------
insert into pcm.funcionarios (id, nome, cargo, equipe, ativo, auvo_user_id, jornada_diaria_horas, email, created_by) values
  ('cade0000-0000-4000-8000-0000000f1001', 'Técnico Fictício Ana (Caderno)', 'Técnico de manutenção', 'Equipe Caderno', true, 990100001, 8, 'tecnico-ana@sinergica.invalid', 'cade0000-0000-4000-8000-000000000001'),
  ('cade0000-0000-4000-8000-0000000f1002', 'Técnico Fictício Bruno (Caderno)', 'Eletricista', 'Equipe Caderno', true, 990100002, 8, 'tecnico-bruno@sinergica.invalid', 'cade0000-0000-4000-8000-000000000001');

-- ---------------------------------------------------------------------------------------------
-- 8) Chamados e OS do Cliente A, como o Gestor PCM (RLS, gatilhos e matriz do quadro valem).
--    Números CH-XXXX saem da sequência local.
-- ---------------------------------------------------------------------------------------------
select pg_temp.como('cade0000-0000-4000-8000-000000000002');
select pg_temp.chamado_os('cade0000-0000-4000-8000-0000000c1001', 'cade0000-0000-4000-8000-000000051001', 'cade0000-0000-4000-8000-00000000c00a',
  'Troca de lâmpadas do Hall — em Solicitação (Caderno)', '{}');
select pg_temp.chamado_os('cade0000-0000-4000-8000-0000000c1002', 'cade0000-0000-4000-8000-000000051002', 'cade0000-0000-4000-8000-00000000c00a',
  'Regular mola da porta — em Planejamento (Caderno)', array['planejamento']);
select pg_temp.chamado_os('cade0000-0000-4000-8000-0000000c1003', 'cade0000-0000-4000-8000-000000051003', 'cade0000-0000-4000-8000-00000000c00a',
  'Vazamento no barrilete — em Execução (Caderno)', array['planejamento','em_execucao']);
select pg_temp.chamado_os('cade0000-0000-4000-8000-0000000c1004', 'cade0000-0000-4000-8000-000000051004', 'cade0000-0000-4000-8000-00000000c00a',
  'Reparo de tomada — Validação PCM com evidências completas (Caderno)', array['planejamento','em_execucao','validacao_pcm']);
select pg_temp.chamado_os('cade0000-0000-4000-8000-0000000c1005', 'cade0000-0000-4000-8000-000000051005', 'cade0000-0000-4000-8000-00000000c00a',
  'Pintura de rodapé — Validação PCM incompleta (Caderno)', array['planejamento','em_execucao','validacao_pcm']);
select pg_temp.chamado_os('cade0000-0000-4000-8000-0000000c1006', 'cade0000-0000-4000-8000-000000051006', 'cade0000-0000-4000-8000-00000000c00a',
  'Limpeza de calha — Finalizada (Caderno)', array['planejamento','em_execucao','validacao_pcm']);  -- finaliza após o vínculo à visita (passo 9)
select pg_temp.chamado_os('cade0000-0000-4000-8000-0000000c1007', 'cade0000-0000-4000-8000-000000051007', 'cade0000-0000-4000-8000-00000000c00a',
  'Preventiva mensal do QD-01 — mês vigente (Caderno)', array['planejamento'], 'preventiva');
select pg_temp.chamado_os('cade0000-0000-4000-8000-0000000c1008', 'cade0000-0000-4000-8000-000000051008', 'cade0000-0000-4000-8000-00000000c00a',
  'Levantamento de luminárias do Hall (Caderno)', array['planejamento'], 'levantamento');
select pg_temp.chamado_os('cade0000-0000-4000-8000-0000000c1009', 'cade0000-0000-4000-8000-000000051009', 'cade0000-0000-4000-8000-00000000c00a',
  'Troca de vedação — aguardando material (Caderno)', array['planejamento']);
select pg_temp.chamado_os('cade0000-0000-4000-8000-0000000c1010', 'cade0000-0000-4000-8000-000000051010', 'cade0000-0000-4000-8000-00000000c00a',
  'Visita A do T−24 — revisão do QD-01 (Caderno)', array['planejamento']);
select pg_temp.chamado_os('cade0000-0000-4000-8000-0000000c1011', 'cade0000-0000-4000-8000-000000051011', 'cade0000-0000-4000-8000-00000000c00a',
  'Visita B do T−24 — reaperto de conexões (Caderno)', array['planejamento']);
select pg_temp.chamado_os('cade0000-0000-4000-8000-0000000c1012', 'cade0000-0000-4000-8000-000000051012', 'cade0000-0000-4000-8000-00000000c00a',
  'Falha de envio simulada ao Auvo (Caderno)', array['planejamento']);
select pg_temp.sair();

-- AUV-01: ambas as corretivas têm tipo exportável e o mesmo sistema fictício.
update pcm.ordens_servico
set sistema_id = 'cade0000-0000-4000-8000-0000000d0001',
    tipo_tarefa_id = (select id from pcm.tipos_tarefa where auvo_id = 1990000011)
where id in ('cade0000-0000-4000-8000-000000051010', 'cade0000-0000-4000-8000-000000051011');

-- Chamado só aberto (fila Solicitações, sem OS) e Chamado em Demanda (OS-01 compara as filas).
insert into pcm.chamados (id, numero, cliente_id, titulo, descricao, origem, status, created_by, updated_by)
values
  ('cade0000-0000-4000-8000-0000000c1020', pcm.fn_proximo_numero_chamado(), 'cade0000-0000-4000-8000-00000000c00a',
   'Solicitação do síndico — infiltração na garagem (Caderno)', 'Massa fictícia do caderno.', 'cliente_portal', 'aberto',
   'cade0000-0000-4000-8000-000000000002', 'cade0000-0000-4000-8000-000000000002'),
  -- AUV-02 ao vivo: Chamado aberto SEM OS, para o testador referenciar no simulador (o …c1020 recebe
  -- a OS do "Ruído na porta" abaixo; uma segunda OS no mesmo Chamado exige o comando 1:N).
  ('cade0000-0000-4000-8000-0000000c1021', pcm.fn_proximo_numero_chamado(), 'cade0000-0000-4000-8000-00000000c00a',
   'Ruído na porta da garagem — aguardando retorno de campo (Caderno)', 'Massa fictícia do caderno.', 'manual', 'aberto',
   'cade0000-0000-4000-8000-000000000002', 'cade0000-0000-4000-8000-000000000002');

-- Evidência de execução das OS em Validação PCM (OS-02): a completa tem check-in/out, foto e
-- respostas; a incompleta não tem foto.
update pcm.ordens_servico set
  check_in_at = now() - interval '1 day 3 hours', check_out_at = now() - interval '1 day 1 hour',
  tecnico_funcionario_id = 'cade0000-0000-4000-8000-0000000f1001',
  foto_urls = '["caderno/ficticio/tomada-antes.jpg","caderno/ficticio/tomada-depois.jpg"]',
  auvo_detalhes = jsonb_build_object('simulado', true, 'origem', 'massa do caderno (sem Auvo)',
    'respostas', jsonb_build_array(jsonb_build_object('pergunta', 'Tomada testada?', 'resposta', 'Sim')))
where id = 'cade0000-0000-4000-8000-000000051004';
update pcm.ordens_servico set
  check_in_at = now() - interval '1 day 2 hours', check_out_at = now() - interval '1 day 1 hour',
  tecnico_funcionario_id = 'cade0000-0000-4000-8000-0000000f1002',
  auvo_detalhes = jsonb_build_object('simulado', true, 'origem', 'massa do caderno (sem Auvo)', 'respostas', '[]'::jsonb)
where id = 'cade0000-0000-4000-8000-000000051005';

-- Cliente B: uma OS aberta (o Portal do A e o Gestor no A não podem enxergá-la).
select pg_temp.como('cade0000-0000-4000-8000-000000000001');
select pg_temp.chamado_os('cade0000-0000-4000-8000-0000000c1b01', 'cade0000-0000-4000-8000-00000005b001', 'cade0000-0000-4000-8000-00000000c00b',
  'OS do Cliente B — não deve aparecer no A (Caderno)', array['planejamento']);
select pg_temp.sair();

-- ---------------------------------------------------------------------------------------------
-- 9) Visitas do Cliente A (VIS-01/02/03, AUV-01, AUV-03, REL-01). Fuso America/Sao_Paulo.
--    T = próxima segunda-feira, 08:00 (visita de 8h úteis, 08–17 com intervalo 12–13).
-- ---------------------------------------------------------------------------------------------
create temp table caderno_t as
select ((date_trunc('week', (now() at time zone 'America/Sao_Paulo')::date + 7))::date + time '08:00')
         at time zone 'America/Sao_Paulo' as t,
       (current_date + time '08:00') at time zone 'America/Sao_Paulo' as hoje8;

insert into pcm.visitas (id, cliente_id, area_id, inicio_em, fim_em, fuso, natureza, estado, responsavel_id,
  deslocamento_minutos, intervalo_inicio_apos, intervalo_fim_apos, created_by)
select v.id, 'cade0000-0000-4000-8000-00000000c00a', 'cade0000-0000-4000-8000-0000000a0001', v.ini, v.ini + v.dur,
       'America/Sao_Paulo', v.natureza, v.estado, 'cade0000-0000-4000-8000-0000000f1001', 40, v.int_ini, v.int_fim,
       'cade0000-0000-4000-8000-000000000002'
from caderno_t, lateral (values
  -- VIS-01/VIS-03/REL-01: visita mista de 8h em T
  ('cade0000-0000-4000-8000-0000000a1001'::uuid, t, interval '9 hours', 'regular', 'planejada', interval '4 hours', interval '5 hours'),
  -- AUV-01 visita A: T a 7 dias (aguarda a janela T−24)
  ('cade0000-0000-4000-8000-0000000a1002', date_trunc('hour', now()) + interval '7 days', interval '4 hours', 'regular', 'planejada', null::interval, null::interval),
  -- AUV-01 visita B: T a 12 h (elegível já; até confirmar, é "visita não confirmada" no Monitor)
  ('cade0000-0000-4000-8000-0000000a1003', date_trunc('hour', now()) + interval '12 hours', interval '3 hours', 'regular', 'planejada', null, null),
  -- REL-01 relatório do dia: visita de hoje em execução
  ('cade0000-0000-4000-8000-0000000a1004', hoje8, interval '9 hours', 'regular', 'em_execucao', interval '4 hours', interval '5 hours'),
  -- VIS-02: visita extra na mesma semana de T
  ('cade0000-0000-4000-8000-0000000a1005', t + interval '2 days', interval '3 hours', 'extra', 'planejada', null, null)
) v(id, ini, dur, natureza, estado, int_ini, int_fim);

-- Equipe (VIS-01: roteiro misto para a equipe) e OS vinculadas, na ordem escolhida.
insert into pcm.visita_equipes (id, visita_id, cliente_id, funcionario_id, papel, estimativa_minutos, created_by)
select gen_random_uuid(), v, 'cade0000-0000-4000-8000-00000000c00a', f, p, 480, 'cade0000-0000-4000-8000-000000000002'
from (values
  ('cade0000-0000-4000-8000-0000000a1001'::uuid, 'cade0000-0000-4000-8000-0000000f1001'::uuid, 'Técnico líder'),
  ('cade0000-0000-4000-8000-0000000a1001', 'cade0000-0000-4000-8000-0000000f1002', 'Eletricista'),
  ('cade0000-0000-4000-8000-0000000a1004', 'cade0000-0000-4000-8000-0000000f1001', 'Técnico líder'),
  -- AUV-01: o despacho e a transferência com nova janela exigem equipe declarada.
  ('cade0000-0000-4000-8000-0000000a1003', 'cade0000-0000-4000-8000-0000000f1002', 'Eletricista'),
  ('cade0000-0000-4000-8000-0000000a1005', 'cade0000-0000-4000-8000-0000000f1001', 'Técnico líder'),
  ('cade0000-0000-4000-8000-0000000a1002', 'cade0000-0000-4000-8000-0000000f1001', 'Técnico líder')
) x(v, f, p);

insert into pcm.visita_ordens_servico (id, visita_id, os_id, cliente_id, sequencia, estimativa_minutos, created_by)
select gen_random_uuid(), v, o, 'cade0000-0000-4000-8000-00000000c00a', s, m, 'cade0000-0000-4000-8000-000000000002'
from (values
  -- VIS-01: preventiva, corretiva e levantamento (9h de atividades numa janela de 8h → VIS-03)
  ('cade0000-0000-4000-8000-0000000a1001'::uuid, 'cade0000-0000-4000-8000-000000051007'::uuid, 1, 180),
  ('cade0000-0000-4000-8000-0000000a1001', 'cade0000-0000-4000-8000-000000051002', 2, 180),
  ('cade0000-0000-4000-8000-0000000a1001', 'cade0000-0000-4000-8000-000000051008', 3, 180),
  ('cade0000-0000-4000-8000-0000000a1002', 'cade0000-0000-4000-8000-000000051010', 1, 120),
  ('cade0000-0000-4000-8000-0000000a1003', 'cade0000-0000-4000-8000-000000051011', 1, 90),
  -- REL-01: concluída, em andamento, adiada por material (+ extra de campo vem do simulador)
  ('cade0000-0000-4000-8000-0000000a1004', 'cade0000-0000-4000-8000-000000051006', 1, 60),
  ('cade0000-0000-4000-8000-0000000a1004', 'cade0000-0000-4000-8000-000000051003', 2, 120),
  ('cade0000-0000-4000-8000-0000000a1004', 'cade0000-0000-4000-8000-000000051009', 3, 60)
) x(v, o, s, m);

-- OS finalizada não entra em visita (sso_validar_os_ativa_visita): a "Limpeza de calha" foi
-- vinculada em Validação PCM e só agora é finalizada, pelo RPC do Kanban, como o Gestor.
select pg_temp.como('cade0000-0000-4000-8000-000000000002');
do $$ declare r record; begin
  select * into r from pcm.fn_operacao_alterar_status_lote(array['cade0000-0000-4000-8000-000000051006'::uuid], 'finalizado');
  if r.sucesso is not true then raise exception 'finalizar_calha: %', r.erro; end if;
end $$;
select pg_temp.sair();

-- ---------------------------------------------------------------------------------------------
-- 10) Monitor Auvo T−24 (AUV-03): falha de envio simulada (tentativa bloqueada, 3 tentativas).
--     A "visita não confirmada" é a visita B acima; a "tarefa órfã" vem do simulador (passo 11).
-- ---------------------------------------------------------------------------------------------
insert into pcm.sso_t24_tentativas (id, cliente_id, visita_id, os_id, revisao_visita, operacao, esperado,
  questionario_obrigatorio, elegivel_em, estado, fence)
select 'cade0000-0000-4000-8000-0000000a2401', 'cade0000-0000-4000-8000-00000000c00a', 'cade0000-0000-4000-8000-0000000a1002',
       'cade0000-0000-4000-8000-000000051012', v.revisao, 'criar', jsonb_build_object('simulado', true), false,
       now() - interval '2 hours', 'bloqueado', 3
from pcm.visitas v where v.id = 'cade0000-0000-4000-8000-0000000a1002';
insert into pcm.sso_t24_tentativa_eventos (tentativa_id, sequencia, fence, estado, motivo) values
  ('cade0000-0000-4000-8000-0000000a2401', 1, 1, 'reservado', 'simulado: reserva 1'),
  ('cade0000-0000-4000-8000-0000000a2401', 2, 3, 'bloqueado', 'simulado: Auvo recusou (HTTP 422, cliente sem endereço)');

-- ---------------------------------------------------------------------------------------------
-- 11) Retorno de campo SIMULADO (AUV-02, AUV-03 órfã, REL-01 extra): o mesmo processador do
--     webhook do Auvo (`sso_processar_tarefa_campo_atomica`), alimentado por envelopes fictícios.
--     Nada vem do Auvo: o envelope é escrito aqui. Os gates de entrada abrem SÓ neste banco.
-- ---------------------------------------------------------------------------------------------
update pcm.sso_processamento_origem_gate set habilitado = true where id;
update pcm.origem_campo_inbox_gate set habilitado = true where id;
insert into pcm.sso_contratos_origem_campo (id, integracao, versao, habilitado, definicao, criado_por, motivo, evidencia)
values ('cade0000-0000-4000-8000-0000000a2501', 'auvo', 'caderno-simulado-v1', true, '{"simulado":true,
  "campos":{"taskId":"taskId","clienteId":"clienteId","titulo":"titulo","status":"status","ordem":"ordem",
    "descricao":"descricao","osExternaId":"osExternaId","chamadoId":"chamadoId","tecnicoId":"tecnicoId",
    "dataAgendada":"dataAgendada","checkIn":"checkIn","checkOut":"checkOut","detalhes":"detalhes"},
  "estados":{"aberta":"aberta","em_andamento":"em_andamento","concluida":"concluida"},
  "fuso":"America/Sao_Paulo"}',
        'cade0000-0000-4000-8000-000000000001', 'Simulador local do caderno (sem Auvo)', 'pilha local sso-caderno');

create function pg_temp.retorno_simulado(p_task bigint, p_titulo text, p_chamado uuid, p_status text)
returns jsonb language plpgsql as $f$
declare v_env uuid := gen_random_uuid(); v_res jsonb;
begin
  insert into pcm.origem_campo_inbox (id, integracao, task_id, chave_evento, cliente_externo_id, ocorrido_em, payload)
  values (v_env, 'auvo', p_task, 'caderno-simulado-' || p_task, '990000001', now(),
          jsonb_strip_nulls(jsonb_build_object('taskId', p_task::text, 'clienteId', '990000001', 'titulo', p_titulo,
            'descricao', 'Retorno simulado (massa do caderno)', 'status', p_status, 'ordem', p_task::text,
            'chamadoId', p_chamado::text, 'tecnicoId', '990100001')));
  perform set_config('request.jwt.claims', '{"role":"service_role"}', true);
  v_res := pcm.sso_processar_tarefa_campo_atomica(v_env, 'cade0000-0000-4000-8000-0000000a2501',
    jsonb_strip_nulls(jsonb_build_object('titulo', p_titulo, 'descricao', 'Retorno simulado (massa do caderno)',
      'statusCampo', p_status, 'chamadoId', p_chamado, 'referenciaInvalida', false,
      'ordemExterna', p_task::text, 'tecnicoAuvoId', '990100001')));
  perform set_config('request.jwt.claims', '', true);
  if v_res ->> 'estado' <> 'processado' then raise exception 'retorno_simulado_recusado: %', v_res; end if;
  return v_res;
end $f$;
-- Sem referência: Chamado provisório (Campo a conciliar / tarefa órfã no Monitor).
select pg_temp.retorno_simulado(990200001, 'Fixar placa no hall', null, 'concluida');
-- Com referência válida ao Chamado aberto da massa: a OS vincula a ele.
select pg_temp.retorno_simulado(990200002, 'Ruído na porta', 'cade0000-0000-4000-8000-0000000c1020', 'em_andamento');

-- ---------------------------------------------------------------------------------------------
-- 12) Materiais (MAT-01/MAT-02): lista vinculada à OS em execução, texto original em 3 linhas,
--     responsabilidade Cliente; e uma lista da Sinérgica para compra (11 unidades) na OS em espera.
-- ---------------------------------------------------------------------------------------------
insert into pcm.listas_materiais (id, cliente_id, ordem_servico_id, responsavel, texto_original, criado_por) values
  ('cade0000-0000-4000-8000-0000000a3001', 'cade0000-0000-4000-8000-00000000c00a', 'cade0000-0000-4000-8000-000000051003',
   'cliente', E'2 pincéis\n4 lixas\n1 rolo', 'cade0000-0000-4000-8000-000000000002'),
  ('cade0000-0000-4000-8000-0000000a3002', 'cade0000-0000-4000-8000-00000000c00a', 'cade0000-0000-4000-8000-000000051009',
   'sinergica', E'11 anéis de vedação 2"', 'cade0000-0000-4000-8000-000000000002');

-- ---------------------------------------------------------------------------------------------
-- 13) Capacidade (VIS-03, REL-02): disponibilidade semanal dos técnicos no Cliente A, semana de T.
-- ---------------------------------------------------------------------------------------------
insert into pcm.capacidade_disponibilidades (id, cliente_id, funcionario_id, semana_inicio, destinados_minutos,
  reservas_minutos, ausencias_minutos, created_by, updated_by)
select gen_random_uuid(), 'cade0000-0000-4000-8000-00000000c00a', f, (select (t at time zone 'America/Sao_Paulo')::date from caderno_t),
       480, 0, 0, 'cade0000-0000-4000-8000-000000000002', 'cade0000-0000-4000-8000-000000000002'
from unnest(array['cade0000-0000-4000-8000-0000000f1001'::uuid, 'cade0000-0000-4000-8000-0000000f1002'::uuid]) f;

-- ---------------------------------------------------------------------------------------------
-- 14) PMOC (PMO-01): imóvel e contrato PMOC do Cliente A, sem Plano (entra em "Contratos PMOC sem
--     Plano"). Responsável técnico, CREA e ART fictícios.
-- ---------------------------------------------------------------------------------------------
insert into pcm.pmoc_properties (id, client_id, name, type, city, state, contact_name, contact_email, created_by) values
  ('cade0000-0000-4000-8000-0000000a4001', 'cade0000-0000-4000-8000-00000000c00a', 'Torre A — Condomínio Aurora (Caderno)',
   'comercial', 'Cidade Fictícia', 'SP', 'Síndico A (fictício)', 'contato@condominio-a.invalid', 'cade0000-0000-4000-8000-000000000001');
insert into pcm.pmoc_contracts (id, property_id, technician_name, crea, art_number, art_date, start_date, end_date, status, notes, created_by) values
  ('cade0000-0000-4000-8000-0000000a4101', 'cade0000-0000-4000-8000-0000000a4001', 'Eng. Fictício (Caderno)', 'CREA-0000000',
   'ART-CADERNO-0001', current_date - 30, current_date - 30, current_date + 335, 'ativo', 'Contrato fictício do caderno', 'cade0000-0000-4000-8000-000000000001');

-- ---------------------------------------------------------------------------------------------
-- 15) Contrato comercial fictício do Cliente A (calendário contratual: PLN-01, VIS-02). Cadeia
--     oportunidade → proposta aceita → contrato ativo, com valores fictícios.
-- ---------------------------------------------------------------------------------------------
insert into comercial.oportunidades (id, cliente_id, etapa_id, titulo, created_by)
select 'cade0000-0000-4000-8000-0000000a5001', 'cade0000-0000-4000-8000-00000000c00a', e.id,
       'Contrato de manutenção — Cliente A (Caderno)', 'cade0000-0000-4000-8000-000000000001'
from comercial.etapas_funil e where e.tipo = 'ganha' order by e.ordem limit 1;
insert into comercial.propostas (id, oportunidade_id, tipo, status, escopo, preco_centavos, created_by)
values ('cade0000-0000-4000-8000-0000000a5002', 'cade0000-0000-4000-8000-0000000a5001', 'volante', 'aceita',
        'Manutenção predial semanal (fictício)', 500000, 'cade0000-0000-4000-8000-000000000001');
insert into comercial.contratos (id, proposta_id, cliente_id, tipo, valor_mensal_centavos, dia_vencimento,
  vigencia_inicio, status, created_by)
values ('cade0000-0000-4000-8000-0000000a5003', 'cade0000-0000-4000-8000-0000000a5002', 'cade0000-0000-4000-8000-00000000c00a',
        'volante', 500000, 10, current_date - 30, 'ativo', 'cade0000-0000-4000-8000-000000000001');

-- ---------------------------------------------------------------------------------------------
-- 16) Tipos de despesa fictícios (DSP-01). Em produção o catálogo vem do Auvo; aqui, auvo_id fictício.
-- ---------------------------------------------------------------------------------------------
insert into pcm.despesa_tipos (id, auvo_id, nome) values
  ('cade0000-0000-4000-8000-0000000a6001', 990300001, 'Estacionamento (Caderno)'),
  ('cade0000-0000-4000-8000-0000000a6002', 990300002, 'Alimentação (Caderno)'),
  ('cade0000-0000-4000-8000-0000000a6003', 990300003, 'Combustível (Caderno)');

commit;
\o

\echo '[caderno] massa fictícia aplicada.'
\endif

-- Resumo (sempre): o que existe na massa.
select 'clientes' as item, count(*)::text as qtd from pcm.clientes where id::text like 'cade0000-%'
union all select 'usuarios', count(*)::text from config.usuarios where user_id::text like 'cade0000-%'
union all select 'os_cliente_a', string_agg(status || '=' || n, ' ' order by status) from (
  select status, count(*) n from pcm.ordens_servico where client_id = 'cade0000-0000-4000-8000-00000000c00a' and deleted_at is null group by status) s
union all select 'visitas', count(*)::text from pcm.visitas where cliente_id = 'cade0000-0000-4000-8000-00000000c00a'
union all select 'pendencias_qd01', count(*)::text from pcm.sso_pendencias_tecnicas where alvo_id = 'cade0000-0000-4000-8000-0000000d0001'
union all select 'campo_a_conciliar', count(*)::text from pcm.sso_origem_campo_processamentos where cliente_id = 'cade0000-0000-4000-8000-00000000c00a' and provisorio
union all select 'outbox_auvo_pendente (nada drena: Vault vazio)', count(*)::text from pcm.auvo_sync_outbox where status is distinct from 'sent';
