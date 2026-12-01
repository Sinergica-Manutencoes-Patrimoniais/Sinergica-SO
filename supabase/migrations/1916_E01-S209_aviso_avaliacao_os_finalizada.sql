-- 1916_E01-S209_aviso_avaliacao_os_finalizada.sql — Sinérgica SO
-- O gatilho trg_portal_notificar_os (0143) só criava o aviso "Avalie o atendimento" quando
-- os_status_eventos.status_novo = 'concluida', status que não existe em pcm.ordens_servico (o
-- canônico é 'finalizado', ver docs/glossary.md e 1914/E01-S207): o aviso nunca disparava e o
-- síndico recebia só "Ordem de serviço atualizada".
--
-- Recria pcm.fn_portal_notificar_evento() trocando o predicado por 'finalizado'. Nada mais muda:
-- o aviso continua indo para o Cliente da OS (portal_notificacoes.cliente_id = os.client_id, que o
-- síndico desse Cliente lê pela policy portal_notificacoes_select), com os mesmos tipo/título/
-- mensagem/referência; os ramos de chamado e laudo ficam idênticos aos de 0143.
--
-- Idempotência: uma OS finalizada de novo (reaberta e finalizada outra vez, ou evento reprocessado)
-- não ganha um segundo aviso de avaliação — a avaliação é uma por OS (unique em
-- portal_satisfacao.ordem_servico_id). Garantido por índice único parcial + ON CONFLICT DO NOTHING,
-- que também cobre duas transações concorrentes. Nesse caso nenhum aviso é criado (nem o genérico
-- "Ordem de serviço atualizada"), para não repetir o mesmo fato ao síndico.
-- O índice é seguro em produção: até aqui nada gravava tipo = 'satisfacao' (o único escritor é
-- este gatilho, cujo ramo nunca disparou), então não há duplicata para travar a criação.
--
-- Aditiva. Reverso: recriar a função como em 0143 e `drop index pcm.ux_portal_notificacoes_satisfacao_os`.

create unique index if not exists ux_portal_notificacoes_satisfacao_os
  on pcm.portal_notificacoes (referencia_id)
  where tipo = 'satisfacao';

create or replace function pcm.fn_portal_notificar_evento()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_cliente_id uuid;
  v_titulo text;
  v_mensagem text;
  v_tipo text;
  v_referencia_id uuid;
begin
  if tg_table_name = 'chamados_eventos' then
    if new.tipo = 'criado' then return new; end if;
    select c.cliente_id, c.id into v_cliente_id, v_referencia_id
      from pcm.chamados c where c.id = new.chamado_id;
    v_tipo := 'chamado';
    v_titulo := 'Chamado atualizado';
    v_mensagem := 'Seu chamado recebeu uma atualização: ' || replace(new.tipo, '_', ' ') || '.';
  elsif tg_table_name = 'os_status_eventos' then
    select os.client_id, os.id into v_cliente_id, v_referencia_id
      from pcm.ordens_servico os where os.id = new.ordem_servico_id;
    v_tipo := case when new.status_novo = 'finalizado' then 'satisfacao' else 'os' end;
    v_titulo := case when new.status_novo = 'finalizado' then 'Avalie o atendimento' else 'Ordem de serviço atualizada' end;
    v_mensagem := 'A ordem de serviço mudou para: ' || replace(new.status_novo, '_', ' ') || '.';
  elsif tg_table_name = 'pmoc_records' then
    select p.client_id into v_cliente_id from pcm.pmoc_properties p where p.id = new.property_id;
    v_referencia_id := new.id;
    v_tipo := 'laudo';
    v_titulo := 'Novo laudo disponível';
    v_mensagem := 'Um novo laudo PMOC está disponível na Central de Documentos.';
  end if;

  if v_cliente_id is not null then
    if v_tipo = 'satisfacao' then
      insert into pcm.portal_notificacoes (cliente_id, tipo, titulo, mensagem, referencia_tipo, referencia_id)
      values (v_cliente_id, v_tipo, v_titulo, v_mensagem, tg_table_name, v_referencia_id)
      on conflict (referencia_id) where tipo = 'satisfacao' do nothing;
    else
      insert into pcm.portal_notificacoes (cliente_id, tipo, titulo, mensagem, referencia_tipo, referencia_id)
      values (v_cliente_id, v_tipo, v_titulo, v_mensagem, tg_table_name, v_referencia_id);
    end if;
  end if;
  return new;
end;
$$;
