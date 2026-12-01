-- E00-S31 (SEC-006): seed FICTÍCIO da suíte E2E, aplicado só no Supabase local por
-- `rodar-e2e-local.sh`. Nenhum dado real. Idempotente (pode rodar a cada execução).
-- Não é migration nem `db.seed` do config.toml: não entra no pgTAP do CI nem em produção.

do $$
begin
  if coalesce(current_setting('app.e2e_permitir_seed', true), '') <> 'sim' then
    raise exception 'seed-e2e.sql só roda via rodar-e2e-local.sh (app.e2e_permitir_seed=sim)';
  end if;
end $$;

-- Usuário superadmin fictício (domínio .invalid). Senha só vale no banco local.
insert into auth.users (
  id, instance_id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
  confirmation_token, recovery_token, email_change_token_new, email_change,
  email_change_token_current, phone_change, phone_change_token, reauthentication_token
) values (
  'e2e00000-0000-4000-8000-000000000001', '00000000-0000-0000-0000-000000000000',
  'authenticated', 'authenticated', 'e2e-superadmin@sinergica.invalid',
  extensions.crypt('e2e-local-somente', extensions.gen_salt('bf')), now(),
  '{"provider":"email","providers":["email"]}', '{"nome":"Superadmin E2E"}', now(), now(),
  '', '', '', '', '', '', '', ''
) on conflict (id) do update
  set encrypted_password = excluded.encrypted_password, email_confirmed_at = now();

insert into auth.identities (id, user_id, provider_id, provider, identity_data, created_at, updated_at, last_sign_in_at)
values (
  'e2e00000-0000-4000-8000-000000000001', 'e2e00000-0000-4000-8000-000000000001',
  'e2e00000-0000-4000-8000-000000000001', 'email',
  '{"sub":"e2e00000-0000-4000-8000-000000000001","email":"e2e-superadmin@sinergica.invalid","email_verified":true}',
  now(), now(), now()
) on conflict do nothing;

insert into config.usuarios (user_id, papel, nome, ativo)
values ('e2e00000-0000-4000-8000-000000000001', 'superadmin', 'Superadmin E2E', true)
on conflict (user_id) do update set papel = 'superadmin', ativo = true;

-- E00-S32: receita fictícia no MÊS CORRENTE (R$ 1.000,00, "Outras receitas"). A provisão de
-- imposto (E04-S10) só gera linha quando a competência tem receita; o banco local começa sem
-- nenhuma. Um lançamento por mês (id derivado do mês): idempotente e nunca reescreve um mês antigo
-- (que pode estar fechado pelo teste de fechamento).
insert into financeiro.lancamentos (
  id, tipo, status, valor_centavos, data_competencia, data_pagamento, categoria_id, origem,
  descricao, created_by
)
select md5('e2e-receita-' || to_char(current_date, 'YYYY-MM'))::uuid, 'entrada', 'realizado', 100000,
       date_trunc('month', current_date)::date, date_trunc('month', current_date)::date, c.id,
       'manual', 'Receita fictícia do mês (E2E)', 'e2e00000-0000-4000-8000-000000000001'
from financeiro.categorias c
where c.nome = 'Outras receitas' and c.parent_id is null and c.tipo = 'entrada'
on conflict (id) do nothing;

-- Clientes fictícios: os testes de Chamado, Contas e lista de Clientes partem de pelo menos um
-- cliente existente (o banco local começa vazio). Nomes inventados, sem CNPJ nem Auvo.
insert into pcm.clientes (id, nome, tipo, status_comercial, ativo, cidade, estado, created_by)
values
  ('e2e00000-0000-4000-8000-0000000000c1', 'Condomínio Fictício Alfa (E2E)', 'cliente', 'ativo', true,
   'Cidade Fictícia', 'SP', 'e2e00000-0000-4000-8000-000000000001'),
  ('e2e00000-0000-4000-8000-0000000000c2', 'Condomínio Fictício Beta (E2E)', 'cliente', 'ativo', true,
   'Cidade Fictícia', 'SP', 'e2e00000-0000-4000-8000-000000000001')
on conflict (id) do nothing;

-- E00-S32: conta INATIVA fictícia. A Lista de Contas do Comercial mostra inativas (E03-S01 AC-7),
-- o que a Lista de Clientes do PCM esconde; sem uma inativa no banco o teste não prova nada.
insert into pcm.clientes (id, nome, tipo, status_comercial, ativo, cidade, estado, created_by)
values
  ('e2e00000-0000-4000-8000-0000000000c3', 'Condomínio Fictício Inativo (E2E)', 'cliente', 'ativo', false,
   'Cidade Fictícia', 'SP', 'e2e00000-0000-4000-8000-000000000001')
on conflict (id) do update set ativo = false;

-- E00-S32: funcionários fictícios do PCM, só para dar cargos à Precificação (E03-S03 AC-4).
-- Dois cargos com grafias variantes do mesmo papel (o caso real que motivou a lista fechada),
-- um repetido com espaço sobrando (a lista deduplica) e um de funcionário inativo (não entra).
-- Sem Auvo: o trigger só enfileira no outbox local; nada sai do banco local.
insert into pcm.funcionarios (id, nome, cargo, ativo, created_by)
values
  ('e2e00000-0000-4000-8000-0000000000f1', 'Técnico Fictício Um (E2E)', 'Téc. Fictício E2E', true,
   'e2e00000-0000-4000-8000-000000000001'),
  ('e2e00000-0000-4000-8000-0000000000f2', 'Técnico Fictício Dois (E2E)', 'Técnico Fictício E2E', true,
   'e2e00000-0000-4000-8000-000000000001'),
  ('e2e00000-0000-4000-8000-0000000000f3', 'Técnico Fictício Três (E2E)', 'Técnico Fictício E2E ', true,
   'e2e00000-0000-4000-8000-000000000001'),
  ('e2e00000-0000-4000-8000-0000000000f4', 'Técnico Fictício Inativo (E2E)', 'Cargo Inativo E2E', false,
   'e2e00000-0000-4000-8000-000000000001')
on conflict (id) do nothing;

-- E00-S32: concessões de capacidade (E01-S179) do superadmin fictício. Papel não basta: as RPCs
-- mediadas exigem concessão explícita da ação (`config.sso_autorizar_acao`), que em produção um
-- administrador dá em Configurações > Capacidades. Sem elas a jornada para no servidor
-- (ex.: vincular levantamento → `proposta_indisponivel_ou_sem_acesso`). Só as ações que a suíte
-- exercita; globais (cliente_id nulo) porque cada teste cria o próprio Cliente.
insert into config.sso_concessoes (usuario_id, acao, cliente_id, ativa)
select 'e2e00000-0000-4000-8000-000000000001', acao, null, true
from unnest(array['orcamento.emitir', 'chamado.os.criar']) as acao
on conflict (usuario_id, perfil_id, acao, cliente_id) do update set ativa = true;

-- E00-S32: e-mail de contato fictício (.invalid) nos clientes ativos. A emissão de cobrança exige
-- e-mail antes de consultar a integração (Mercado Pago, inativa no banco local: nada sai daqui).
update pcm.clientes set contato_email = 'contato-alfa@condominio-ficticio.invalid'
where id = 'e2e00000-0000-4000-8000-0000000000c1' and contato_email is null;
update pcm.clientes set contato_email = 'contato-beta@condominio-ficticio.invalid'
where id = 'e2e00000-0000-4000-8000-0000000000c2' and contato_email is null;
