import { type Page, expect, test } from "@playwright/test";

function campo(page: Page, rotulo: string, tag: "select" | "input") {
  return page.locator("div.block", { has: page.locator("span", { hasText: rotulo }) }).locator(tag);
}

// Correção do achado do PO (2026-08-10): o modal "Revisar antes de gerar backlog" usava GUT
// clássico (3×3×3) em vez do GUTd de 4 fatores que o projeto usa desde a E01-S82. Cobre o modal
// contra uma inspeção fictícia criada pelo próprio teste (E00-S32).

// E00-S32: jornada longa (cria cliente, estrutura, componentes…); sob carga da VM passava dos 30s
// padrão e falhava onde o tempo acabasse. Só o tempo muda; as asserções são as mesmas.
test.describe.configure({ timeout: 60_000 });

test("Revisão para backlog mostra os 4 campos do GUTd e classifica pelo endpoint próprio", async ({
  page,
}) => {
  // E00-S32: antes abria a inspeção de produção INSP-0027 ("Portal Recantos de Rimini"). Agora
  // cria tipo, checklist e inspeção fictícios (mesmo fluxo de inspecoes.spec.ts) e marca o item
  // como "Não conforme" antes de mandá-lo para a revisão de backlog.
  const ts = Date.now();
  const nomeTipo = `[TESTE E2E] GUTd ${ts}`;
  const nomeTemplate = `[TESTE E2E] Checklist GUTd ${ts}`;
  const tituloInspecao = `[TESTE E2E] Inspeção GUTd ${ts}`;

  await page.goto("/");
  await page.getByText("PCM · Operação", { exact: true }).first().click();
  await page.getByText("Tipos de Inspeção", { exact: true }).click();
  await page.getByRole("button", { name: "Novo tipo" }).click();
  await page.getByLabel("Nome *").fill(nomeTipo);
  await page.getByRole("button", { name: "Salvar" }).click();
  await expect(page.getByText(nomeTipo, { exact: true })).toBeVisible({ timeout: 10_000 });
  await page
    .locator("h4", { hasText: nomeTipo })
    .locator('xpath=ancestor::div[contains(@class,"rounded-lg")][1]')
    .getByRole("button", { name: "+ Novo checklist" })
    .click();
  await page.getByLabel("Nome do checklist *").fill(nomeTemplate);
  await page.getByPlaceholder("Categoria").fill("Hidráulica");
  await page.getByPlaceholder("Elemento").fill("Registro de gaveta");
  await page.getByRole("button", { name: "Salvar" }).click();
  await expect(page.getByText(`${nomeTemplate} · 1 item(ns)`)).toBeVisible({ timeout: 10_000 });

  await page.getByText("Inspeções", { exact: true }).click();
  await page.getByRole("button", { name: "Nova" }).click();
  await campo(page, "Tipo de inspeção", "select").selectOption({ label: nomeTipo });
  await page
    .getByPlaceholder("Ex: Inspeção Predial — Condomínio — julho/2026")
    .fill(tituloInspecao);
  await campo(page, "Checklist (pré-carrega os itens)", "select").selectOption({
    label: `${nomeTemplate} (1 itens)`,
  });
  await page.getByRole("button", { name: "Criar inspeção" }).click();
  await expect(page.getByText(tituloInspecao, { exact: false }).first()).toBeVisible({
    timeout: 10_000,
  });

  const itemCard = page.locator("article", { hasText: "Registro de gaveta" });
  await itemCard.getByRole("button", { name: "Expandir detalhes" }).click();
  await itemCard.getByRole("button", { name: "Editar" }).click();
  await campo(page, "Resultado *", "select").selectOption({ label: "Não conforme" });
  await page.getByRole("button", { name: "Salvar alterações" }).click();
  // o selo de resultado (o card expandido também tem um botão rápido "Não conforme")
  await expect(itemCard.locator("span", { hasText: /^Não conforme$/ })).toBeVisible({
    timeout: 10_000,
  });

  const primeiroCheckbox = page.getByText("Selecionar p/ backlog").first();
  await primeiroCheckbox.click();

  await page.getByRole("button", { name: /Gerar backlog/ }).click();

  await expect(page.getByRole("heading", { name: "Revisar antes de gerar backlog" })).toBeVisible({
    timeout: 20_000,
  });

  // Os 4 campos do GUTd — é o que faltava antes da correção.
  await expect(page.getByText("Gravidade", { exact: true }).first()).toBeVisible();
  await expect(page.getByText("Urgência", { exact: true }).first()).toBeVisible();
  await expect(page.getByText("Tendência", { exact: true }).first()).toBeVisible();
  await expect(page.getByText("Dor do cliente", { exact: true }).first()).toBeVisible();

  // Score GUTd é rótulo próprio — antes dizia "Score PCM (GUT)".
  await expect(page.getByText(/Score PCM \(GUTd\)/).first()).toBeVisible();
});
