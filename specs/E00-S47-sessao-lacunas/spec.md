# E00-S47 — Lacunas de sessão: sair e trocar de papel valem na hora; CSP estrita

Origem: avaliação de arquitetura de 06/12/2026 (lacunas S1 e S2). Decisão: ADR-1720 (revisada
após a revisão independente NO-GO de 06/12).

## Critérios de aceite

- **AC-1** Depois de "Sair", o MESMO access token (dentro do `exp`) recebe 401 `sessao_revogada`
  no próximo request; o refresh não renova; o outro dispositivo cai no login na próxima ação.
- **AC-2** Sessão vencida, `session_id` de outro usuário, JWT sem `session_id` ou com
  identificador malformado: 401 `sessao_revogada` (nunca erro 500 de cast).
- **AC-3** Trocar papel, módulos individuais, módulos/ativo do grupo ou o Cliente do síndico, por
  qualquer caminho: o próximo request com o token ANTIGO já é autorizado pelos claims vigentes,
  sem erro (a RLS decide pelo papel novo).
- **AC-4** Compatibilidade: o front da `origin/main` (sem nenhuma mudança) segue funcionando com
  o gate novo — nenhum 401 por troca de papel/módulos; logout em outro dispositivo cai no login.
- **AC-5** As Edge Functions que autorizam por papel/módulo ou repassam o papel a RPCs de serviço
  (24, lista na ADR-1720) usam os claims vigentes antes de qualquer efeito; sessão encerrada vira
  401; sem o gate da 1947 (rollback parcial) elas respondem 503, nunca autorizam pelo papel antigo.
- **AC-6** Uma resposta `sessao_revogada` de outra credencial (conta/sessão anterior na aba) não
  derruba a sessão atual: o encerramento compara e remove presos à credencial original e encerra
  no servidor só a sessão desse token. Nenhum pedido é repetido automaticamente. Outra aba com a
  mesma sessão sai na hora (evento `storage`), sem precisar de ação; login/troca de sessão durante
  o logout remoto não é limpo.
- **AC-7** Build de produção com a CSP do `_headers` gerado: entra sem violação (rota profunda
  também com header), tema antes da primeira pintura, fontes; pdf.js com worker, SheetJS e
  áudio por URL assinada do Storage funcionam; inline, pacote não listado do CDN, outro projeto Supabase e host externo bloqueados.
- **AC-8** Contraprovas: sessão viva sem mudança não é reescrita; `anon` e `service_role` passam.

## Entrega

Dois PRs, dois merges (runbook `revogacao-sessao.md`): **A** (front + migration 1947, compatível
com as Edges atuais) → smoke da 1947 em produção → **B** (`claimsVigentes` nas 24 Edges).

## Fora de escopo

- Tirar o token do `localStorage` (cookie `HttpOnly` + proxy). Ver ADR-1720, item 6.
- Storage, Realtime, URLs assinadas já emitidas (SEC-004).
- Encurtar `jwt_expiry`; restringir `img-src` (falta inventário de mídia de produção).
- Código HTTP do `atendimento-evolution` (502 em vez de 401).

## Provas

| AC | Comando |
|----|---------|
| AC-1/2/3/8 | `supabase test db supabase/tests/E00-S47_gate_sessao_viva_claims.test.sql supabase/tests/E00-S27_*.test.sql` |
| AC-5 | `SSO_TESTE_CLAIMS_LOCAL=1 … deno test … supabase/functions/_shared/auth.claims-vigentes.integration.test.ts` (cabeçalho do arquivo; inclui rollback parcial → 503 e as 3 Edges de preventivas → 403 com o mesmo JWT) |
| AC-6 | `pnpm exec vitest run src/lib/sessao-revogada.test.ts src/app/auth-cache-seguranca.test.tsx src/features/auth` (apps/web) |
| AC-1/3/4/7 | `pnpm exec playwright test -c playwright.sessao-isolado.config.ts` (apps/web; AC-4 com `SESSAO_APP_ANTIGO`) |
| AC-7 | `pnpm exec vitest run src/config/csp.test.ts` (apps/web) |
