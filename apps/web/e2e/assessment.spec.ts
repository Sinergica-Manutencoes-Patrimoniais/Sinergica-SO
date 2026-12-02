import { expect, test } from "@playwright/test";
import { abrirAba360, abrirMenuModulo } from "./helpers/visao-360";

// E01-S90 AC-1/AC-2/AC-4: cria um cliente de teste dedicado, abre um assessment pra ele, confirma
// o estado vazio (AC-1), tenta importar um questionário com ID inexistente (D2/casos de borda —
// não deve quebrar, só não trazer itens) e confirma que o assessment aparece na Visão 360 (AC-4).
test("cria assessment, importa questionário inexistente sem quebrar, aparece na Visão 360", async ({
  page,
}) => {
  const sufixo = Date.now();
  const nomeCliente = `[TESTE E2E] Cliente S90 ${sufixo}`;

  await page.goto("/");
  await page.getByText("PCM · Operação", { exact: true }).first().click();
  await page.getByText("Clientes", { exact: true }).click();
  await page.getByRole("button", { name: "Novo cliente" }).click();
  await page.getByLabel("Nome *").fill(nomeCliente);
  await page.getByRole("button", { name: "Salvar" }).click();
  await expect(page.getByText(nomeCliente, { exact: true }).first()).toBeVisible({
    timeout: 10_000,
  });

  // ── AC-1: novo assessment pro cliente de teste ─────────────────────────────────────────────
  await page.getByText("PCM · Operação", { exact: true }).first().click();
  // E00-S32: com o menu por função (produção) o Assessment deixou de ser item próprio — virou a
  // Inspeção "Diagnóstico Inicial do Cliente" (ADR-1697). O botão em Inspeções abre a mesma tela.
  await abrirMenuModulo(page, "Inspeções");
  await page.getByRole("button", { name: "Diagnóstico Inicial do Cliente" }).click();
  await expect(page.getByRole("heading", { name: "Assessment" })).toBeVisible({ timeout: 15_000 });

  await page.getByRole("button", { name: "Novo assessment" }).click();
  await expect(page.getByRole("heading", { name: "Novo assessment" })).toBeVisible({
    timeout: 10_000,
  });
  await page.getByLabel("Cliente *").selectOption({ label: nomeCliente });
  await page.getByLabel("Motivo *").selectOption({ label: "Início de contrato" });
  await page.getByRole("button", { name: "Criar assessment" }).click();

  await expect(page.getByText(nomeCliente)).toBeVisible({ timeout: 10_000 });
  await expect(
    page.getByText("Nenhum item ainda — importe um questionário do Auvo pra começar."),
  ).toBeVisible({ timeout: 10_000 });

  // ── D2/caso de borda: ID de tarefa Auvo inexistente não quebra — só não traz item ─────────────
  await page.getByRole("button", { name: "Importar questionário Auvo" }).click();
  await page.getByLabel("ID da tarefa Auvo (questionário concluído) *").fill("999999999");
  await page.getByRole("button", { name: "Importar", exact: true }).click();
  // E00-S32: no ambiente local a Edge Function `pcm-auvo-task-checklist` não alcança o Auvo real
  // (nada sai do ambiente local) e responde com problem+json. O caminho coberto é o erro tratado:
  // o motivo da função (não a mensagem genérica do SDK) aparece DENTRO do diálogo, que fica aberto
  // (nada importado), nenhum item entra e a tela não quebra.
  const dialogoImportar = page.getByRole("dialog", { name: "Importar questionário Auvo" });
  await expect(
    dialogoImportar.getByText(
      /Tarefa não encontrada no Auvo|Auvo indisponível ao consultar a tarefa|Não foi possível consultar a tarefa 999999999 no Auvo/,
    ),
  ).toBeVisible({ timeout: 15_000 });
  await expect(dialogoImportar.getByText(/Edge Function returned/)).toHaveCount(0);
  await dialogoImportar.getByRole("button", { name: "Cancelar" }).click();
  await expect(dialogoImportar).toBeHidden();
  await expect(
    page.getByText("Nenhum item ainda — importe um questionário do Auvo pra começar."),
  ).toBeVisible({ timeout: 10_000 });

  // ── AC-4: assessment vigente aparece na Visão 360 do cliente ───────────────────────────────
  await page.getByText("PCM · Operação", { exact: true }).first().click();
  await abrirMenuModulo(page, "Clientes");
  await page
    .getByPlaceholder("Buscar por cliente, cidade, contato, CNPJ ou ID Auvo")
    .fill(nomeCliente);
  await page.getByText(nomeCliente, { exact: true }).first().click();
  await abrirAba360(page, "Assessment");
  await expect(page.getByRole("main").getByText("Início de contrato")).toBeVisible({
    timeout: 10_000,
  });
  await expect(page.getByText(/0 de 0 itens já derivados/)).toBeVisible();
});
