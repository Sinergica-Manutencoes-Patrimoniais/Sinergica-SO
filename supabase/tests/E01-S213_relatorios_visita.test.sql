-- REL-01/REL-02: projeção sob RLS e data da transição PCM, sem depender do Auvo.
begin;
select plan(11);

insert into auth.users(id, email)
values ('21300000-0000-4000-8000-000000000001', 'relatorios-s213@test.local');
insert into config.usuarios(user_id, papel, nome, ativo)
values ('21300000-0000-4000-8000-000000000001', 'supervisor', 'Gestor S213', true);
insert into config.usuario_modulos(user_id, modulo, nivel)
values ('21300000-0000-4000-8000-000000000001', 'pcm', 'escrita');
insert into pcm.clientes(id, nome, created_by)
values
  ('21300000-0000-4000-8000-000000000002', 'S213 Cliente A', '21300000-0000-4000-8000-000000000001'),
  ('21300000-0000-4000-8000-000000000003', 'S213 Cliente B', '21300000-0000-4000-8000-000000000001');
insert into config.sso_concessoes(usuario_id, acao, cliente_id)
values ('21300000-0000-4000-8000-000000000001', 'visita.confirmar', '21300000-0000-4000-8000-000000000002');
insert into pcm.ordens_servico(id, client_id, numero, titulo, categoria, status, created_by)
values
  ('21300000-0000-4000-8000-000000000011', '21300000-0000-4000-8000-000000000002', 'OS-S213-A', 'Primeira OS', 'corretiva', 'validacao_pcm', '21300000-0000-4000-8000-000000000001'),
  ('21300000-0000-4000-8000-000000000012', '21300000-0000-4000-8000-000000000002', 'OS-S213-B', 'Outra OS', 'corretiva', 'em_execucao', '21300000-0000-4000-8000-000000000001');

insert into pcm.visitas(id, cliente_id, inicio_em, fim_em, fuso, natureza, estado, created_by)
values
  ('21300000-0000-4000-8000-000000000021', '21300000-0000-4000-8000-000000000002', '2026-12-03 02:00Z', '2026-12-03 04:00Z', 'America/Sao_Paulo', 'regular', 'planejada', '21300000-0000-4000-8000-000000000001'),
  ('21300000-0000-4000-8000-000000000022', '21300000-0000-4000-8000-000000000002', '2026-12-03 02:00Z', '2026-12-03 04:00Z', 'America/Sao_Paulo', 'regular', 'cancelada', '21300000-0000-4000-8000-000000000001'),
  ('21300000-0000-4000-8000-000000000023', '21300000-0000-4000-8000-000000000003', '2026-12-03 02:00Z', '2026-12-03 04:00Z', 'America/Sao_Paulo', 'extra', 'planejada', '21300000-0000-4000-8000-000000000001'),
  ('21300000-0000-4000-8000-000000000024', '21300000-0000-4000-8000-000000000002', '2026-12-03 02:00Z', '2026-12-03 04:00Z', 'America/Sao_Paulo', 'extra', 'planejada', '21300000-0000-4000-8000-000000000001');

insert into pcm.visita_ordens_servico(id, visita_id, os_id, cliente_id, sequencia, created_by)
values
  ('21300000-0000-4000-8000-000000000031', '21300000-0000-4000-8000-000000000021', '21300000-0000-4000-8000-000000000011', '21300000-0000-4000-8000-000000000002', 1, '21300000-0000-4000-8000-000000000001'),
  ('21300000-0000-4000-8000-000000000032', '21300000-0000-4000-8000-000000000021', '21300000-0000-4000-8000-000000000012', '21300000-0000-4000-8000-000000000002', 2, '21300000-0000-4000-8000-000000000001');
update pcm.visita_ordens_servico set encerrado_em = now(), encerrado_por = created_by,
  encerramento_motivo = 'Retirada da programação'
where id = '21300000-0000-4000-8000-000000000032';

select has_column('pcm', 'ordens_servico', 'finalizada_em', 'a OS tem carimbo próprio de finalização');
select has_function('pcm', 'sso_relatorio_visitas', array['date','date','uuid','timestamp with time zone','uuid'], 'a programação tem leitura paginada');
select is(
  has_function_privilege('anon', 'pcm.sso_relatorio_visitas(date,date,uuid,timestamptz,uuid)', 'EXECUTE'),
  false, 'anon não executa o relatório'
);

set local role authenticated;
set local request.jwt.claims = '{"sub":"21300000-0000-4000-8000-000000000001","role":"authenticated","user_role":"supervisor","user_modulos":{"pcm":"escrita"}}';
select is(
  (select count(*) from pcm.sso_relatorio_visitas('2026-12-02','2026-12-02',null,null,null)),
  2::bigint, 'respeita data no fuso da Visita, exclui cancelada e isola Cliente sem concessão'
);
select is(
  (select os_ids from pcm.sso_relatorio_visitas('2026-12-02','2026-12-02',null,null,null)
    where id = '21300000-0000-4000-8000-000000000021'),
  array['21300000-0000-4000-8000-000000000011'::uuid], 'preserva somente vínculos vigentes e visíveis'
);
select is(
  (select id from pcm.sso_relatorio_visitas('2026-12-02','2026-12-02',null,'2026-12-03 02:00Z','21300000-0000-4000-8000-000000000021')),
  '21300000-0000-4000-8000-000000000024'::uuid, 'cursor não perde Visita no mesmo instante'
);
select is_empty($$ select * from pcm.sso_relatorio_visitas('2026-12-02','2026-12-02','21300000-0000-4000-8000-000000000003',null,null) $$,
  'filtro explícito também respeita visibilidade');
reset role;

-- O teste de carimbo é isolado da jornada condicional de conferência de composição.
update pcm.visita_composicao_conferencia_gate set habilitado = false where id;
update pcm.ordens_servico set status = 'finalizado' where id = '21300000-0000-4000-8000-000000000011';
select finalizada_em as carimbo from pcm.ordens_servico where id = '21300000-0000-4000-8000-000000000011' \gset
select ok(:'carimbo'::timestamptz >= now(), 'finalização sem check-out registra instante');
select is((select check_out_at from pcm.ordens_servico where id = '21300000-0000-4000-8000-000000000011'),
  null::timestamptz, 'transição PCM preserva os dados de execução em campo');

update pcm.ordens_servico set titulo = 'Edição posterior', finalizada_em = '2000-01-01Z'
where id = '21300000-0000-4000-8000-000000000011';
select is((select finalizada_em from pcm.ordens_servico where id = '21300000-0000-4000-8000-000000000011'),
  :'carimbo'::timestamptz, 'edição posterior e tentativa de forjar carimbo não deslocam a finalização');
update pcm.ordens_servico set status = 'validacao_pcm' where id = '21300000-0000-4000-8000-000000000011';
select is((select finalizada_em from pcm.ordens_servico where id = '21300000-0000-4000-8000-000000000011'),
  null::timestamptz, 'reabertura retira o carimbo da finalização anterior');

select * from finish();
rollback;
