-- 1917_E01-S210_portal_oculta_apagados.sql — Sinérgica SO
-- O Portal do Cliente mostrava OS, Chamados e demais registros com soft delete (deleted_at
-- preenchido): as policies de SELECT do síndico liberam por Cliente e não olham deleted_at.
--
-- Corrige só o critério deleted_at, sem mexer no resto do acesso:
--  * Tabelas com deleted_at que o síndico lê direto: uma policy RESTRITIVA de SELECT que esconde
--    a linha apagada de quem carrega o claim cliente_id. O custom_access_token_hook só emite
--    cliente_id para papel cliente-sindico e os ramos do síndico nas policies permissivas exigem
--    esse claim, então o efeito é exatamente "síndico não vê apagado". Equipe interna (sem o
--    claim) continua vendo o que via, inclusive apagados. Policy restritiva só estreita: não
--    concede nada, por isso não precisa de releitura ao vivo (ADR-1691 trata de concessão).
--  * comercial.portal_propostas (view security_barrier, dona postgres, é a fronteira do síndico
--    para propostas): passa a exigir proposta e oportunidade não apagadas.
-- Fora daqui, de propósito:
--  * pcm.clientes: esconder o próprio Cliente apagado derruba o Portal inteiro (o carregamento
--    exige a linha); isso é decisão de revogar acesso, não filtro de listagem.
--  * Tabelas filhas sem deleted_at (os_notas, chamados_eventos, inspecao_itens, pmoc_schedules,
--    pmoc_records, laudo_spda_pontos...): não têm o critério; a tela já as recorta pelo pai.
--  * Funções sso_portal_* (security definer) já filtram ordens_servico.deleted_at.
--  * financeiro.lancamentos e pcm.orcamentos_servico não têm deleted_at.
-- Aditiva.
--
-- Reverso:
--   drop policy if exists portal_oculta_apagado on pcm.ordens_servico;   (idem nas 6 tabelas)
--   recriar comercial.portal_propostas como em 0230 (sem os filtros de deleted_at).

drop policy if exists portal_oculta_apagado on pcm.ordens_servico;
create policy portal_oculta_apagado on pcm.ordens_servico as restrictive for select to authenticated
  using (deleted_at is null or nullif(auth.jwt() ->> 'cliente_id', '') is null);

drop policy if exists portal_oculta_apagado on pcm.chamados;
create policy portal_oculta_apagado on pcm.chamados as restrictive for select to authenticated
  using (deleted_at is null or nullif(auth.jwt() ->> 'cliente_id', '') is null);

drop policy if exists portal_oculta_apagado on pcm.inspecoes;
create policy portal_oculta_apagado on pcm.inspecoes as restrictive for select to authenticated
  using (deleted_at is null or nullif(auth.jwt() ->> 'cliente_id', '') is null);

drop policy if exists portal_oculta_apagado on pcm.laudos_spda;
create policy portal_oculta_apagado on pcm.laudos_spda as restrictive for select to authenticated
  using (deleted_at is null or nullif(auth.jwt() ->> 'cliente_id', '') is null);

drop policy if exists portal_oculta_apagado on pcm.pmoc_properties;
create policy portal_oculta_apagado on pcm.pmoc_properties as restrictive for select to authenticated
  using (deleted_at is null or nullif(auth.jwt() ->> 'cliente_id', '') is null);

drop policy if exists portal_oculta_apagado on pcm.pmoc_contracts;
create policy portal_oculta_apagado on pcm.pmoc_contracts as restrictive for select to authenticated
  using (deleted_at is null or nullif(auth.jwt() ->> 'cliente_id', '') is null);

create or replace view comercial.portal_propostas with (security_barrier = true) as
select p.id, p.oportunidade_id, o.cliente_id, p.tipo, p.status, p.escopo,
  p.preco_centavos, p.valido_ate, p.versao_atual, p.created_at,
  (select comercial.projecao_proposta_publica(v.payload) from comercial.proposta_versoes v
   where v.proposta_id = p.id and v.versao = p.versao_atual limit 1) as payload
from comercial.propostas p
join comercial.oportunidades o on o.id = p.oportunidade_id
where p.status in ('enviada', 'aceita', 'recusada')
  and p.deleted_at is null
  and o.deleted_at is null
  and exists (select 1 from config.usuario_cliente uc join config.usuarios u on u.user_id = uc.user_id
    where uc.user_id = auth.uid() and uc.cliente_id = o.cliente_id and u.ativo and u.papel = 'cliente-sindico');
