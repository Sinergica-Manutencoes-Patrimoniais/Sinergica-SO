begin;
set local app.auvo_sync_write = 'true';
select plan(29);

insert into auth.users(id, aud, role, email) values
  ('21200000-0000-4000-8000-000000000001', 'authenticated', 'authenticated', 'visita-gestor@test.local'),
  ('21200000-0000-4000-8000-000000000002', 'authenticated', 'authenticated', 'visita-sem-concessao@test.local');
insert into config.usuarios(user_id, papel, nome, ativo) values
  ('21200000-0000-4000-8000-000000000001', 'superadmin', 'Gestor VIS-01', true),
  ('21200000-0000-4000-8000-000000000002', 'superadmin', 'Sem concessão VIS-01', true);
insert into pcm.clientes(id, nome, ativo, created_by) values
  ('21200000-0000-4000-8000-00000000000a', 'Cliente VIS-01', true, '21200000-0000-4000-8000-000000000001');
insert into config.sso_concessoes(usuario_id, acao, cliente_id) values
  ('21200000-0000-4000-8000-000000000001', 'visita.confirmar', '21200000-0000-4000-8000-00000000000a');
insert into pcm.funcionarios(id, nome, ativo) values
  ('21200000-0000-4000-8000-000000000011', 'Ana VIS-01', true),
  ('21200000-0000-4000-8000-000000000012', 'Rui VIS-01', true),
  ('21200000-0000-4000-8000-000000000013', 'Eva VIS-01', false);

update pcm.sso_reserva_criacao_visita_gate set habilitado = true where id;
update pcm.sso_recibo_criacao_visita_gate set habilitado = true where id;
update pcm.sso_cancelamento_criacao_visita_gate set habilitado = true where id;

create function pg_temp.criar(
  p_request uuid, p_visita uuid,
  p_fim timestamptz default '2026-12-02 17:00-03',
  p_pausa_inicio timestamptz default '2026-12-02 12:00-03',
  p_pausa_fim timestamptz default '2026-12-02 13:00-03',
  p_equipe jsonb default '[{"funcionarioId":"21200000-0000-4000-8000-000000000011","papel":"Técnica"},
    {"funcionarioId":"21200000-0000-4000-8000-000000000012","papel":"Apoio"}]'
) returns jsonb language plpgsql as $$
begin
  return pcm.sso_criar_visita_rascunho_v2(p_request, 0, p_visita, '21200000-0000-4000-8000-00000000000a',
    null, null, null, '2026-12-02 08:00-03', p_fim, 'America/Sao_Paulo', 'extra', null, 0,
    p_pausa_inicio, p_pausa_fim, p_equipe);
end;
$$;

set local role authenticated;
set local request.jwt.claims = '{"sub":"21200000-0000-4000-8000-000000000001","role":"authenticated","user_role":"superadmin"}';
-- AC-1, AC-3: consulta e criação autorizadas com equipe, pausa e janela líquida.
select is((select array_agg(nome order by id) from pcm.sso_selecionar_equipe_nova_visita(
  '21200000-0000-4000-8000-00000000000a', 'VIS-01', 30, null)), array['Ana VIS-01', 'Rui VIS-01'],
  'busca retorna apenas funcionários ativos');
select is(pg_temp.criar('21200000-0000-4000-8000-000000000101', '21200000-0000-4000-8000-000000000201')->>'revision',
  '3', 'criação atômica retorna a revisão final dos dois vínculos');
select is((select count(*) from pcm.visita_equipes where visita_id = '21200000-0000-4000-8000-000000000201'), 2::bigint,
  'vínculos originais da equipe são persistidos');
select is((select papel from pcm.visita_equipes where visita_id = '21200000-0000-4000-8000-000000000201'
  and funcionario_id = '21200000-0000-4000-8000-000000000011'), 'Técnica', 'preserva papel explícito');
select is(pcm.sso_detalhar_visita_v2('21200000-0000-4000-8000-00000000000a', '21200000-0000-4000-8000-000000000201')
  ->>'intervaloInicioEm', '2026-12-02T15:00:00+00:00', 'detalhe devolve início da pausa persistida no instante correto');
select is(pcm.sso_detalhar_visita_v2('21200000-0000-4000-8000-00000000000a', '21200000-0000-4000-8000-000000000201')
  ->>'intervaloFimEm', '2026-12-02T16:00:00+00:00', 'detalhe devolve fim da pausa persistida no instante correto');
select is(pcm.sso_detalhar_visita_v2('21200000-0000-4000-8000-00000000000a', '21200000-0000-4000-8000-000000000201')
  ->>'duracaoLiquidaMinutos', '480', 'janela de nove horas menos uma hora de intervalo totaliza oito horas');
select is(pg_temp.criar('21200000-0000-4000-8000-000000000101', '21200000-0000-4000-8000-000000000201')->>'revision',
  '3', 'retry retorna a revisão original sem adicionar pessoas');
select throws_ok($$select pg_temp.criar('21200000-0000-4000-8000-000000000101', '21200000-0000-4000-8000-000000000201',
  '2026-12-02 17:00-03', '2026-12-02 12:15-03')$$, '23505', 'request_id_conflitante', 'retry não altera a pausa');
-- AC-2: fronteiras e formato.
select throws_ok($$select pg_temp.criar('21200000-0000-4000-8000-000000000102', '21200000-0000-4000-8000-000000000202',
  '2026-12-02 07:59-03', null, null, '[]')$$, '22023', 'visita_invalida', 'fim da visita antes do início é recusado');
select throws_ok($$select pg_temp.criar('21200000-0000-4000-8000-000000000102', '21200000-0000-4000-8000-000000000202',
  '2026-12-02 17:00-03', '2026-12-02 12:00-03', '2026-12-02 11:59-03')$$, '22023', 'intervalo_invalido',
  'fim da pausa antes do início é recusado');
select throws_ok($$select pg_temp.criar('21200000-0000-4000-8000-000000000102', '21200000-0000-4000-8000-000000000202',
  '2026-12-02 17:00-03', '2026-12-02 07:59-03')$$, '22023', 'intervalo_invalido', 'pausa fora da janela é recusada');
select throws_ok($$select pg_temp.criar('21200000-0000-4000-8000-000000000102', '21200000-0000-4000-8000-000000000202',
  '2026-12-02 17:00-03', '2026-12-02 12:00-03', null)$$, '22023', 'intervalo_invalido', 'pausa parcial é recusada');
select throws_ok($$select pg_temp.criar('21200000-0000-4000-8000-000000000102', '21200000-0000-4000-8000-000000000202',
  p_equipe => '["inválido"]')$$, '22023', 'equipe_invalida', 'equipe com formato inválido é recusada');
select throws_ok($$select pg_temp.criar('21200000-0000-4000-8000-000000000102', '21200000-0000-4000-8000-000000000202',
  p_equipe => '[{"funcionarioId":"21200000-0000-4000-8000-000000000011","papel":"Técnica"},
    {"funcionarioId":"21200000-0000-4000-8000-000000000011","papel":"Apoio"}]')$$, '22023', 'equipe_duplicada',
  'uma pessoa só pode integrar a equipe uma vez');
select throws_ok($$select pg_temp.criar('21200000-0000-4000-8000-000000000102', '21200000-0000-4000-8000-000000000202',
  p_equipe => '[{"funcionarioId":"21200000-0000-4000-8000-000000000011","papel":"Técnica"},
    {"funcionarioId":"21200000-0000-4000-8000-000000000013","papel":"Apoio"}]')$$, '23514', 'funcionario_invalido',
  'comando existente rejeita segundo membro inativo');
select is((select count(*) from pcm.visitas where id = '21200000-0000-4000-8000-000000000202'), 0::bigint,
  'erro no segundo membro reverte o rascunho e os vínculos');
select is((select count(*) from pcm.visita_equipes where visita_id = '21200000-0000-4000-8000-000000000202'), 0::bigint,
  'primeiro vínculo também foi revertido');
select lives_ok($$select pcm.sso_editar_visita(
  '21200000-0000-4000-8000-000000000106', 3, '21200000-0000-4000-8000-000000000201', null, null,
  '2026-12-03 09:00-03', '2026-12-03 18:00-03', 'America/Sao_Paulo', null, 0)$$,
  'programação existente pode mover visita com intervalo');
select is(pcm.sso_detalhar_visita_v2('21200000-0000-4000-8000-00000000000a', '21200000-0000-4000-8000-000000000201')
  ->>'intervaloInicioEm', '2026-12-03T16:00:00+00:00', 'intervalo acompanha o início da Visita movida');
select throws_ok($$select pcm.sso_editar_visita(
  '21200000-0000-4000-8000-000000000107', 4, '21200000-0000-4000-8000-000000000201', null, null,
  '2026-12-03 09:00-03', '2026-12-03 12:00-03', 'America/Sao_Paulo', null, 0)$$, '23514', null,
  'janela encurtada não pode excluir o intervalo registrado');

-- AC-4: compatibilidade e identidade integral do pedido.
select lives_ok($$select pcm.sso_criar_visita_rascunho(
  '21200000-0000-4000-8000-000000000103', 0, '21200000-0000-4000-8000-000000000203',
  '21200000-0000-4000-8000-00000000000a', null, null, null,
  '2026-12-02 08:00-03', '2026-12-02 17:00-03', 'America/Sao_Paulo', 'extra', null, 0)$$,
  'assinatura legada segue criando sem intervalo ou equipe');

create temporary table vis01_reserva as
  select (pcm.sso_reservar_criacao_visita_v2(
    '21200000-0000-4000-8000-000000000001', '21200000-0000-4000-8000-000000000204',
    '21200000-0000-4000-8000-00000000000a', null, null, null, '2026-12-02 08:00-03', '2026-12-02 17:00-03',
    'America/Sao_Paulo', 'extra', null, 0, '2026-12-02 12:00-03', '2026-12-02 13:00-03', '[]'
  )->>'requestId')::uuid as pedido;
select throws_ok($$select pg_temp.criar((select pedido from vis01_reserva),
  '21200000-0000-4000-8000-000000000204', p_pausa_fim => '2026-12-02 13:30-03', p_equipe => '[]')$$,
  '42501', 'reserva_divergente', 'reserva recusa envio com pausa alterada');
select lives_ok($$select pg_temp.criar((select pedido from vis01_reserva),
  '21200000-0000-4000-8000-000000000204', p_equipe => '[]')$$, 'gravação usa os dados idênticos à reserva');
select is(pcm.sso_recibo_criacao_visita_v2(
  '21200000-0000-4000-8000-000000000001', (select pedido from vis01_reserva), 0,
  '21200000-0000-4000-8000-000000000204', '21200000-0000-4000-8000-00000000000a', null, null, null,
  '2026-12-02 08:00-03', '2026-12-02 17:00-03', 'America/Sao_Paulo', 'extra', null, 0,
  '2026-12-02 12:00-03', '2026-12-02 13:00-03', '[]'
)->>'created', 'true', 'recibo recupera o pedido com pausa');
select is(pcm.sso_cancelar_criacao_visita_v2(
  '21200000-0000-4000-8000-000000000001', (select pedido from vis01_reserva), 0,
  '21200000-0000-4000-8000-000000000204', '21200000-0000-4000-8000-00000000000a', null, null, null,
  '2026-12-02 08:00-03', '2026-12-02 17:00-03', 'America/Sao_Paulo', 'extra', null, 0, 'Conferir',
  '2026-12-02 12:00-03', '2026-12-02 13:00-03', '[]'
)->>'estado', 'criada', 'cancelamento reconhece Visita já criada com a mesma pausa');

set local request.jwt.claims = '{"sub":"21200000-0000-4000-8000-000000000002","role":"authenticated","user_role":"superadmin"}';
select throws_ok($$select pg_temp.criar('21200000-0000-4000-8000-000000000105', '21200000-0000-4000-8000-000000000205')$$,
  '42501', 'visita_nao_encontrada_ou_sem_acesso', 'usuário sem concessão não cria Visita');
select throws_ok($$select pcm.sso_selecionar_equipe_nova_visita('21200000-0000-4000-8000-00000000000a', '', 10, null)$$,
  '42501', 'sem_acesso', 'usuário sem concessão não consulta a equipe');
select throws_ok($$select pcm.sso_detalhar_visita_v2('21200000-0000-4000-8000-00000000000a', '21200000-0000-4000-8000-000000000201')$$,
  '42501', 'visita_nao_encontrada_ou_sem_acesso', 'usuário sem concessão não consulta a pausa');
select * from finish();
rollback;
