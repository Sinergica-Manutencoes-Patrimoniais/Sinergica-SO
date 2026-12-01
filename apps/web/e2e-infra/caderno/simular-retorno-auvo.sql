-- E00-S34: SIMULADOR do retorno de campo do Auvo na pilha local do caderno. Escreve um envelope
-- fictício em pcm.origem_campo_inbox e chama o MESMO processador do webhook
-- (pcm.sso_processar_tarefa_campo_atomica) como service_role. Nada vem do Auvo, nada vai para ele.
-- Variáveis: :titulo, :chamado (uuid ou vazio = sem referência), :status (aberta|em_andamento|concluida).
\set ON_ERROR_STOP on
select set_config('caderno.titulo', :'titulo', false), set_config('caderno.chamado', :'chamado', false),
       set_config('caderno.status', :'status', false);
do $$
declare v_env uuid := gen_random_uuid(); v_task bigint; v_res jsonb;
begin
  if coalesce(current_setting('app.caderno_permitir_seed', true), '') <> 'sim'
     or exists (select 1 from auth.users where email is null or lower(email) !~ '\.invalid$')
     or exists (select 1 from vault.secrets) then
    raise exception 'trava_anti_producao: simulador só roda na pilha local do caderno';
  end if;
  select coalesce(max(task_id), 990200100) + 1 into v_task from pcm.origem_campo_inbox where task_id between 990200000 and 990299999;
  insert into pcm.origem_campo_inbox (id, integracao, task_id, chave_evento, cliente_externo_id, ocorrido_em, payload)
  values (v_env, 'auvo', v_task, 'caderno-simulado-' || v_task, '990000001', now(),
          jsonb_strip_nulls(jsonb_build_object('taskId', v_task::text, 'clienteId', '990000001',
            'titulo', current_setting('caderno.titulo'), 'descricao', 'Retorno simulado (pilha local do caderno)',
            'status', current_setting('caderno.status'), 'ordem', v_task::text,
            'chamadoId', nullif(current_setting('caderno.chamado'), ''), 'tecnicoId', '990100001')));
  perform set_config('request.jwt.claims', '{"role":"service_role"}', true);
  v_res := pcm.sso_processar_tarefa_campo_atomica(v_env, 'cade0000-0000-4000-8000-0000000a2501',
    jsonb_strip_nulls(jsonb_build_object('titulo', current_setting('caderno.titulo'),
      'descricao', 'Retorno simulado (pilha local do caderno)', 'statusCampo', current_setting('caderno.status'),
      'chamadoId', nullif(current_setting('caderno.chamado'), ''), 'referenciaInvalida', false,
      'ordemExterna', v_task::text, 'tecnicoAuvoId', '990100001')));
  raise notice 'retorno simulado (task %): %', v_task, v_res;
end $$;
