import { type Page, expect, test } from "@playwright/test";

test.skip(
  process.env.VITE_SSO_MATERIAIS_POR_ITEM_ENABLED !== "true",
  "Jornada da massa local do caderno",
);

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

test("MAT-01 conserva o rolo e registra a falta somente em pincéis e lixas", async ({ page }) => {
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
});

test("MAT-02 mostra aquisição de 10 de 11 e saldo de 1", async ({ page }) => {
  const listas = await abrirLista(page, "CH-0009");
  const itens = await confirmarItens(page, [
    { descricao: 'anéis de vedação 2"', quantidade: "11" },
  ]);
  await itens.getByLabel("Operação de materiais").selectOption("aquisicao");
  await itens.getByRole("checkbox", { name: /anéis de vedação/ }).check();
  await itens.getByLabel("Quantidade adquirida acumulada").fill("10");
  await itens.getByRole("button", { name: "Registrar situação" }).click();
  await expect(listas.getByText(/Estado: Parcial/)).toBeVisible();
  await expect(itens.getByRole("listitem")).toContainText("Adquirida: 10 de 11 · Pendente: 1");
});
