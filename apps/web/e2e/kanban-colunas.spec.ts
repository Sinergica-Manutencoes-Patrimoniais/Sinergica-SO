import { type Page, expect, test } from "@playwright/test";

// E01-S84 AC-2/AC-1: oculta uma coluna do Kanban de OS, confirma que ela some (o chip "Colunas
// ocultas" aparece com o botão de reexibir) e que a preferência sobrevive a um reload da página
// (persistida por usuário). Termina reexibindo a coluna, pra não deixar a preferência do usuário
// de teste num estado diferente do padrão. Usa os `aria-label` dos botões de ocultar/mover (únicos
// por coluna) em vez de `getByText`, que colide com o texto do status nos `<option>` dos cards.
//
// E00-S32: o Kanban aprovado da E01-S194/E01-S199 não tem mais as colunas Cancelado, Corretiva e
// Backlog (Cancelado fica no filtro de status; Backlog é o painel lateral). A coluna ocultada aqui
// passou a ser "Finalizado", e a ordem conferida é a do Kanban aprovado.
function chipsColunasOcultas(page: Page) {
  return page
    .locator("div")
    .filter({ has: page.getByText("Colunas ocultas:", { exact: true }) })
    .last();
}

test("ocultar/reexibir coluna do Kanban persiste entre reloads", async ({ page }) => {
  await page.goto("/");
  await page.getByText("PCM · Operação", { exact: true }).first().click();
  await page.getByTitle("Chamados", { exact: true }).click();
  await page.getByRole("button", { name: "Kanban" }).click();

  const ocultarFinalizado = page.getByRole("button", { name: "Ocultar coluna Finalizado" });
  await expect(ocultarFinalizado).toBeVisible({ timeout: 15_000 });

  await ocultarFinalizado.click();
  await expect(ocultarFinalizado).not.toBeVisible();
  const chipFinalizado = chipsColunasOcultas(page).getByRole("button", { name: "Finalizado" });
  await expect(chipFinalizado).toBeVisible();

  await page.reload();
  await page.getByText("PCM · Operação", { exact: true }).first().click();
  await page.getByTitle("Chamados", { exact: true }).click();
  await page.getByRole("button", { name: "Kanban" }).click();

  // Espera o Kanban montar (outra coluna visível) antes de afirmar que Finalizado segue oculta.
  await expect(page.getByRole("button", { name: "Ocultar coluna Planejamento" })).toBeVisible({
    timeout: 15_000,
  });
  await expect(page.getByRole("button", { name: "Ocultar coluna Finalizado" })).not.toBeVisible();
  const chipFinalizadoDepoisDoReload = chipsColunasOcultas(page).getByRole("button", {
    name: "Finalizado",
  });
  await expect(chipFinalizadoDepoisDoReload).toBeVisible();

  await chipFinalizadoDepoisDoReload.click();
  await expect(page.getByRole("button", { name: "Ocultar coluna Finalizado" })).toBeVisible();
});

// E01-S84 AC-3 + E01-S194/E01-S199: a coluna virtual "Preventiva" existe e a ordem padrão é a do
// Kanban aprovado — verificado pela posição dos botões "Ocultar coluna <X>", únicos por coluna.
test("coluna Preventiva aparece na ordem do Kanban aprovado", async ({ page }) => {
  await page.goto("/");
  await page.getByText("PCM · Operação", { exact: true }).first().click();
  await page.getByTitle("Chamados", { exact: true }).click();
  await page.getByRole("button", { name: "Kanban" }).click();

  await expect(page.getByRole("button", { name: "Ocultar coluna Preventiva" })).toBeVisible({
    timeout: 15_000,
  });

  // Lê os rótulos com poll: o Kanban re-renderiza depois de carregar as preferências e uma leitura
  // única pegava a lista no meio da troca (vazia).
  const botoes = page.getByRole("button", { name: /^Ocultar coluna / });
  const rotulos = () =>
    botoes.evaluateAll((els) =>
      els.map((el) => (el.getAttribute("aria-label") ?? "").replace("Ocultar coluna ", "")),
    );
  await expect
    .poll(rotulos, { timeout: 10_000 })
    .toEqual([
      "Solicitação",
      "Preventiva",
      "Campo a conciliar",
      "Demanda",
      "Planejamento",
      "Em execução",
      "Validação PCM",
      "Finalizado",
    ]);
});
