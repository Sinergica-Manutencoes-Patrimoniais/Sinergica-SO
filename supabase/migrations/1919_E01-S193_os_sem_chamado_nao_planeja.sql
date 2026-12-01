-- E01-S193 (fatia S0, invariante I-2 do Backlog): nada vai ao Auvo sem Chamado.
--
-- Uma OS só ENTRA em 'planejamento' (transição real, UPDATE) se tiver Chamado vivo e fora de
-- 'demanda'/'cancelado'. Até aqui só o front barrava (`ehItemPreTriagem`, domain/ordens-servico.ts);
-- a matriz manual (1905, `fn_operacao_alterar_status_lote`) aceita `solicitacao/backlog →
-- planejamento` sem olhar `chamado_id`, e um UPDATE direto via PostgREST também passava.
--
-- Escopo deliberado:
-- * Só UPDATE com transição para 'planejamento'. INSERT direto em 'planejamento' fica fora: é o
--   caminho da preventiva (pcm-preventivas-confirmar, fila própria) e da OS criada a partir de
--   Chamado em Demanda (`sso_criar_os_chamado`, 1861), que já nasce com Chamado.
-- * Linhas que JÁ estão em 'planejamento' não são tocadas (o trigger só olha transição).
--   Medição em produção (01/12/2026, só leitura): 0 OS em 'planejamento' com chamado_id null;
--   0 eventos históricos de entrada em 'planejamento' de OS sem Chamado (pcm.os_status_eventos).
-- * Vale também para OS sem Chamado já importadas do Auvo (CH-/OS- com auvo_task_id): espelha o
--   front, que já recusa o drop de qualquer OS com chamado_id null.
-- * O lote (`fn_operacao_alterar_status_lote`) captura a exceção por OS e devolve
--   sucesso=false com o erro 'os_sem_chamado_nao_planeja' — nada a mudar nele.
--
-- Reversão: drop trigger a_sso_os_sem_chamado_nao_planeja on pcm.ordens_servico;
--           drop function pcm.sso_os_sem_chamado_nao_planeja();

create or replace function pcm.sso_os_sem_chamado_nao_planeja()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_status text;
begin
  if new.status is distinct from 'planejamento' or old.status is not distinct from 'planejamento' then
    return new;
  end if;

  if new.chamado_id is not null then
    -- security definer: a leitura do Chamado não pode depender da RLS de quem move a OS
    -- (um ator sem leitura do Chamado faria a guarda recusar por engano — ou pior, aceitar).
    select c.status into v_status
      from pcm.chamados c
      where c.id = new.chamado_id and c.deleted_at is null
      for share;
  end if;

  if v_status is null or v_status in ('demanda', 'cancelado') then
    raise exception 'os_sem_chamado_nao_planeja'
      using errcode = '23514',
            detail = format('OS %s: Chamado %s (%s). Só OS com Chamado fora de Demanda entra em Planejamento.',
                            new.id, coalesce(new.chamado_id::text, 'ausente'), coalesce(v_status, 'sem Chamado vivo')),
            hint = 'Confirme o Chamado (pré-chamado) ou planeje o Chamado em Demanda antes.';
  end if;

  return new;
end;
$$;

revoke all on function pcm.sso_os_sem_chamado_nao_planeja() from public, anon, authenticated, service_role;

comment on function pcm.sso_os_sem_chamado_nao_planeja() is
  'E01-S193 I-2: recusa (23514 os_sem_chamado_nao_planeja) a transição de OS para planejamento sem Chamado vivo ou com Chamado em demanda/cancelado.';

drop trigger if exists a_sso_os_sem_chamado_nao_planeja on pcm.ordens_servico;
create trigger a_sso_os_sem_chamado_nao_planeja
  before update of status on pcm.ordens_servico
  for each row
  when (new.status = 'planejamento' and old.status is distinct from 'planejamento')
  execute function pcm.sso_os_sem_chamado_nao_planeja();
