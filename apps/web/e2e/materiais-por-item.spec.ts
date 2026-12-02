import { type Browser, type Page, expect, test } from "@playwright/test";

test.skip(
  process.env.VITE_SSO_MATERIAIS_POR_ITEM_ENABLED !== "true",
  "Jornada da massa local do caderno",
);

const portalPorItem = process.env.VITE_SSO_PORTAL_MATERIAIS_POR_ITEM_ENABLED === "true";

async function abrirPortal(browser: Browser, cliente: "a" | "b") {
  const contexto = await browser.newContext({ storageState: { cookies: [], origins: [] } });
  const page = await contexto.newPage();
  await page.goto("/login");
  await page.locator("#email").fill(`caderno-sindico-${cliente}@condominio-${cliente}.invalid`);
  await page.locator("#password").fill("caderno-local-somente");
  await page.getByRole("button", { name: "Entrar" }).click();
  await abrirOrdensPortal(page);
  return { contexto, page };
}

async function abrirOrdensPortal(page: Page) {
  await page
    .getByRole("navigation", { name: "Portal do Cliente" })
    .getByRole("button", { name: "Ordens de serviço", exact: true })
    .click();
}

async function publicarPorItem(listas: ReturnType<Page["getByRole"]>, page: Page) {
  await listas
    .getByText(
      "A situação por item, o total adquirido e o saldo também serão visíveis ao Cliente.",
      { exact: false },
    )
    .waitFor();
  await listas.getByLabel("Revisei cada linha e autorizo sua publicação ao Cliente.").check();
  const resposta = page.waitForResponse((r) =>
    r.url().endsWith("/rpc/sso_portal_publicar_itens_materiais"),
  );
  await listas.getByRole("button", { name: "Publicar versão" }).click();
  expect((await resposta).ok()).toBe(true);
}

async function abrirLista(page: Page, os: string) {
  await page.goto("/");
  await page.getByRole("button", { name: "PCM · Operação" }).first().click();
  await page
    .getByRole("navigation")
    .getByRole("button", { name: "Materiais e Aquisições", exact: true })
    .first()
    .click();
  await page
    .getByLabel("Cliente dos materiais")
    .selectOption("cade0000-0000-4000-8000-00000000c00a");
  const resumo = page.getByText(new RegExp(`^OS ${os} ·`)).first();
  const bloco = resumo.locator(
    "xpath=ancestor::*[.//button[normalize-space()='Abrir materiais da OS']][1]",
  );
  await bloco.getByRole("button", { name: "Abrir materiais da OS" }).click();
  const listas = page.getByRole("region", { name: "Listas de materiais da OS" });
  await listas.getByRole("button", { name: "Organizar linhas" }).click();
  return listas;
}

async function confirmarItens(page: Page, linhas: { descricao: string; quantidade: string }[]) {
  const editor = page.getByRole("region", { name: "Editor de materiais" });
  for (const [indice, linha] of linhas.entries()) {
    await editor.getByLabel(`Descrição da linha ${indice + 1}`).fill(linha.descricao);
    await editor.getByLabel(`Quantidade da linha ${indice + 1}`).fill(linha.quantidade);
  }
  const resposta = page.waitForResponse((r) =>
    r.url().endsWith("/rpc/sso_salvar_linhas_materiais_mediada"),
  );
  await editor.getByRole("button", { name: "Salvar linhas" }).click();
  expect((await resposta).ok()).toBe(true);
  await expect(page.getByText(/Estado: Levantada · Revisão: 2/)).toBeVisible();
  await page.getByRole("button", { name: "Ativar situação por item" }).click();
  return page.getByRole("region", { name: "Situação por item" });
}

test("MAT-01 conserva o rolo e registra a falta somente em pincéis e lixas", async ({
  page,
  browser,
}) => {
  if (portalPorItem) test.setTimeout(90_000);
  const listas = await abrirLista(page, "CH-0003");
  const itens = await confirmarItens(page, [
    { descricao: "pincéis", quantidade: "2" },
    { descricao: "lixas", quantidade: "4" },
    { descricao: "rolo", quantidade: "1" },
  ]);
  await itens.getByRole("button", { name: "Selecionar todos" }).click();
  await itens.getByRole("button", { name: "Registrar situação" }).click();
  await expect(listas.getByText(/Estado: Disponibilidade informada/)).toBeVisible();

  await itens.getByLabel("Operação de materiais").selectOption("excecao");
  await itens.getByRole("checkbox", { name: "pincéis" }).check();
  await itens.getByRole("checkbox", { name: "lixas" }).check();
  await itens.getByLabel("Descrição da exceção").fill("Na conferência faltaram pincéis e lixas.");
  await itens.getByRole("button", { name: "Registrar situação" }).click();
  await expect(listas.getByText(/Estado: Parcial/)).toBeVisible();
  const item = (nome: string) => itens.getByRole("listitem").filter({ hasText: nome });
  await expect(item("pincéis")).toContainText("Conferência em campo: Faltante");
  await expect(item("lixas")).toContainText("Conferência em campo: Faltante");
  await expect(item("rolo")).toContainText("Informação do Cliente: Disponibilidade informada");
  await expect(item("rolo")).not.toContainText("Conferência em campo");
  await expect(listas.getByText(/Itens: pincéis, lixas.*Na conferência faltaram/)).toBeVisible();
  if (!portalPorItem) return;

  await publicarPorItem(listas, page);
  const sindico = await abrirPortal(browser, "a");
  try {
    const pincel = sindico.page.getByRole("listitem").filter({ hasText: "pincéis" });
    await pincel.getByLabel("Disponibilidade de pincéis").selectOption("parcial");
    await pincel.getByRole("button", { name: "Informar disponibilidade" }).click();
    await expect(pincel).toContainText("Informação do Cliente · Parcial");
    await expect(pincel).toContainText("Conferência em campo · Faltante");
    await expect(sindico.page.getByRole("listitem").filter({ hasText: "rolo" })).toContainText(
      "Informação do Cliente · Disponibilidade informada",
    );
  } finally {
    await sindico.contexto.close();
  }
});

test("MAT-02 mostra aquisição de 10 de 11 e saldo de 1", async ({ page, browser }) => {
  if (portalPorItem) test.setTimeout(90_000);
  let listas = await abrirLista(page, "CH-0009");
  let itens = await confirmarItens(page, [{ descricao: 'anéis de vedação 2"', quantidade: "11" }]);
  if (portalPorItem) await publicarPorItem(listas, page);
  const sindico = portalPorItem ? await abrirPortal(browser, "a") : undefined;
  try {
    const linhaPortal = sindico?.page.getByRole("listitem").filter({ hasText: /anéis de vedação/ });
    if (linhaPortal) {
      await linhaPortal.getByRole("button", { name: /Solicitar fornecimento de anéis/ }).click();
      await expect(linhaPortal).toContainText("Fornecimento solicitado · 11");
      listas = await abrirLista(page, "CH-0009");
      itens = listas.getByRole("region", { name: "Situação por item" });
      await expect(itens.getByRole("listitem")).toContainText(
        "Fornecimento solicitado pelo Cliente: 11",
      );
    }

    await itens.getByLabel("Operação de materiais").selectOption("aquisicao");
    await itens.getByRole("checkbox", { name: /anéis de vedação/ }).check();
    await itens.getByLabel("Quantidade adquirida acumulada").fill("10");
    if (portalPorItem) await itens.getByLabel("Observação").fill("Nota interna da aquisição");
    await itens.getByRole("button", { name: "Registrar situação" }).click();
    await expect(listas.getByText(/Estado: Parcial/)).toBeVisible();
    await expect(itens.getByRole("listitem")).toContainText("Adquirida: 10 de 11 · Pendente: 1");
    if (sindico && linhaPortal) {
      await sindico.page.reload();
      await abrirOrdensPortal(sindico.page);
      await expect(linhaPortal).toContainText("Adquirida · 10 · Pendente · 1");
      await expect(sindico.page.getByText("Nota interna da aquisição")).toHaveCount(0);
    }
  } finally {
    await sindico?.contexto.close();
  }
  if (!portalPorItem) return;

  const outroCliente = await abrirPortal(browser, "b");
  try {
    await expect(
      outroCliente.page.getByRole("heading", { name: /Teste.*Cliente B|OS do Cliente B/i }),
    ).toBeVisible();
    await expect(outroCliente.page.getByText(/anéis de vedação/)).toHaveCount(0);
  } finally {
    await outroCliente.contexto.close();
  }
});
