# Feature Specification: Escopo por Cliente em todo o sistema

**Story:** E00-S46 · **Owner:** Claude (worker Orca) · **Created:** 2026-12-01
**Feature Branch:** `feat/E00-S46-escopo-cliente`
**Status:** F0 + F1 implementadas. **Tier arquitetural** (RLS com dado em produção) — ADR-1713.

**Input:** decisão do dono (01/12/2026, P-12) e caso ADM-01 do caderno do Fabrício: o Gestor, sem
concessão no Cliente B, viu o B nas listas e criou o CH-0020 nele.

## Regra

Um usuário interno só vê e só cria/age em Cliente, Chamado, OS, listas e telas de Clientes em que tem
concessão. Escopo global: só `superadmin`. Detalhe e plano em fatias: `docs/adr/1713-escopo-por-cliente-em-todo-o-sistema.md`.

## Acceptance Criteria (F0 + F1)

- **AC-1** Com o gate ligado, usuário interno tem o Cliente C no escopo se e só se: papel em
  `papeis_globais` (padrão superadmin), ou concessão ativa com `cliente_id` nulo, ou concessão ativa
  em C (individual ou por perfil ativo, qualquer ação). Revogar concessão, desativar perfil/vínculo
  ou usuário tira o escopo no request seguinte, com o mesmo JWT. JWT com papel diferente do banco não
  tem escopo. Síndico: o Cliente do vínculo.
- **AC-2** Ação `cliente.acessar` (só leitura) existe, conta para o escopo e não autoriza ação mediada.
- **AC-3** Gate desligado (padrão): nada muda para ninguém.
- **AC-4** Gestor sem concessão no B não lista o B, não lê Chamado/OS/eventos/notas/interações/
  requisições/tickets/responsáveis do B, não cria Chamado nem OS no B e não move linha do A para o B
  (42501). No A, tudo segue como antes.
- **AC-5** Só quem tem escopo global cria Cliente novo.
- **AC-6** Linha sem Cliente (`cliente_id` nulo) segue só a regra de módulo.
- **AC-7** Relatório de impacto (só superadmin) mostra, por usuário interno ativo, quantos Clientes
  perderia se o gate ligasse.
- **AC-8** Lint de catálogo quebra a CI quando tabela/RPC nova com dado de Cliente não aplica o escopo;
  baseline das fatias F2–F5 só encolhe.
- **AC-9** E2E na pilha do caderno (jornada `escopo-cliente`): Gestor não vê o B na lista de Clientes
  nem em "Novo Chamado" e a API recusa criar Chamado no B; Administrador vê o B.

## Fora de escopo

Atendimento (decisão do dono: o Zé fala com todos os Clientes). F2–F6 e a ativação em produção (F8)
vêm em PRs próprios.
