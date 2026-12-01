import { expect, test } from "@playwright/test";

test("PCM reorganiza PMOC e Tipos de Tarefa sem grupo Preventivo", async ({ page }) => {
  await page.goto("/");
  await page.getByText("PCM · Operação", { exact: true }).first().click();

  // E00-S32: com as flags de produção o menu é por função (E01-S190). A reorganização da E01-S132
  // continua valendo: PMOC fica no trabalho do dia (TRABALHO › ROTINA) e Tipos de Tarefa na
  // parametrização (ADMINISTRAÇÃO › CATÁLOGOS, antes "CONFIGURAÇÕES"), sem grupo Preventivo.
  const nav = page.getByRole("navigation");
  await expect(nav.getByText("TRABALHO", { exact: true })).toBeVisible({ timeout: 15_000 });
  await expect(nav.getByText("ROTINA", { exact: true })).toBeVisible();
  await expect(nav.getByText("ADMINISTRAÇÃO", { exact: true })).toBeVisible();
  await expect(nav.getByText("CATÁLOGOS", { exact: true })).toBeVisible();
  await expect(nav.getByText("PREVENTIVO", { exact: true })).toHaveCount(0);
  await expect(nav.getByTitle("Cronograma", { exact: true })).toHaveCount(0);
  // E00-S32: a E01-S132 tirou o "Preventivas" morto do grupo Preventivo; a E01-S53 trouxe de
  // volta um "Preventivas" real (planos preventivos), agora como item único da Rotina.
  await expect(nav.getByTitle("Preventivas", { exact: true })).toHaveCount(1);
  await nav.getByTitle("Preventivas", { exact: true }).click();
  await expect(page.getByRole("heading", { name: "Preventivas", exact: true })).toBeVisible({
    timeout: 10_000,
  });

  await nav.getByTitle("Tipos de Tarefa", { exact: true }).click();
  await expect(page.getByRole("heading", { name: "Tipos de Tarefa", exact: true })).toBeVisible({
    timeout: 10_000,
  });

  await nav.getByTitle("PMOC", { exact: true }).click();
  await expect(page.getByRole("heading", { name: "PMOC · Climatização", exact: true })).toBeVisible(
    {
      timeout: 10_000,
    },
  );
});
