---
name: tasks
description: Decomposição e gates de E00-S46 (F0+F1). Puxe ao implementar.
alwaysApply: false
---

# Tasks — E00-S46 · Escopo por Cliente (F0 + F1)

| # | Task | AC | Gate (comando) | Status |
|---|------|----|----------------|--------|
| 1 | ADR-1713 (inventário, regra, fatias) aprovado | — | revisão do coordenador + decisões do dono | done |
| 2 | Migration 1932 fundação + `cliente.acessar` no front | AC-1, AC-2, AC-3, AC-7 | pgTAP `E00-S46_escopo_cliente_fundacao` | done |
| 3 | Migration 1933 restritivas de Cliente/Chamado/OS | AC-4, AC-5, AC-6 | pgTAP `E00-S46_escopo_cliente_chamado_os` | done |
| 4 | Lint de catálogo com baseline F2–F5 | AC-8 | pgTAP `E00-S46_escopo_cliente_lint` | done |
| 5 | Jornada `escopo-cliente` na pilha do caderno + e2e | AC-9 | `node e2e/e00-s46-escopo-cliente/jornada.mjs` | done (02/12) — 15/15, evidências em `apps/web/e2e/e00-s46-escopo-cliente/evidencias/` |
| 6 | Revisão adversarial independente antes do merge | — | pedida pelo coordenador | pendente |
| 7 | F2 — migration 1937: restritivas de Preventiva/Agenda, guarda estrita, `sso_estados_legadas_inertes` e `sso_listar_excecoes_materiais_os` com guarda, lint de RPC sem `sso_escopo_cliente_global` sozinho | AC-4 (estendido), AC-8 | pgTAP `E00-S46_escopo_cliente_preventiva` (32) + lint | done |
| 8 | F3 — migration 1938: restritivas de ativos, estrutura, inspeções, SPDA e PMOC (20 tabelas) + consultas de consistência | AC-4 (estendido), AC-8 | pgTAP `E00-S46_escopo_cliente_estrutura` (81) + lint | done |
| 9 | F4 — migration 1940: relatórios, Portal interno, orçamentos e decisões, RPCs de custo/rentabilidade/anexos, WITH CHECK (c)(d)(e) da revisão da F3 | AC-4 (estendido), AC-8 | pgTAP `E00-S46_escopo_cliente_relatorios_portal` (34) + lint | done |
| 10 | F5 — migration 1941: Comercial e Financeiro (18 tabelas, 11 RPCs, helpers `sso_linha_no_escopo` e `sso_linha_do_cliente`), baseline do lint zerada e lint de RPC ampliado | AC-4 (estendido), AC-8 | pgTAP `E00-S46_escopo_cliente_comercial_financeiro` (92) + lint ampliado | done |
| 11 | F6 — migration 1942 + `_shared/escopo-cliente.ts`: guarda nas 8 Edge Functions com service_role que tocam dado de Cliente, personificação não é sistema, check de inventário na CI | AC-4 (estendido), AC-8 | pgTAP `E00-S46_escopo_cliente_edge` (34), Deno `_shared/escopo-cliente.test.ts`, `node scripts/check-escopo-edge.mjs` | done |
| 12 | Revisão do #215 + nits do #214 — migration 1943: oráculo 403/404 fechado, check-escopo-edge seguindo imports e exaustivo, fn_vincular_oportunidade sem oráculo | AC-8 | pgTAP edge (36) e F5 (96), Deno helper, `node --test scripts/check-escopo-edge.test.mjs` (9) | done |
