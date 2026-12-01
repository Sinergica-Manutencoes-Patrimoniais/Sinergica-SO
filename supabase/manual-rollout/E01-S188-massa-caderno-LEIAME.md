---
name: "supabase-manual-rollout-e01-s188-massa-caderno-leiame-md"
description: "Documento Sinérgica SO: massa de teste do caderno de regras 12/2026 no Escritório (aplicar, reverter, síndico)"
alwaysApply: false
---

# E01-S188 · Massa de teste do caderno de regras (12/2026)

Prepara, no cliente **Sinérgica - Escritório** de produção, o que os casos V-103, V-104 e V-601 a V-605 do caderno pedem (pergunta P-17):

| Registro | Como nasce | Casos |
|---|---|---|
| OS A `[TESTE CADERNO] OS finalizada de teste (V-103, V-604)` + Chamado | `E01-S188-massa-caderno-aplicar.sql` | V-103, V-604 |
| OS B `[TESTE CADERNO] OS em Validação PCM de teste (V-104, V-605)` + Chamado | `E01-S188-massa-caderno-aplicar.sql` | V-104, V-605, V-602 |
| Conta de síndico de teste ligada ao Escritório | **pela tela, pelo dono** (abaixo) | V-601 a V-605 |

Ids fixos: Chamados `cade2026-1201-4000-8000-0000000000a1/a2`, OS `…b1/b2`.

## O que o script faz (e o que não faz)

- Segue o caminho da tela "Nova OS" (`supabase-ordem-servico-adapter.ts`, `criarOrdemServico`): `fn_proximo_numero_chamado` → Chamado `manual` → evento `criado` → OS `solicitacao` com o número do Chamado → Chamado `convertido_os` → evento `os_gerada`.
- Muda as fases só pelo RPC do Kanban, `pcm.fn_operacao_alterar_status_lote`, uma transição permitida por vez: `solicitacao → planejamento → em_execucao → validacao_pcm [→ finalizado]`.
- Roda **como o ator autenticado**: `role authenticated` e as claims que `config.custom_access_token_hook` dá no login. RLS, gatilhos, a matriz de transição e a exigência de `execucao.validar` para finalizar valem como na tela. Não há insert com privilégio que pule regra.
- **Auvo:** nada sai. `auvo_task_id` fica nulo. `pcm.ordens_servico` e `pcm.chamados` não têm gatilho de fila (conferido no catálogo de produção em 01/12/2026: a fila `pcm.auvo_sync_outbox` só recebe de clientes, equipamentos, tickets, sistemas e cadastros). Tarefa Auvo só nasce pelas Edge Functions `pcm-auvo-create-task` e `pcm-auvo-open-task`, chamadas por botão da tela. O script confere no fim que o outbox não ganhou linha e aborta se ganhou.
- **Portal:** cada evento de status e o `os_gerada` viram notificação do Portal (cerca de 11 por rodada) e, via `pg_net`, **e-mail ao único síndico vinculado** ao Escritório (`portal-notificar-email`). O script aborta se o Escritório já tiver conta de Portal que não seja a declarada em `sso.massa_caderno_sindico_email`.
- Tudo numa transação. Qualquer guarda que falhe desfaz tudo. Os números CH-XXXX sorteados numa rodada abortada ficam consumidos (sequência não volta).

## Ordem de execução

1. **Pré-checagem** (somente leitura; não mostra dado pessoal):
   ```sql
   select count(*) as contas_portal_escritorio
     from config.usuario_cliente uc join pcm.clientes c on c.id = uc.cliente_id
    where c.nome = 'Sinérgica - Escritório' and c.deleted_at is null;
   ```
   - `0`: siga.
   - `1`: o Escritório já tem acesso ao Portal (o vínculo é **1 por cliente**, `usuario_cliente_cliente_id_key`). Não dá para criar outro. Decisão do dono: usar essa conta (se for de teste) ou desvinculá-la. Sem isso, V-601 a V-605 ficam sem teste.
2. **Aplicar a massa** antes de criar o síndico, para não sair e-mail nenhum: em `E01-S188-massa-caderno-aplicar.sql`, preencha `sso.massa_caderno_ator_email` (superadmin, ou usuário com `pcm:escrita`, **com concessão ativa de `execucao.validar` no Escritório**), troque `sso.massa_caderno_autorizada` para `sim` e rode o arquivo inteiro como `postgres` (SQL Editor ou psql). O `SELECT` final é o log. Deve mostrar OS A `finalizado`, OS B `validacao_pcm` e os dois Chamados `convertido_os`, todos sem `auvo_task_id`.
3. **Criar a conta de síndico** (dono, na tela; um agente não digita senha em produção):
   - Caminho: **PCM → Clientes → Sinérgica - Escritório → Visão 360 → "Criar acesso ao portal"** (só superadmin ou supervisor). Informar nome, e-mail e senha inicial.
   - Por trás: Edge Function `config-gerenciar-usuario`, que cria o usuário Auth com e-mail já confirmado (não manda convite), o perfil `cliente-sindico` e o vínculo em `config.usuario_cliente`. Se algo falha no meio, ela apaga o usuário Auth.
   - **Não use Configurações → Usuários:** a opção "Cliente-síndico" dali não envia o Cliente e a função recusa com 422 (ver Achados).
   - **Do dono preciso de:** o e-mail do síndico de teste (sugestão, pela regra de contas de teste: `sindico-teste-caderno@sinergica.invalid`; a conta entra normalmente, os e-mails do Portal só não chegam) e o nome a exibir. A senha inicial o dono escolhe e digita, e entrega ao testador.
4. **Rodada do caderno.** V-104 move a OS B para Finalizado; tudo bem rodar o `aplicar` de novo depois, ele só relata o estado.
5. **Ao fim da rodada:**
   - `E01-S188-massa-caderno-reverter.sql`: mesmos parâmetros (basta `pcm:escrita`). Faz soft delete das 2 OS e dos 2 Chamados e apaga as notificações do Portal geradas por eles. **Não** desfaz histórico (`os_status_eventos`, `chamados_eventos`, `audit.*`), números CH consumidos, a avaliação do V-604 nem o Chamado aberto no V-603.
   - **Dono: apagar a conta de síndico de teste** (Supabase Dashboard → Authentication → Users; o vínculo cai em cascata). É obrigatório: o Portal não filtra registro apagado (ver Achados), então enquanto a conta existir ela continua vendo a massa revertida.

## Ensaio local (sem produção)

`supabase/manual-tests/E01-S188_massa_caderno_ensaio.sh <container>` contra um banco local recém-zerado com todas as migrations (`supabase db reset`, CLI 2.114.0 como no CI). Fixture fictícia em `E01-S188_massa_caderno_fixture.sql`. O esquema local foi comparado com o de produção por impressão digital do catálogo (funções, policies, gatilhos, colunas, constraints de 12 schemas): igual, salvo `config.integracoes.prompt_criterio` e `public.rls_auto_enable()`, que só existem em produção e não tocam este fluxo.

## Achados fora do escopo (reportados, não corrigidos aqui)

1. **Portal mostra OS e Chamados apagados.** `area-cliente/infrastructure/supabase-portal-adapter.ts:87-95` não filtra `deleted_at`, e a policy `ordens_servico_select` do síndico também não. Vale para todo registro com soft delete do cliente, não só a massa.
2. **Configurações → Usuários oferece "Cliente-síndico" mas não pede o Cliente.** `UsuariosPage.tsx` nunca envia `clienteId`; `config-gerenciar-usuario` exige e responde 422 "Input inválido".
3. **Notificação "Avalie o atendimento" nunca é gerada.** `pcm.fn_portal_notificar_evento` (0143) testa `status_novo = 'concluida'`, status que não existe (o canônico é `finalizado`); mesmo defeito que a 1914 corrigiu na policy. O formulário de avaliação aparece mesmo assim (vem da lista de OS), mas a notificação sai como "Ordem de serviço atualizada".
4. **Drift de esquema em produção:** coluna `config.integracoes.prompt_criterio` sem migration no repositório.
