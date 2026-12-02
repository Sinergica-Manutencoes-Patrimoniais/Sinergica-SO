-- OS-03: os mesmos RPCs do formulário, com duas OS e escopo integral obrigatório.
begin;
select plan(8);

insert into auth.users(id, email)
values ('21400000-0000-4000-8000-000000000001', 'chamado-s214@test.local');
insert into config.usuarios(user_id, papel, nome, ativo)
values ('21400000-0000-4000-8000-000000000001', 'superadmin', 'Gestor S214', true);
insert into pcm.clientes(id, nome, created_by)
values ('21400000-0000-4000-8000-000000000002', 'Cliente S214', '21400000-0000-4000-8000-000000000001');
insert into config.sso_concessoes(usuario_id, acao, cliente_id)
select '21400000-0000-4000-8000-000000000001', acao, '21400000-0000-4000-8000-000000000002'
from unnest(array['chamado.encerrar','chamado.escopo.gerir','chamado.os.criar']) acao;
insert into pcm.chamados(id, numero, cliente_id, titulo, created_by)
values ('21400000-0000-4000-8000-000000000003', 'CH-S214', '21400000-0000-4000-8000-000000000002',
  'Chamado S214 1:N', '21400000-0000-4000-8000-000000000001');
update pcm.sso_criacao_os_mediada_gate set habilitado = true where id;
update pcm.chamado_os_gate set habilitado = true where id;
update pcm.sso_encerramento_chamado_gate set habilitado = true where id;

create function pg_temp.revisao() returns bigint language sql as $$
  select (pcm.sso_consultar_escopo_chamado_preparado(
    '21400000-0000-4000-8000-000000000002', '21400000-0000-4000-8000-000000000003') ->> 'revision')::bigint;
$$;
create function pg_temp.comando(acao text, parcela uuid default null, descricao text default null, os uuid default null)
returns jsonb language sql as $$
  select pcm.sso_comando_escopo_chamado(gen_random_uuid(), '21400000-0000-4000-8000-000000000002',
    '21400000-0000-4000-8000-000000000003', pg_temp.revisao(), acao, parcela, descricao, os, null);
$$;
create function pg_temp.encerrar() returns jsonb language sql as $$
  select pcm.sso_encerrar_chamado_conferido(gen_random_uuid(), '21400000-0000-4000-8000-000000000002',
    '21400000-0000-4000-8000-000000000003', pg_temp.revisao(), 'Escopo conferido pelo PCM');
$$;

set local role authenticated;
set local request.jwt.claims = '{"sub":"21400000-0000-4000-8000-000000000001","role":"authenticated","user_role":"superadmin"}';
select pcm.sso_criar_os_chamado_autorizado(gen_random_uuid(), pg_temp.revisao(),
  '21400000-0000-4000-8000-000000000003', '21400000-0000-4000-8000-000000000002',
  '21400000-0000-4000-8000-000000000011', 'Diagnóstico', null, 'corretiva') as os_a \gset
select pcm.sso_criar_os_chamado_autorizado(gen_random_uuid(), pg_temp.revisao(),
  '21400000-0000-4000-8000-000000000003', '21400000-0000-4000-8000-000000000002',
  '21400000-0000-4000-8000-000000000012', 'Correção', null, 'corretiva') as os_b \gset
reset role;
update pcm.ordens_servico set status = 'finalizado' where id = '21400000-0000-4000-8000-000000000011';
set local role authenticated;
select throws_ok($$ select pg_temp.comando('declarar_composicao') $$,
  '23514', 'composicao_invalida', 'exige parcela antes de declarar composição');
select lives_ok($$ select pg_temp.comando('adicionar_parcela', '21400000-0000-4000-8000-000000000021', 'Diagnóstico e correção') $$,
  'registra parcela pela ação do formulário');
select lives_ok($$ select pg_temp.comando('atender_parcela', '21400000-0000-4000-8000-000000000021', null,
  '21400000-0000-4000-8000-000000000011') $$, 'associa parcela à OS A finalizada pela ação do formulário');
select lives_ok($$ select pg_temp.comando('declarar_composicao') $$, 'declara a composição após registrar a parcela');
select throws_ok($$ select pg_temp.encerrar() $$, '23514', 'escopo_nao_atendido', 'OS B aberta impede encerramento mesmo com composição completa');

reset role;
update pcm.ordens_servico set status = 'finalizado' where id = '21400000-0000-4000-8000-000000000012';
set local role authenticated;
select is(
  (select count(*) from pcm.sso_listar_itens_aptidao_chamado('21400000-0000-4000-8000-000000000002',
    '21400000-0000-4000-8000-000000000003', 'os', null, 20) where diagnostico = 'finalizada'),
  2::bigint, 'diagnóstico da tela lista as duas OS finalizadas'
);
select is(pg_temp.encerrar()->>'osAlteradas', 'false', 'encerra após finalizar B, preservando as OS');
reset role;
select ok((select sso_encerrado_em is not null from pcm.chamados where id = '21400000-0000-4000-8000-000000000003'),
  'encerra integralmente o Chamado');
select * from finish();
rollback;
