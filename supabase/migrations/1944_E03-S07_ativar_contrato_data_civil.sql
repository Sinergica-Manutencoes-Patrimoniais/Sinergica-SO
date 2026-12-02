-- A vigência é uma data civil brasileira. A RPC e sua validação de CURRENT_DATE
-- usam o dia de São Paulo mesmo quando o PostgREST abre a sessão em UTC.
alter function comercial.fn_ativar_contrato(uuid) set timezone to 'America/Sao_Paulo';
