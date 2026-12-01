import { expect, test } from "@playwright/test";

// E03-S03. Cobre o que só se prova na tela real: a alíquota vinda do Financeiro (AC-5), o cadastro
// de nível vinculado a um cargo real do PCM (não campo livre — grafia inconsistente em produção),
// e o catálogo de materiais com markup.

test("Tela de Precificação mostra a alíquota vigente vinda do Financeiro", async ({ page }) => {
  await page.goto("/");
  await page.getByText("Comercial", { exact: true }).first().click();
  await page.getByTitle("Precificação", { exact: true }).click();

  await expect(page.getByRole("heading", { name: "Precificação" })).toBeVisible({
    timeout: 15_000,
  });
  await expect(page.getByText("Alíquota vigente:")).toBeVisible({ timeout: 15_000 });
  // A alíquota some se a RPC falhar — este é o smoke real de que fn_aliquota_efetiva_atual
  // respondeu (guarda de permissão + fórmula), não só que a tela renderizou.
  await expect(page.getByText(/Não foi possível carregar/)).toHaveCount(0);
});

test("Cadastra nível de técnico vinculado a um cargo do PCM", async ({ page }) => {
  const nome = `[TESTE E2E] Nível ${Date.now()}`;

  await page.goto("/");
  await page.getByText("Comercial", { exact: true }).first().click();
  await page.getByTitle("Precificação", { exact: true }).click();
  await expect(page.getByRole("heading", { name: "Precificação" })).toBeVisible({
    timeout: 15_000,
  });

  await page.getByPlaceholder("Ex.: Técnico pleno").fill(nome);
  await page.getByPlaceholder("4.400,00").fill("4400,00");
  await page.getByRole("button", { name: "Adicionar nível" }).click();

  await expect(page.getByText(nome)).toBeVisible({ timeout: 15_000 });

  // Sem cargo vinculado ainda: o combobox mostra "sem cargo" selecionado (AC-4, custo estimado)
  // — <option> não conta como "visible" pro Playwright, então o teste é sobre o valor selecionado.
  const linhaDoNivel = page.locator("li", { hasText: nome });
  await expect(linhaDoNivel.getByRole("combobox")).toHaveValue("");

  // AC-4: a grafia do cargo nos funcionários do PCM é inconsistente — a UI oferece os cargos
  // como lista (não campo livre), deduplicada e só de funcionário ativo. E00-S32: os cargos vêm
  // dos funcionários fictícios do `e2e-infra/seed-e2e.sql` (duas grafias variantes, uma delas
  // repetida com espaço sobrando, e um cargo de funcionário inativo).
  await expect(linhaDoNivel.getByRole("option", { name: "Téc. Fictício E2E" })).toHaveCount(1);
  await expect(
    linhaDoNivel.getByRole("option", { name: "Técnico Fictício E2E", exact: true }),
  ).toHaveCount(1);
  await expect(linhaDoNivel.getByRole("option", { name: "Cargo Inativo E2E" })).toHaveCount(0);

  // Vincular o cargo grava: o valor selecionado continua depois de recarregar a lista.
  const gravou = page.waitForResponse(
    (r) => r.request().method() === "PATCH" && r.url().includes("/rest/v1/niveis_tecnico"),
  );
  await linhaDoNivel.getByRole("combobox").selectOption("Técnico Fictício E2E");
  expect((await gravou).ok()).toBe(true);
  await page.reload();
  await page.getByText("Comercial", { exact: true }).first().click();
  await page.getByTitle("Precificação", { exact: true }).click();
  await expect(page.locator("li", { hasText: nome }).getByRole("combobox")).toHaveValue(
    "Técnico Fictício E2E",
    { timeout: 15_000 },
  );
});

test("Cadastra material com markup e ele aparece no catálogo", async ({ page }) => {
  const nome = `[TESTE E2E] Material ${Date.now()}`;

  await page.goto("/");
  await page.getByText("Comercial", { exact: true }).first().click();
  await page.getByTitle("Precificação", { exact: true }).click();
  await expect(page.getByRole("heading", { name: "Precificação" })).toBeVisible({
    timeout: 15_000,
  });

  await page.getByPlaceholder("Ex.: Compressor 1/3 HP").fill(nome);
  await page.getByPlaceholder("un").fill("un");
  await page.getByPlaceholder("120,00").fill("150,00");
  await page.getByRole("button", { name: "Adicionar material" }).click();

  await expect(page.getByText(nome)).toBeVisible({ timeout: 15_000 });
});
