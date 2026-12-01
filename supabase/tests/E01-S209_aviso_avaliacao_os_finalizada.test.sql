-- E01-S209_aviso_avaliacao_os_finalizada.test.sql — pgTAP
-- O aviso "Avalie o atendimento" nasce quando a OS do Cliente vai a 'finalizado' (status canônico),
-- uma única vez por OS, e só o síndico daquele Cliente o vê.
begin;
select plan(10);

insert into auth.users (id, instance_id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
values ('00000000-0000-0000-0000-000000002091', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'sindico-s209@test.local', crypt('x', gen_salt('bf')), now(), '{}', '{}', now(), now())
on conflict (id) do nothing;
insert into config.usuarios (user_id, papel, nome) values ('00000000-0000-0000-0000-000000002091', 'cliente-sindico', 'Síndico S209') on conflict (user_id) do nothing;
insert into pcm.clientes (id, nome, created_by) values
  ('00000000-0000-0000-0000-0000000020a9', '[TESTE] Condomínio A S209', '00000000-0000-0000-0000-000000002091'),
  ('00000000-0000-0000-0000-0000000020b9', '[TESTE] Condomínio B S209', '00000000-0000-0000-0000-000000002091');
insert into config.usuario_cliente (user_id, cliente_id) values ('00000000-0000-0000-0000-000000002091', '00000000-0000-0000-0000-0000000020a9');

insert into pcm.ordens_servico (id, client_id, numero, titulo, categoria, status, created_by) values
  ('00000000-0000-0000-0000-0000000029d1', '00000000-0000-0000-0000-0000000020a9', 'OS-S209-1', '[TESTE] vai a finalizado', 'corretiva', 'solicitacao', '00000000-0000-0000-0000-000000002091'),
  ('00000000-0000-0000-0000-0000000029d2', '00000000-0000-0000-0000-0000000020a9', 'OS-S209-2', '[TESTE] segue aberta', 'corretiva', 'solicitacao', '00000000-0000-0000-0000-000000002091'),
  ('00000000-0000-0000-0000-0000000029d3', '00000000-0000-0000-0000-0000000020a9', 'OS-S209-3', '[TESTE] cancelada', 'corretiva', 'solicitacao', '00000000-0000-0000-0000-000000002091'),
  ('00000000-0000-0000-0000-0000000029d4', '00000000-0000-0000-0000-0000000020b9', 'OS-S209-4', '[TESTE] finalizada de B', 'corretiva', 'solicitacao', '00000000-0000-0000-0000-000000002091');

-- Caminho real, sem desligar gatilho: o UPDATE de status gera os_status_eventos
-- (trg_os_status_eventos, 0020), que dispara trg_portal_notificar_os.
update pcm.ordens_servico set status = 'em_execucao' where id = '00000000-0000-0000-0000-0000000029d2';
update pcm.ordens_servico set status = 'finalizado' where id in ('00000000-0000-0000-0000-0000000029d1','00000000-0000-0000-0000-0000000029d4');
update pcm.ordens_servico set status = 'cancelado' where id = '00000000-0000-0000-0000-0000000029d3';

select is((select count(*) from pcm.portal_notificacoes
            where referencia_id = '00000000-0000-0000-0000-0000000029d1' and tipo = 'satisfacao'
              and titulo = 'Avalie o atendimento' and cliente_id = '00000000-0000-0000-0000-0000000020a9'),
          1::bigint, 'OS do Cliente A vai a finalizado: um aviso "Avalie o atendimento" para o Cliente A');
select is((select count(*) from pcm.portal_notificacoes
            where referencia_id = '00000000-0000-0000-0000-0000000029d2' and tipo = 'satisfacao'),
          0::bigint, 'OS aberta (em execução): nenhum aviso de avaliação');
select is((select count(*) from pcm.portal_notificacoes
            where referencia_id = '00000000-0000-0000-0000-0000000029d3' and tipo = 'satisfacao'),
          0::bigint, 'OS cancelada: nenhum aviso de avaliação');
select is((select count(*) from pcm.portal_notificacoes
            where referencia_id = '00000000-0000-0000-0000-0000000029d2' and tipo = 'os'
              and titulo = 'Ordem de serviço atualizada' and mensagem = 'A ordem de serviço mudou para: em execucao.'),
          1::bigint, 'OS aberta segue recebendo o aviso genérico "Ordem de serviço atualizada" (comportamento preservado)');
select is((select cliente_id from pcm.portal_notificacoes
            where referencia_id = '00000000-0000-0000-0000-0000000029d4' and tipo = 'satisfacao'),
          '00000000-0000-0000-0000-0000000020b9'::uuid, 'OS finalizada de B: aviso vai para o Cliente B, não para A');

-- Reprocessar: reabre e finaliza de novo; e o mesmo evento chega outra vez.
update pcm.ordens_servico set status = 'em_execucao' where id = '00000000-0000-0000-0000-0000000029d1';
update pcm.ordens_servico set status = 'finalizado' where id = '00000000-0000-0000-0000-0000000029d1';
insert into pcm.os_status_eventos (ordem_servico_id, status_anterior, status_novo, origem)
  values ('00000000-0000-0000-0000-0000000029d1', 'em_execucao', 'finalizado', 'pcm');
select is((select count(*) from pcm.portal_notificacoes
            where referencia_id = '00000000-0000-0000-0000-0000000029d1' and tipo = 'satisfacao'),
          1::bigint, 'OS finalizada de novo / evento reprocessado: continua um único aviso de avaliação');

-- O que o síndico de A enxerga (RLS de portal_notificacoes).
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-000000002091","role":"authenticated","user_role":"cliente-sindico","cliente_id":"00000000-0000-0000-0000-0000000020a9","user_modulos":{"area-cliente":"leitura"}}';
select is((select count(*) from pcm.portal_notificacoes where tipo = 'satisfacao'
            and referencia_id in ('00000000-0000-0000-0000-0000000029d1','00000000-0000-0000-0000-0000000029d2','00000000-0000-0000-0000-0000000029d3','00000000-0000-0000-0000-0000000029d4')),
          1::bigint, 'síndico de A vê exatamente um aviso de avaliação');
select is((select referencia_id from pcm.portal_notificacoes where tipo = 'satisfacao'
            and referencia_id in ('00000000-0000-0000-0000-0000000029d1','00000000-0000-0000-0000-0000000029d4')),
          '00000000-0000-0000-0000-0000000029d1'::uuid, 'o aviso visível ao síndico de A é o da OS de A');
select is((select count(*) from pcm.portal_notificacoes where referencia_id = '00000000-0000-0000-0000-0000000029d4'),
          0::bigint, 'síndico de A não vê nenhum aviso da OS de B');
reset role;

-- O índice que garante a unicidade existe (não depende do NOT EXISTS de quem escreve).
select throws_ok($$ insert into pcm.portal_notificacoes (cliente_id, tipo, titulo, mensagem, referencia_tipo, referencia_id)
  values ('00000000-0000-0000-0000-0000000020a9','satisfacao','Avalie o atendimento','x','os_status_eventos','00000000-0000-0000-0000-0000000029d1') $$,
  '23505', null, 'segundo aviso de avaliação para a mesma OS: recusado pelo banco');

select * from finish();
rollback;
