-- E01-S193 (fatia S1): ativa o Backlog de escopo SÓ no Supabase local da suíte E2E e cria a massa
-- fictícia do caso BKL-01 do caderno do Fabrício. Aplicado por `rodar-e2e-backlog.sh`, depois do
-- `seed-e2e.sql`. Nunca é migration nem `db.seed`: em produção os gates seguem fechados
-- (runbooks/backlog-aprovado-ativacao.md) e as flags seguem fora do netlify.toml.
--
-- A cada execução nasce um "Cliente A" NOVO (uuid e nome com carimbo), com o quadro QD-01 e 4
-- Pendências técnicas vindas de uma ocorrência preventiva Não OK. Assim o teste pode compor sem
-- precisar desfazer composição de rodada anterior (composição não se apaga: é auditada). O
-- "Cliente B" é fixo e tem uma Pendência própria, sem concessão para o PCM da suíte.
-- A última linha da saída (psql -At) é `<cliente_a_id>|<cliente_a_nome>`.

do $$
begin
  if coalesce(current_setting('app.e2e_permitir_seed', true), '') <> 'sim' then
    raise exception 'seed-backlog-e2e.sql só roda via rodar-e2e-backlog.sh (app.e2e_permitir_seed=sim)';
  end if;
end $$;

-- 1) Gates do Backlog abertos SÓ neste banco local (ordem do runbook) + a mediação da lista de
--    Pendências (1023), que a Visão 360 lê.
update pcm.sso_backlog_composicao_gate set habilitado = true where id;
update pcm.sso_divisao_backlog_gate set habilitado = true where id;
update pcm.sso_backlog_chamado_gate set habilitado = true where id;
update pcm.sso_backlog_parcela_gate set habilitado = true where id;
update pcm.chamado_os_gate set habilitado = true where id;
update pcm.sso_promocao_backlog_gate set habilitado = true where id;
update pcm.sso_mediacao_pendencias_retorno_gate set habilitado = true where id;
-- E01-S193 S3: criar OS a partir do Chamado em Demanda (1037/1861), a interface mediada.
update pcm.sso_criacao_os_mediada_gate set habilitado = true where id;
-- E01-S193 S4a: devolver OS em Planejamento (sem Auvo) a Demanda.
update pcm.sso_devolucao_demanda_gate set habilitado = true where id;
-- S4b: devolver ao Backlog o escopo do Chamado em Demanda (T6).
update pcm.sso_devolucao_demanda_backlog_gate set habilitado = true where id;
-- S4b: alcance pela tela de "Composições de Backlog" → "Liberar escopo": a lista vem do ranking
-- consistente (1111) e as Pendências do Item de sso_listar_pendencias_sem_parcela (0643).
update pcm.sso_ranking_consistente_gate set habilitado = true where id;
update pcm.sso_pendencias_sem_parcela_gate set habilitado = true where id;

-- 2) Cadeia preventiva fictícia (mesmo desenho de E01-S193_demanda_liberacao_backlog.test.sql):
--    plano aprovado → rotina no sistema → ocorrência → retorno com respostas Não OK → Pendências.
create function pg_temp.e2e_backlog_cadeia(p_cliente uuid, p_sistema_nome text, p_perguntas text[])
returns void language plpgsql as $f$
declare
  ator constant uuid := 'e2e00000-0000-4000-8000-000000000001';
  sis uuid := gen_random_uuid(); qst uuid := gen_random_uuid(); tip uuid := gen_random_uuid();
  pla uuid := gen_random_uuid(); ver uuid := gen_random_uuid(); rot uuid := gen_random_uuid();
  rlog uuid := gen_random_uuid(); leg uuid := gen_random_uuid(); oco uuid := gen_random_uuid();
  prep uuid := gen_random_uuid(); cic uuid := gen_random_uuid(); os uuid := gen_random_uuid();
  ret uuid := gen_random_uuid(); resp uuid;
  auvo_base integer := 1900000000 + floor(random() * 90000000)::integer;
  perguntas jsonb;
  i integer;
begin
  select jsonb_agg(jsonb_build_object('id', 'p' || n, 'texto', t) order by n)
    into perguntas from unnest(p_perguntas) with ordinality as x(t, n);
  insert into pcm.sistemas(id, cliente_id, nome) values (sis, p_cliente, p_sistema_nome);
  insert into pcm.questionarios(id, auvo_id, nome, ativo) values (qst, auvo_base, 'Inspeção de quadro (E2E)', true);
  insert into pcm.tipos_tarefa(id, nome, auvo_id, created_by, updated_by) values (tip, 'Preventiva (E2E)', auvo_base + 1, ator, ator);
  insert into pcm.planos_manutencao(id, cliente_id, nome, created_by) values (pla, p_cliente, 'Plano fictício (E2E)', ator);
  insert into pcm.plano_versoes(id, plano_id, numero, estado, snapshot, created_by) values (ver, pla, 1, 'aprovado',
    jsonb_build_object('rotinas', jsonb_build_array(jsonb_build_object(
      'id', rot, 'rotina_logica_id', rlog, 'alvo_tipo', 'sistema', 'sistema_id', sis, 'questionario_id', qst,
      'questionario', jsonb_build_object('id', qst, 'perguntas', perguntas)))), ator);
  insert into pcm.rotinas_manutencao(id, rotina_logica_id, plano_id, versao_id, nome, alvo_tipo, sistema_id, modo, created_by)
    values (rot, rlog, pla, ver, 'Rotina fictícia (E2E)', 'sistema', sis, 'calendario', ator);
  insert into pcm.planos_preventivos(id, cliente_id, sistema_id, questionario_id, tipo_tarefa_id, nome, primeira_data, intervalo_unidade, intervalo_n, created_by)
    values (leg, p_cliente, sis, qst, tip, 'Legado fictício (E2E)', current_date, 'meses', 1, ator);
  insert into pcm.ocorrencias_preventivas(id, plano_id, indice, vencimento, chave_externa)
    values (oco, leg, 0, current_date, 'e2e-backlog-' || oco);
  insert into pcm.ocorrencias_rotina_preparadas(id, plano_id, versao_id, rotina_id, rotina_logica_id, alvo_tipo, alvo_id, ciclo, vencimento_original, tolerancia_antes, tolerancia_depois, created_by)
    values (prep, pla, ver, rot, rlog, 'sistema', sis, 0, current_date, 0, 0, ator);
  insert into pcm.ciclos_rotina_identidades(id, rotina_logica_id, alvo_tipo, alvo_id, created_by) values (cic, rlog, 'sistema', sis, ator);
  insert into pcm.ocorrencias_rotina_vinculos(ocorrencia_preparada_id, ciclo_id, ocorrencia_legada_id, created_by) values (prep, cic, oco, ator);
  insert into pcm.ordens_servico(id, client_id, numero, titulo, categoria, status, prioridade, origem, created_by, ocorrencia_preventiva_id)
    values (os, p_cliente, 'E2E-' || left(os::text, 8), 'Preventiva do ' || p_sistema_nome || ' (E2E)', 'corretiva', 'finalizado', 'media', 'manual', ator, oco);
  insert into pcm.retorno_os_preparado(id, cliente_id, os_id, versao_id, rotina_id, chave_evento, origem)
    values (ret, p_cliente, os, ver, rot, 'e2e-backlog-' || ret, 'manual_declarado');
  for i in 1 .. cardinality(p_perguntas) loop
    resp := gen_random_uuid();
    insert into pcm.respostas_os_preparadas(id, retorno_id, chave_pergunta, resultado, obrigatoria) values (resp, ret, 'p' || i, 'nao_ok', true);
    insert into pcm.sso_pendencias_tecnicas(id, cliente_id, resposta_id, retorno_id, os_id, ocorrencia_id, rotina_id, alvo_tipo, alvo_id, pergunta)
      values (gen_random_uuid(), p_cliente, resp, ret, os, oco, rot, 'sistema', sis, 'p' || i);
  end loop;
end $f$;

-- 3) Cliente B fixo (um por banco), com uma Pendência própria e SEM concessão ao PCM da suíte.
do $$
begin
  if not exists (select 1 from pcm.clientes where id = 'e2eb0000-0000-4000-8000-0000000000b2') then
    insert into pcm.clientes(id, nome, tipo, status_comercial, ativo, cidade, estado, created_by)
    values ('e2eb0000-0000-4000-8000-0000000000b2', 'Cliente B Backlog (E2E)', 'cliente', 'ativo', true,
            'Cidade Fictícia', 'SP', 'e2e00000-0000-4000-8000-000000000001');
    perform pg_temp.e2e_backlog_cadeia('e2eb0000-0000-4000-8000-0000000000b2', 'QD-B (E2E)',
      array['Pendência do Cliente B (não deve aparecer no A)']);
  end if;
end $$;

-- 4) Cliente A novo nesta rodada + QD-01 com as 4 Pendências do BKL-01 + concessões do PCM
--    (as três que a liberação exige, ADR §2 I-5), só neste Cliente.
create temp table e2e_backlog_saida(cliente_id uuid, nome text);
do $$
declare
  cli uuid := gen_random_uuid();
  nome text := 'Cliente A Backlog (E2E ' || to_char(clock_timestamp(), 'YYYYMMDD-HH24MISS') || ')';
begin
  insert into pcm.clientes(id, nome, tipo, status_comercial, ativo, cidade, estado, created_by)
  values (cli, nome, 'cliente', 'ativo', true, 'Cidade Fictícia', 'SP', 'e2e00000-0000-4000-8000-000000000001');
  perform pg_temp.e2e_backlog_cadeia(cli, 'QD-01', array[
    'Disjuntor geral com aquecimento',
    'Diagrama unifilar ausente',
    'Identificação dos circuitos ilegível',
    'Aterramento sem continuidade']);
  insert into config.sso_concessoes(usuario_id, acao, cliente_id, ativa)
  select 'e2e00000-0000-4000-8000-000000000001', acao, cli, true
  from unnest(array['execucao.validar', 'backlog.promover', 'chamado.escopo.gerir']) as acao
  on conflict (usuario_id, perfil_id, acao, cliente_id) do update set ativa = true;
  insert into e2e_backlog_saida values (cli, nome);
end $$;

-- 5) E01-S193 S4b: Cliente C novo nesta rodada, só do spec de devolução ao Backlog (não mexe nas
--    contagens do Cliente A). QD-02 com 3 Pendências já compostas num Item de Backlog (o mesmo
--    estado que sso_compor_backlog_pendencias grava; a composição pela tela é provada no BKL-01).
do $$
declare
  cli uuid := gen_random_uuid();
  comp uuid := gen_random_uuid();
begin
  insert into pcm.clientes(id, nome, tipo, status_comercial, ativo, cidade, estado, created_by)
  values (cli, 'Cliente C Backlog S4b (E2E ' || to_char(clock_timestamp(), 'YYYYMMDD-HH24MISS') || ')',
          'cliente', 'ativo', true, 'Cidade Fictícia', 'SP', 'e2e00000-0000-4000-8000-000000000001');
  perform pg_temp.e2e_backlog_cadeia(cli, 'QD-02', array[
    'Barramento oxidado',
    'Tampa do quadro sem fecho',
    'Cabo sem anilha']);
  insert into config.sso_concessoes(usuario_id, acao, cliente_id, ativa)
  select 'e2e00000-0000-4000-8000-000000000001', acao, cli, true
  -- chamado.encerrar: a devolução cancela o Chamado (concessão individual, ADR-1690).
  from unnest(array['execucao.validar', 'backlog.promover', 'chamado.escopo.gerir', 'chamado.encerrar']) as acao
  on conflict (usuario_id, perfil_id, acao, cliente_id) do update set ativa = true;
  insert into pcm.sso_backlog_composicoes(id, cliente_id, alvo_tipo, alvo_id, criado_por)
    select comp, cli, 'sistema', p.alvo_id, 'e2e00000-0000-4000-8000-000000000001'
    from pcm.sso_pendencias_tecnicas p where p.cliente_id = cli limit 1;
  insert into pcm.sso_backlog_pendencias(composicao_id, pendencia_id, revisao_origem)
    select comp, p.id, p.revisao from pcm.sso_pendencias_tecnicas p where p.cliente_id = cli;
end $$;

select cliente_id || '|' || nome from e2e_backlog_saida;
