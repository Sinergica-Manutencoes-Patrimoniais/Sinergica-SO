-- E00-S46 — Escopo por Cliente, fatia F6: Edge Functions com service_role (ADR-1713).
--
-- 1. Personificação. As RPCs `*_servico` são chamadas pelas Edge Functions com a chave de serviço e
--    personificam o usuário real (set_config de request.jwt.claims com sub e user_role) antes de
--    chamar a função interna. O GUC `role` continua `service_role`, e a F0 tratava qualquer papel
--    fora de authenticated/anon como "sessão de sistema" (escopo global). Assim, uma guarda de
--    escopo alcançada pela personificação viraria global. Agora só é sistema quem não tem `sub` nas
--    claims: migration, cron, trigger como dono e service_role SEM personificação. Com `sub`, o
--    escopo é o do usuário personificado (o papel do JWT personificado tem de bater com o do banco,
--    como sempre). Gate desligado: sso_escopo_cliente_global() continua true para todos.
--
-- 2. config.sso_registro_no_escopo_do_usuario(usuario, tipo, id) → boolean, só para service_role.
--    A Edge Function passa o usuário do requireAuth (nunca do corpo) e o id do registro que recebeu;
--    o Cliente é resolvido AQUI, a partir do registro (nunca de um cliente_id vindo do corpo).
--      gate desligado → true (nada muda);
--      registro inexistente → true (a Edge Function segue e responde o 404 que já respondia);
--      registro sem Cliente → true (só a regra de módulo);
--      usuário inativo ou síndico → false;
--      senão → Cliente do registro no escopo do usuário (papel global, concessão global ou no Cliente).
--    Tipos: cliente, os, lancamento, ocorrencia_preventiva, avaliacao_preventiva, pmoc_record e
--    'global' (exige escopo global: ação que toca todos os Clientes, como a sincronização do Auvo).
--
-- Reverso: recriar sso_escopo_cliente_sessao_sistema como na 1932; drop function
-- config.sso_registro_no_escopo_do_usuario(uuid, text, uuid).

create or replace function config.sso_escopo_cliente_sessao_sistema()
returns boolean language sql stable set search_path = '' as $$
  select coalesce(nullif(current_setting('role', true), ''), 'none') not in ('authenticated', 'anon')
     and coalesce(nullif(nullif(current_setting('request.jwt.claims', true), ''), '{}')::jsonb ->> 'sub', '') = ''
     and coalesce(current_setting('request.jwt.claim.sub', true), '') = '';
$$;
revoke all on function config.sso_escopo_cliente_sessao_sistema() from public, anon;
grant execute on function config.sso_escopo_cliente_sessao_sistema() to authenticated, service_role;

create or replace function config.sso_registro_no_escopo_do_usuario(p_usuario_id uuid, p_tipo text, p_id uuid)
returns boolean language plpgsql stable security definer set search_path = '' as $$
declare
  v_achou boolean;
  v_cliente uuid;
  v_escopo record;
begin
  if not coalesce((select c.habilitado from config.sso_escopo_cliente_config c where c.id), false) then
    return true;
  end if;
  if p_usuario_id is null or p_tipo is null then return false; end if;
  if not exists (select 1 from config.usuarios u where u.user_id = p_usuario_id and u.ativo
                 and u.papel <> 'cliente-sindico') then
    return false;
  end if;
  select * into v_escopo from config.sso_escopo_cliente_calcular(p_usuario_id);
  if v_escopo.escopo_global then return true; end if;
  if p_tipo = 'global' then return false; end if;
  if p_id is null then return true; end if;

  case p_tipo
    when 'cliente' then
      select true, c.id into v_achou, v_cliente from pcm.clientes c where c.id = p_id;
    when 'os' then
      select true, o.client_id into v_achou, v_cliente from pcm.ordens_servico o where o.id = p_id;
    when 'lancamento' then
      select true, l.cliente_id into v_achou, v_cliente from financeiro.lancamentos l where l.id = p_id;
    when 'ocorrencia_preventiva' then
      select true, p.cliente_id into v_achou, v_cliente
        from pcm.ocorrencias_preventivas o join pcm.planos_preventivos p on p.id = o.plano_id where o.id = p_id;
    when 'avaliacao_preventiva' then
      select true, p.cliente_id into v_achou, v_cliente
        from pcm.avaliacoes_preventivas a
        join pcm.ocorrencias_preventivas o on o.id = a.ocorrencia_id
        join pcm.planos_preventivos p on p.id = o.plano_id where a.id = p_id;
    when 'pmoc_record' then
      select true, pr.client_id into v_achou, v_cliente
        from pcm.pmoc_records r join pcm.pmoc_properties pr on pr.id = r.property_id where r.id = p_id;
    else
      return false;
  end case;
  if not coalesce(v_achou, false) or v_cliente is null then return true; end if;
  return v_cliente = any (v_escopo.clientes);
end;
$$;
revoke all on function config.sso_registro_no_escopo_do_usuario(uuid, text, uuid) from public, anon, authenticated;
grant execute on function config.sso_registro_no_escopo_do_usuario(uuid, text, uuid) to service_role;
