-- E00-S46 F3 — consultas de consistência (SÓ LEITURA) para a revisão adversarial.
-- Rodar com `begin transaction read only; ... 
-- Consultas da revisão adversarial do #209, com o resultado em produção (02/12/2026, só leitura).
-- (a)–(e): 0. (f): f1=0, f2=0, f3=4 — itens de inspeção sob inspeção apagada; o síndico deixa de
-- vê-los (coerente com a 1917) e o Portal já esconde a inspeção apagada. (c), (d) e (e) viram
-- WITH CHECK nas referências na F4.
-- (a) resultado em produção 02/12: 0
select 'a', count(*) from pcm.pcm_equipment pe join pcm.pmoc_equipment e on e.id=pe.pmoc_equipment_id where e.property_id<>pe.property_id;
-- (b) 0
select 'b', count(*) from pcm.pmoc_nonconformity_log n left join pcm.pmoc_contracts c on c.id=n.contract_id left join pcm.pmoc_equipment e on e.id=n.equipment_id left join pcm.pmoc_records r on r.id=n.record_id where (c.property_id is not null and e.property_id is not null and c.property_id<>e.property_id) or (c.property_id is not null and r.property_id is not null and c.property_id<>r.property_id);
-- (c) 0
select 'c', count(*) from pcm.pmoc_records r join pcm.pmoc_schedules s on s.id=r.schedule_id where s.contract_id<>r.contract_id;
-- (d) 0
select 'd', count(*) from pcm.locais l join pcm.locais p on p.id=l.parent_id where p.area_id<>l.area_id;
-- (e) 0
select 'e', count(*) from pcm.locais l join pcm.areas a on a.id=l.area_id join pcm.local_tipos t on t.id=l.tipo_id where t.cliente_id is not null and t.cliente_id<>a.cliente_id;
-- (f) f1=0, f2=0, f3=4
select 'f1', count(*) from pcm.pmoc_records r join pcm.pmoc_contracts c on c.id=r.contract_id where c.deleted_at is not null
union all select 'f2', count(*) from pcm.pmoc_schedules s join pcm.pmoc_contracts c on c.id=s.contract_id where c.deleted_at is not null
union all select 'f3', count(*) from pcm.inspecao_itens it join pcm.inspecoes i on i.id=it.inspecao_id where i.deleted_at is not null;
rollback;`. Cada linha conta registros cujo Cliente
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
