-- E00-S46 F3 — consultas de consistência (SÓ LEITURA) para a revisão adversarial.
-- Rodar com `begin transaction read only; ... rollback;`. Cada linha conta registros cujo Cliente
-- diverge do pai; o esperado é 0 em todas. Divergência existente ficaria invisível para quem só tem
-- escopo no Cliente do filho (leitura) ou travaria a próxima edição (WITH CHECK).
begin transaction read only;
select 'sistemas.area_id' relacao, count(*) from pcm.sistemas s join pcm.areas a on a.id = s.area_id where a.cliente_id <> s.cliente_id
union all select 'sistemas.local_id', count(*) from pcm.sistemas s join pcm.locais l on l.id = s.local_id join pcm.areas a on a.id = l.area_id where a.cliente_id <> s.cliente_id
union all select 'equipamentos.area_id', count(*) from pcm.equipamentos e join pcm.areas a on a.id = e.area_id where a.cliente_id is distinct from e.client_id
union all select 'equipamentos.local_id', count(*) from pcm.equipamentos e join pcm.locais l on l.id = e.local_id join pcm.areas a on a.id = l.area_id where a.cliente_id is distinct from e.client_id
union all select 'inspecao_itens.inspecao_id', count(*) from pcm.inspecao_itens it join pcm.inspecoes i on i.id = it.inspecao_id where i.client_id <> it.client_id
union all select 'sistema_itens (sistema x item)', count(*) from pcm.sistema_itens si join pcm.sistemas s on s.id = si.sistema_id join pcm.equipamentos e on e.id = si.item_id where e.client_id is distinct from s.cliente_id
union all select 'pmoc (contrato x imóvel) em records', count(*) from pcm.pmoc_records r join pcm.pmoc_contracts c on c.id = r.contract_id where c.property_id <> r.property_id
union all select 'pmoc (contrato x imóvel) em schedules', count(*) from pcm.pmoc_schedules r join pcm.pmoc_contracts c on c.id = r.contract_id where c.property_id <> r.property_id
union all select 'pmoc (contrato x imóvel) em microbio', count(*) from pcm.pmoc_microbio_analysis r join pcm.pmoc_contracts c on c.id = r.contract_id where c.property_id <> r.property_id
union all select 'equipamentos sem cliente com área', count(*) from pcm.equipamentos e where e.client_id is null and (e.area_id is not null or e.local_id is not null);
rollback;
