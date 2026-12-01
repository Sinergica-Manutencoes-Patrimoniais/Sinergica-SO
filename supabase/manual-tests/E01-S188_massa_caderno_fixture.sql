-- E01-S188: fixture LOCAL para ensaiar supabase/manual-rollout/E01-S188-massa-caderno-*.sql.
-- Só roda em banco local descartável (exige sso.massa_caderno_fixture_local=sim). Nenhum dado real.
-- Cria: cliente "Sinérgica - Escritório" fictício, um cliente vizinho, e três atores (.invalid):
--   gestor  = superadmin COM concessão execucao.validar no Escritório (caminho feliz)
--   semcap  = superadmin SEM concessão (contraprova: o script deve recusar)
--   leitor  = colaborador com pcm:leitura (contraprova: o script deve recusar)
do $$ begin
  if coalesce(current_setting('sso.massa_caderno_fixture_local', true), '') <> 'sim' then
    raise exception 'fixture só roda em banco local (sso.massa_caderno_fixture_local=sim)';
  end if;
end $$;

insert into auth.users (id, instance_id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
  confirmation_token, recovery_token, email_change_token_new, email_change,
  email_change_token_current, phone_change, phone_change_token, reauthentication_token)
select v.id, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', v.email, '', now(),
  '{"provider":"email","providers":["email"]}', '{}', now(), now(), '', '', '', '', '', '', '', ''
from (values
  ('f1c00000-0000-4000-8000-000000000001'::uuid, 'gestor-pcm@massa-caderno.invalid'),
  ('f1c00000-0000-4000-8000-000000000002'::uuid, 'superadmin-sem-concessao@massa-caderno.invalid'),
  ('f1c00000-0000-4000-8000-000000000003'::uuid, 'leitor-pcm@massa-caderno.invalid')
) v(id, email)
on conflict (id) do nothing;

insert into config.usuarios (user_id, papel, nome, ativo) values
  ('f1c00000-0000-4000-8000-000000000001', 'superadmin', 'Gestor PCM (fixture)', true),
  ('f1c00000-0000-4000-8000-000000000002', 'superadmin', 'Superadmin sem concessão (fixture)', true),
  ('f1c00000-0000-4000-8000-000000000003', 'colaborador', 'Leitor PCM (fixture)', true)
on conflict (user_id) do nothing;
insert into config.usuario_modulos (user_id, modulo, nivel)
values ('f1c00000-0000-4000-8000-000000000003', 'pcm', 'leitura')
on conflict do nothing;

insert into pcm.clientes (id, nome, tipo, status_comercial, ativo, cidade, estado, created_by) values
  ('f1c00000-0000-4000-8000-0000000000c1', 'Sinérgica - Escritório', 'cliente', 'ativo', true,
   'Cidade Fictícia', 'SP', 'f1c00000-0000-4000-8000-000000000001'),
  ('f1c00000-0000-4000-8000-0000000000c2', 'Condomínio Vizinho (fixture)', 'cliente', 'ativo', true,
   'Cidade Fictícia', 'SP', 'f1c00000-0000-4000-8000-000000000001')
on conflict (id) do nothing;

insert into config.sso_concessoes (usuario_id, acao, cliente_id, ativa)
select 'f1c00000-0000-4000-8000-000000000001', 'execucao.validar', 'f1c00000-0000-4000-8000-0000000000c1', true
where not exists (select 1 from config.sso_concessoes
  where usuario_id = 'f1c00000-0000-4000-8000-000000000001' and acao = 'execucao.validar');
