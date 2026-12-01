-- E01-S188 · Massa de teste do caderno de regras (12/2026) no cliente "Sinérgica - Escritório".
-- Casos atendidos: V-103 (OS finalizada), V-104 e V-605 (OS em Validação PCM), V-604 (avaliação).
-- A conta de síndico (V-601 a V-605) NÃO é criada aqui: ver E01-S188-massa-caderno-LEIAME.md.
--
-- O QUE FAZ (tudo numa transação; ou cria tudo, ou nada):
--   1. Chamado A + OS A "[TESTE CADERNO] OS finalizada ..."      -> termina em finalizado
--   2. Chamado B + OS B "[TESTE CADERNO] OS em Validação PCM ..."  -> termina em validacao_pcm
--   Pelo MESMO caminho da tela "Nova OS" (supabase-ordem-servico-adapter.ts: criarOrdemServico):
--   fn_proximo_numero_chamado -> insert chamados (origem manual) -> evento "criado" -> insert
--   ordens_servico (status solicitacao, numero do Chamado) -> Chamado convertido_os -> evento
--   "os_gerada". As fases mudam só por pcm.fn_operacao_alterar_status_lote (o RPC do Kanban), uma
--   transição permitida por vez: solicitacao -> planejamento -> em_execucao -> validacao_pcm
--   [-> finalizado]. Tudo roda como o ATOR autenticado (role authenticated + claims do hook de
--   token), então RLS, gatilhos e a exigência de execucao.validar valem como na tela.
--
-- AUVO: nada vai ao Auvo. auvo_task_id fica NULL; pcm.ordens_servico e pcm.chamados não têm
--   gatilho de fila (pcm.auvo_sync_outbox só recebe de clientes, equipamentos, tickets etc., conferido
--   no catálogo de produção em 01/12/2026); tarefa Auvo só nasce pelas Edge Functions
--   pcm-auvo-create-task / pcm-auvo-open-task, chamadas por botão da tela. O script confere no fim
--   que o outbox não ganhou linha nesta transação e que as OS seguem sem auvo_task_id.
--
-- IDEMPOTENTE: ids fixos (cade2026-1201-...). Se a massa já existe, não cria nada e só relata o
--   estado atual (as OS podem ter mudado de fase pelos próprios testes, ex.: V-104 finaliza a OS B).
--   Se existe pela metade, ou foi revertida, ou há registro com o mesmo título fora dos ids fixos: aborta.
--
-- COMO RODAR (psql ou SQL Editor do Supabase, como postgres):
--   1. Troque PREENCHER pelo e-mail do ator: superadmin ou usuário com pcm:escrita E concessão
--      ativa de execucao.validar no Escritório (o mesmo perfil do Gestor PCM do caderno).
--   2. Troque 'nao' por 'sim' em sso.massa_caderno_autorizada.
--   3. sso.massa_caderno_sindico_email: deixe vazio se o Escritório ainda NÃO tem acesso ao Portal
--      (recomendado: rodar ANTES de criar o síndico de teste). Se já tiver, informe o e-mail dessa
--      conta; se a conta vinculada for de outra pessoa, o script aborta (ver PORTAL abaixo).
--   4. Rode o arquivo inteiro. O SELECT final é o log do que existe.
--
-- PORTAL: cada evento de status da OS e o evento "os_gerada" do Chamado viram notificação do Portal
--   (gatilhos trg_portal_notificar_os/_chamado, ~11 por rodada) e, via pg_net, e-mail ao ÚNICO
--   síndico vinculado ao cliente (portal-notificar-email). Por isso a guarda 3b.
-- Reverter: E01-S188-massa-caderno-reverter.sql.

begin;
set local sso.massa_caderno_ator_email = 'PREENCHER';
set local sso.massa_caderno_autorizada = 'nao';
set local sso.massa_caderno_sindico_email = '';

do $massa$
declare
  c_cliente_nome constant text := 'Sinérgica - Escritório';
  c_ch_a constant uuid := 'cade2026-1201-4000-8000-0000000000a1';
  c_os_a constant uuid := 'cade2026-1201-4000-8000-0000000000b1';
  c_ch_b constant uuid := 'cade2026-1201-4000-8000-0000000000a2';
  c_os_b constant uuid := 'cade2026-1201-4000-8000-0000000000b2';
  c_titulo_a constant text := '[TESTE CADERNO] OS finalizada de teste (V-103, V-604)';
  c_titulo_b constant text := '[TESTE CADERNO] OS em Validação PCM de teste (V-104, V-605)';
  c_desc constant text := 'Massa de teste do caderno de regras 12/2026. Registro fictício, sem envio ao Auvo. Não executar em campo.';
  v_email text := current_setting('sso.massa_caderno_ator_email', true);
  v_ator uuid;
  v_papel text;
  v_cliente uuid;
  v_n_clientes int;
  v_existentes int;
  v_apagados int;
  v_outbox_antes bigint;
  v_claims jsonb;
  v_numero text;
  v_item record;
  v_passo text;
  v_res record;
  v_sindico_email text;
begin
  -- Guarda 0: autorização explícita e sessão capaz de agir como usuário.
  if current_setting('sso.massa_caderno_autorizada', true) is distinct from 'sim' then
    raise exception 'massa_caderno_nao_autorizada: troque sso.massa_caderno_autorizada para sim';
  end if;
  if not pg_has_role(current_user, 'authenticated', 'MEMBER') then
    raise exception 'sessao_sem_role_authenticated: rode como postgres (SQL Editor ou psql)';
  end if;

  -- Guarda 1: ator existe, ativo, com papel que escreve no PCM.
  if v_email is null or v_email = '' or v_email = 'PREENCHER' then
    raise exception 'ator_nao_informado: preencha sso.massa_caderno_ator_email';
  end if;
  select u.id into v_ator from auth.users u where lower(u.email) = lower(v_email);
  if v_ator is null then raise exception 'ator_inexistente: %', v_email; end if;
  select cu.papel into v_papel from config.usuarios cu where cu.user_id = v_ator and cu.ativo;
  if v_papel is null then raise exception 'ator_inativo_ou_sem_perfil'; end if;
  if v_papel = 'cliente-sindico' then raise exception 'ator_e_sindico: use um usuário interno'; end if;

  -- Guarda 2: o cliente Escritório existe e é único.
  select count(*), min(c.id::text)::uuid into v_n_clientes, v_cliente
    from pcm.clientes c where c.nome = c_cliente_nome and c.ativo and c.deleted_at is null;
  if v_n_clientes <> 1 then
    raise exception 'cliente_escritorio_ambiguo_ou_ausente: % cliente(s) ativo(s) com nome %', v_n_clientes, c_cliente_nome;
  end if;

  -- Guarda 3: idempotência e "nada já criado".
  select count(*), count(*) filter (where x.deleted_at is not null) into v_existentes, v_apagados from (
    select id, deleted_at from pcm.chamados where id in (c_ch_a, c_ch_b)
    union all select id, deleted_at from pcm.ordens_servico where id in (c_os_a, c_os_b)) x;
  if v_apagados > 0 then
    raise exception 'massa_revertida: os ids fixos já foram usados e revertidos; não recrio por cima (ajuste os ids se quiser outra rodada)';
  end if;
  if v_existentes = 4 then
    if exists (select 1 from pcm.ordens_servico o
                where o.id in (c_os_a, c_os_b)
                  and (o.client_id <> v_cliente or o.chamado_id not in (c_ch_a, c_ch_b) or o.titulo not like '[TESTE CADERNO]%')) then
      raise exception 'massa_divergente: ids fixos existem mas não batem com cliente/título/Chamado esperados';
    end if;
    raise notice 'massa_ja_existe: nada criado. Estado atual no SELECT final.';
    return;
  elsif v_existentes > 0 then
    raise exception 'massa_parcial: % de 4 registros existem; investigue antes de rodar de novo', v_existentes;
  end if;
  if exists (select 1 from pcm.ordens_servico o where o.client_id = v_cliente and o.deleted_at is null and o.titulo in (c_titulo_a, c_titulo_b))
     or exists (select 1 from pcm.chamados c where c.cliente_id = v_cliente and c.deleted_at is null and c.titulo in (c_titulo_a, c_titulo_b)) then
    raise exception 'massa_duplicada: já existe OS/Chamado com o mesmo título no Escritório, fora dos ids fixos';
  end if;

  -- Guarda 3b: as notificações da massa não podem ir por e-mail a um síndico real.
  select u.email into v_sindico_email
    from config.usuario_cliente uc join auth.users u on u.id = uc.user_id where uc.cliente_id = v_cliente;
  if v_sindico_email is not null
     and lower(v_sindico_email) is distinct from lower(nullif(current_setting('sso.massa_caderno_sindico_email', true), '')) then
    raise exception 'escritorio_tem_acesso_portal_nao_declarado: o Escritório já tem conta de Portal e ela não é a informada em sso.massa_caderno_sindico_email; as notificações da massa iriam por e-mail a essa conta';
  end if;

  select count(*) into v_outbox_antes from pcm.auvo_sync_outbox;

  -- Agir como o ator, com as claims que o hook de token daria no login.
  v_claims := config.custom_access_token_hook(jsonb_build_object(
    'user_id', v_ator,
    'claims', jsonb_build_object('sub', v_ator, 'role', 'authenticated', 'aud', 'authenticated', 'email', v_email)
  )) -> 'claims';
  perform set_config('request.jwt.claims', v_claims::text, true);
  execute 'set local role authenticated';

  -- Guarda 4 (já como o ator): escreve no PCM e tem execucao.validar no Escritório.
  if not (auth.jwt() ->> 'user_role' = 'superadmin' or auth.jwt() -> 'user_modulos' ->> 'pcm' = 'escrita') then
    raise exception 'ator_sem_escrita_pcm: papel %', v_papel;
  end if;
  if config.sso_autorizar_acao('execucao.validar', v_cliente) is distinct from true then
    raise exception 'ator_sem_execucao_validar_no_escritorio: conceda execucao.validar ao ator neste Cliente ou use outro ator';
  end if;

  for v_item in
    select * from (values
      (c_ch_a, c_os_a, c_titulo_a, array['planejamento','em_execucao','validacao_pcm','finalizado']),
      (c_ch_b, c_os_b, c_titulo_b, array['planejamento','em_execucao','validacao_pcm'])
    ) t(ch, os, titulo, fases)
  loop
    v_numero := pcm.fn_proximo_numero_chamado();
    insert into pcm.chamados (id, numero, cliente_id, titulo, descricao, origem, created_by, updated_by)
      values (v_item.ch, v_numero, v_cliente, v_item.titulo, c_desc, 'manual', v_ator, v_ator);
    insert into pcm.chamados_eventos (chamado_id, tipo, metadata)
      values (v_item.ch, 'criado', jsonb_build_object('numero', v_numero, 'auto', true));
    insert into pcm.ordens_servico (id, numero, client_id, titulo, descricao, categoria, status, prioridade,
        gravidade, urgencia, tendencia, origem, created_by, chamado_id)
      values (v_item.os, v_numero, v_cliente, v_item.titulo, c_desc, 'corretiva', 'solicitacao', 'media',
        3, 3, 3, 'solicitacao_cliente', v_ator, v_item.ch);
    update pcm.chamados set status = 'convertido_os', ordem_servico_id = v_item.os, updated_at = now(), updated_by = v_ator
      where id = v_item.ch and ordem_servico_id is null;
    if not found then raise exception 'chamado_nao_vinculado: %', v_numero; end if;
    insert into pcm.chamados_eventos (chamado_id, tipo, metadata)
      values (v_item.ch, 'os_gerada', jsonb_build_object('ordemServicoId', v_item.os));
    raise notice 'criado: Chamado % e OS % "%"', v_numero, v_item.os, v_item.titulo;

    foreach v_passo in array v_item.fases loop
      select * into v_res from pcm.fn_operacao_alterar_status_lote(array[v_item.os], v_passo);
      if v_res.sucesso is not true then
        raise exception 'transicao_recusada: OS % para %: %', v_numero, v_passo, v_res.erro;
      end if;
      raise notice '  % -> %', v_numero, v_passo;
    end loop;
  end loop;

  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);

  -- Conferência final: nada foi para a fila do Auvo e nenhuma OS ganhou tarefa Auvo.
  if (select count(*) from pcm.auvo_sync_outbox) <> v_outbox_antes then
    raise exception 'outbox_auvo_alterado: a transação colocaria algo na fila do Auvo; abortado';
  end if;
  if exists (select 1 from pcm.ordens_servico where id in (c_os_a, c_os_b) and auvo_task_id is not null) then
    raise exception 'os_com_auvo_task_id: abortado';
  end if;
end
$massa$;

-- Log: o que existe agora (ids fixos).
select 'OS' as registro, o.numero, o.status, o.titulo, o.id, o.auvo_task_id, o.created_at, o.deleted_at
  from pcm.ordens_servico o where o.id in ('cade2026-1201-4000-8000-0000000000b1', 'cade2026-1201-4000-8000-0000000000b2')
union all
select 'Chamado', c.numero, c.status, c.titulo, c.id, null, c.created_at, c.deleted_at
  from pcm.chamados c where c.id in ('cade2026-1201-4000-8000-0000000000a1', 'cade2026-1201-4000-8000-0000000000a2')
order by 1, 2;

commit;
