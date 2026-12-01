-- E00-S34: abre, SÓ na pilha local do caderno, os gates listados em :gates (separados por vírgula).
-- Chamado por subir-caderno-local.sh com a lista de jornadas/<nome>.gates. Liga as colunas booleanas
-- do gate (menos `id` e `portal`). Gate inexistente ou sem coluna booleana é listado e pulado.
\set ON_ERROR_STOP on
select set_config('caderno.gates', :'gates', false);
do $$
declare
  g text; esq text; tab text; sets text; abertos int := 0; pulados text[] := '{}';
begin
  if coalesce(current_setting('app.caderno_permitir_seed', true), '') <> 'sim' then
    raise exception 'abrir-gates.sql só roda via subir-caderno-local.sh';
  end if;
  if exists (select 1 from auth.users where email is null or lower(email) !~ '\.invalid$')
     or exists (select 1 from vault.secrets) then
    raise exception 'trava_anti_producao: este banco não é a pilha local do caderno';
  end if;
  foreach g in array string_to_array(current_setting('caderno.gates'), ',') loop
    esq := split_part(g, '.', 1); tab := split_part(g, '.', 2);
    -- Liga toda coluna booleana do gate (habilitado; ou leitura/escrita nos mediados), menos `id`
    -- e `portal` (publicar ao síndico): nenhuma jornada do caderno publica no portal por aqui.
    select string_agg(format('%I = true', column_name), ', ') into sets
      from information_schema.columns
     where table_schema = esq and table_name = tab and data_type = 'boolean'
       and column_name not in ('id', 'portal');
    if sets is null then pulados := pulados || g; continue; end if;
    execute format('update %I.%I set %s', esq, tab, sets);
    abertos := abertos + 1;
  end loop;
  raise notice 'gates abertos: %, pulados (inexistentes ou sem coluna booleana): %', abertos, pulados;
end $$;
