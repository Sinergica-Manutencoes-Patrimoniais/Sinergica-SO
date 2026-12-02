-- E00-S46 F5 — consultas de consistência (SÓ LEITURA) para a revisão adversarial.
-- Parte 1: divergência de Cliente entre a linha e a referência (esperado 0). As referências da F5 são
-- conferidas na escrita (WITH CHECK); divergência existente não some da leitura, mas trava a edição.
-- Parte 2: linhas SEM Cliente, que seguem só na regra de módulo (informativo, para dimensionar).
begin transaction read only;
select 'comercial.contratos x proposta (oportunidade)' relacao, count(*) from comercial.contratos c join comercial.propostas p on p.id = c.proposta_id join comercial.oportunidades o on o.id = p.oportunidade_id where o.cliente_id <> c.cliente_id
union all select 'comercial.contratos x proposta (assessment)', count(*) from comercial.contratos c join comercial.propostas p on p.id = c.proposta_id join pcm.inspecoes i on i.id = p.assessment_id where i.client_id <> c.cliente_id
union all select 'proposta_decisoes x proposta (oportunidade)', count(*) from comercial.proposta_decisoes d join comercial.propostas p on p.id = d.proposta_id join comercial.oportunidades o on o.id = p.oportunidade_id where o.cliente_id <> d.cliente_id
union all select 'propostas: oportunidade x assessment', count(*) from comercial.propostas p join comercial.oportunidades o on o.id = p.oportunidade_id join pcm.inspecoes i on i.id = p.assessment_id where o.cliente_id <> i.client_id
union all select 'financeiro.contratos x contrato comercial', count(*) from financeiro.contratos f join comercial.contratos c on c.id = f.comercial_contrato_id where c.cliente_id <> f.cliente_id
union all select 'lancamentos x contrato financeiro', count(*) from financeiro.lancamentos l join financeiro.contratos f on f.id = l.contrato_id where l.cliente_id is distinct from f.cliente_id
union all select 'lancamentos x OS', count(*) from financeiro.lancamentos l join pcm.ordens_servico o on o.id = l.os_id where l.cliente_id is distinct from o.client_id
union all select 'transferencias: saida x entrada (Cliente)', count(*) from financeiro.transferencias t join financeiro.lancamentos s on s.id = t.lancamento_saida_id join financeiro.lancamentos e on e.id = t.lancamento_entrada_id where s.cliente_id is not null and e.cliente_id is not null and s.cliente_id <> e.cliente_id
-- sugeridas na revisão adversarial do #214
union all select 'contratos: comercial x financeiro (vínculo)', count(*) from comercial.contratos c join financeiro.contratos f on f.id = c.financeiro_contrato_id where f.cliente_id <> c.cliente_id
-- Parte 2 (informativo)
union all select 'INFO lancamentos sem Cliente', count(*) from financeiro.lancamentos where cliente_id is null
union all select 'INFO lancamentos sem Cliente ligados a OS ou contrato', count(*) from financeiro.lancamentos where cliente_id is null and (os_id is not null or contrato_id is not null)
union all select 'INFO propostas sem oportunidade e sem assessment', count(*) from comercial.propostas where oportunidade_id is null and assessment_id is null
union all select 'INFO regras de classificação gerais (sem Cliente)', count(*) from financeiro.regras_classificacao where cliente_id is null
union all select 'INFO extrato sem lançamento', count(*) from financeiro.extrato_transacoes where lancamento_id is null
union all select 'INFO eventos de cobrança sem cobrança', count(*) from financeiro.cobrancas_eventos where cobranca_id is null
union all select 'INFO comprovantes (lançamentos com comprovante)', count(*) from financeiro.lancamentos where nullif(btrim(comprovante_path), '') is not null
union all select 'INFO comprovantes de lançamento sem Cliente', count(*) from financeiro.lancamentos where nullif(btrim(comprovante_path), '') is not null and cliente_id is null
union all select 'INFO entradas de marketing ligadas a oportunidade', count(*) from marketing.entradas_anuncio where oportunidade_id is not null;
rollback;
