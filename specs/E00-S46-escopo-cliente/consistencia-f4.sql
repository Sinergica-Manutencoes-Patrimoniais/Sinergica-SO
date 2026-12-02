-- E00-S46 F4 — consultas de consistência (SÓ LEITURA) para a revisão adversarial.
-- Cada linha conta registros cujo Cliente diverge do pai; o esperado é 0. A coerência da F4 está só
-- no WITH CHECK: divergência existente não some da leitura, mas trava a próxima edição.
begin transaction read only;
select 'orcamento_decisoes x orcamento' relacao, count(*) from pcm.orcamento_decisoes d join pcm.orcamentos_servico o on o.id = d.orcamento_id where o.cliente_id <> d.cliente_id
union all select 'orcamentos_servico x requisicao', count(*) from pcm.orcamentos_servico o join pcm.requisicoes_servico q on q.id = o.requisicao_id where q.cliente_id <> o.cliente_id
union all select 'orcamentos_servico x OS', count(*) from pcm.orcamentos_servico o join pcm.ordens_servico s on s.id = o.ordem_servico_id where s.client_id <> o.cliente_id
union all select 'portal_satisfacao x OS', count(*) from pcm.portal_satisfacao p join pcm.ordens_servico s on s.id = p.ordem_servico_id where s.client_id <> p.cliente_id
union all select 'anexos publicados x OS', count(*) from pcm.sso_portal_anexos_publicacoes p join pcm.ordens_servico s on s.id = p.ordem_servico_id where s.client_id <> p.cliente_id
-- referências da revisão da F3, agora no WITH CHECK
union all select '(c) pmoc_records x agenda (contrato)', count(*) from pcm.pmoc_records r join pcm.pmoc_schedules s on s.id = r.schedule_id where s.contract_id <> r.contract_id
union all select '(d) locais x local pai (área)', count(*) from pcm.locais l join pcm.locais p on p.id = l.parent_id where p.area_id <> l.area_id
union all select '(e) locais x tipo (Cliente da área)', count(*) from pcm.locais l join pcm.areas a on a.id = l.area_id join pcm.local_tipos t on t.id = l.tipo_id where t.cliente_id <> a.cliente_id
-- sugeridas na revisão adversarial do #212
union all select 'pmoc_schedules x registro (contrato)', count(*) from pcm.pmoc_schedules s join pcm.pmoc_records r on r.id = s.record_id where r.contract_id <> s.contract_id
union all select 'orcamento x requisicao x OS (Chamado)', count(*) from pcm.orcamentos_servico o join pcm.requisicoes_servico q on q.id = o.requisicao_id join pcm.ordens_servico s on s.id = o.ordem_servico_id where q.chamado_id is not null and s.chamado_id is not null and q.chamado_id <> s.chamado_id
union all select 'locais x tipo apagado', count(*) from pcm.locais l join pcm.local_tipos t on t.id = l.tipo_id where l.deleted_at is null and t.deleted_at is not null;
-- Resultado em produção (02/12/2026, só leitura): 0 em todas as consultas deste arquivo.
rollback;
