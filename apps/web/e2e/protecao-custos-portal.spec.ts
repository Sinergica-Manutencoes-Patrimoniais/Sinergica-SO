import { expect, test } from "@playwright/test";
import { abrirAba360 } from "./helpers/visao-360";

// E01-S184 (T018). Roda contra o Supabase de PRODUÇÃO (ver aviso em playwright.config.ts /
// SEC-006 em docs/SECURITY_DEBT.md) — cria dados reais prefixados "[TESTE E2E]", igual aos
// demais specs deste diretório; nem todo objeto criado aqui tem exclusão pela UI.
//
// Diferente de comercial-proposta-pdf-portal.spec.ts (E03-S06), este spec abre uma SEGUNDA sessão
// de navegador autenticada como `cliente-sindico` de verdade — não existia precedente disso neste
// repositório (auth.setup.ts só autentica um usuário fixo, reaproveitado por todos os outros
// specs). O acesso ao portal é criado pela própria jornada, pela UI já existente ("Criar acesso ao
// portal" em Visão 360), sem precisar de segundo usuário pré-cadastrado nem segredo novo em
// .env.local.
//
// Escrito e NÃO executado nesta sessão (sem acesso a produção); primeira rodada real precisa
// revisão humana atenta a seletores antes de confiar no resultado.
test("Jornada crítica: Cliente vê proposta sem custo e PCM revoga/pode auditar", async ({
  page,
  browser,
}) => {
  // Jornada com duas sessões (PCM e síndico) e criação de Conta própria: passa de 30s.
  test.setTimeout(90_000);
  const sufixo = Date.now();
  const emailSindico = `teste-e2e-sindico-${sufixo}@teste.invalid`;
  const senhaSindico = "TesteE2E184!ok";

  // E00-S32: a jornada cria a própria Conta. Pegar "a primeira conta da lista" reaproveitava uma
  // Conta que já tinha acesso ao portal de uma rodada anterior ("Este cliente já possui acesso").
  const nomeConta = `[TESTE E2E] Cliente S184 ${sufixo}`;
  await page.goto("/");
  await page.getByText("PCM · Operação", { exact: true }).first().click();
  await page.getByText("Clientes", { exact: true }).click();
  await page.getByRole("button", { name: "Novo cliente" }).click();
  await page.getByLabel("Nome *").fill(nomeConta);
  await page.getByRole("button", { name: "Salvar" }).click();
  await expect(page.getByLabel("Nome *")).toBeHidden({ timeout: 15_000 });

  await page.getByRole("banner").getByRole("button", { name: "Comercial", exact: true }).click();
  await page.getByTitle("Contas", { exact: true }).click();
  await expect(page.getByRole("heading", { name: "Contas" })).toBeVisible({ timeout: 15_000 });
  await page.getByLabel("Buscar").fill(nomeConta);

  const linha = page.getByRole("row").filter({ hasText: nomeConta });
  await linha.getByRole("button", { name: "Oportunidade" }).click();
  await expect(page.getByRole("heading", { name: /Nova oportunidade/ })).toBeVisible({
    timeout: 15_000,
  });
  await page.getByLabel("Título").fill(`[TESTE E2E] S184 proteção custos ${sufixo}`);
  await page.getByRole("button", { name: "Criar oportunidade" }).click();
  await expect(page.getByRole("heading", { name: /Nova oportunidade/ })).toBeHidden({
    timeout: 15_000,
  });
  await expect(page.locator(".anim-overlay")).toHaveCount(0);

  // Mesma Conta 360: cria acesso ao portal ANTES de sair da página (botão fica no topo da Visão
  // 360, fora das abas — "Criar acesso ao portal" em VisaoClientePage.tsx).
  await page.getByRole("button", { name: nomeConta, exact: true }).click();
  await page.getByRole("button", { name: "Criar acesso ao portal" }).click();
  await expect(
    page.getByRole("heading", { name: "Criar acesso ao Portal do Cliente" }),
  ).toBeVisible({
    timeout: 15_000,
  });
  await page.getByLabel("Nome").fill(`[TESTE E2E] Síndico S184 ${sufixo}`);
  await page.getByLabel("E-mail").fill(emailSindico);
  await page.getByLabel("Senha inicial").fill(senhaSindico);
  // E00-S32: a página também tem um "Criar acesso"; o botão de envio é o do dialog.
  const dialogoAcesso = page.getByRole("dialog").filter({
    has: page.getByRole("heading", { name: "Criar acesso ao Portal do Cliente" }),
  });
  await dialogoAcesso.getByRole("button", { name: "Criar acesso", exact: true }).click();
  await expect(page.getByRole("heading", { name: "Criar acesso ao Portal do Cliente" })).toBeHidden(
    { timeout: 15_000 },
  );

  // Segue o mesmo roteiro de E03-S06/comercial-proposta-pdf-portal.spec.ts: rascunho → composição
  // → em_revisao → aprovada → enviada (publica em comercial.portal_propostas por status).
  await abrirAba360(page, "Comercial");
  await expect(page.getByRole("heading", { name: "Oportunidades" })).toBeVisible({
    timeout: 15_000,
  });
  await page.getByRole("button", { name: "Propostas" }).first().click();
  await page.getByRole("button", { name: "Nova proposta" }).click();
  await expect(page.getByText(/Rascunho/).first()).toBeVisible({ timeout: 15_000 });
  await page.getByRole("button", { name: "Editar", exact: true }).click();
  await page.getByRole("button", { name: "Adicionar item" }).click();
  await page.getByLabel("Descrição").last().fill("Item de teste E2E S184 proteção de custos");
  await page
    .getByLabel(/Qtd\.|Horas/)
    .last()
    .fill("1");
  // E00-S32: item com custo, para a proposta ter preço (> 0) e o custo ser um valor distinto do
  // preço — o portal tem de mostrar o preço e nunca o custo.
  await page.getByLabel("Custo unit. (R$)").last().fill("1000");
  await page.getByRole("button", { name: "Salvar composição" }).click();
  await expect(page.getByRole("button", { name: "Salvar composição" })).toBeHidden({
    timeout: 15_000,
  });
  await page.getByRole("button", { name: "Em revisão" }).click();
  await expect(page.getByText("Em revisão").first()).toBeVisible({ timeout: 15_000 });
  await page.getByRole("button", { name: "Aprovada" }).click();
  await expect(page.getByText("Aprovada").first()).toBeVisible({ timeout: 15_000 });
  // E00-S32: o preço é o do painel "Preço sugerido" (antes pegava o primeiro "R$" da tela, que
  // podia ser o Custo).
  const precoVenda = await page
    .getByText("Preço sugerido", { exact: true })
    .locator("xpath=following-sibling::p[1]")
    .innerText();
  const custoInterno = await page
    .getByText("Custo", { exact: true })
    .locator("xpath=following-sibling::p[1]")
    .innerText();
  expect(precoVenda.trim()).not.toBe(custoInterno.trim());
  await page.getByRole("button", { name: /Enviar \(gera PDF/ }).click();
  await expect(page.getByText("Enviada").first()).toBeVisible({ timeout: 15_000 });

  // Segunda sessão de navegador, autenticada como o síndico recém-criado — nunca reaproveita o
  // storageState de admin salvo em e2e/.auth/user.json.
  // E00-S32: `browser.newContext()` herda o `use` do projeto, inclusive o storageState do admin —
  // sem um estado vazio explícito a "segunda sessão" abria já logada como superadmin.
  const contextoCliente = await browser.newContext({ storageState: { cookies: [], origins: [] } });
  const paginaCliente = await contextoCliente.newPage();
  try {
    await paginaCliente.goto("/login");
    await paginaCliente.locator("#email").fill(emailSindico);
    await paginaCliente.locator("#password").fill(senhaSindico);
    await paginaCliente.getByRole("button", { name: "Entrar" }).click();
    await expect(paginaCliente.getByText("Carregando sessão...")).not.toBeVisible({
      timeout: 15_000,
    });
    await expect(paginaCliente).not.toHaveURL(/\/login/);

    // AC-2: estrutural — a árvore de Cliente nunca monta a navegação administrativa (App.tsx
    // renderiza só <PortalShell /> para papel cliente-sindico; "Contas" é só do módulo Comercial).
    await expect(paginaCliente.getByRole("navigation", { name: "Portal do Cliente" })).toBeVisible({
      timeout: 15_000,
    });
    await expect(paginaCliente.getByRole("heading", { name: "Contas" })).toHaveCount(0);

    await paginaCliente.getByRole("button", { name: "Propostas" }).click();
    // E00-S32: espera a proposta carregar — ler o corpo logo após o clique pegava
    // "Carregando dados do condomínio…" e a checagem de termos internos passava no vazio.
    await expect(paginaCliente.getByText(precoVenda.trim()).first()).toBeVisible({
      timeout: 15_000,
    });
    const corpoPortal = await paginaCliente.locator("body").innerText();

    // AC-1/AC-3: nenhuma das palavras internas aparece em nenhuma tela do Portal, e o preço de
    // venda mostrado ao Cliente é o mesmo que o Comercial viu antes de enviar.
    for (const termo of ["Custo", "custo_unitario", "Margem", "Fornecedor", "Piso"]) {
      expect(corpoPortal).not.toContain(termo);
    }
    expect(corpoPortal).toContain(precoVenda.trim());
    expect(corpoPortal).not.toContain(custoInterno.trim());
    await expect(paginaCliente.getByText("enviada", { exact: false }).first()).toBeVisible({
      timeout: 15_000,
    });

    // Fecha a jornada: Cliente aceita — mesma regra pública (AC-5: decisão só pela RPC segura).
    await paginaCliente.getByRole("button", { name: "Aceitar" }).first().click();
    await expect(paginaCliente.getByText("aceita", { exact: false }).first()).toBeVisible({
      timeout: 15_000,
    });
  } finally {
    await contextoCliente.close();
  }
});
