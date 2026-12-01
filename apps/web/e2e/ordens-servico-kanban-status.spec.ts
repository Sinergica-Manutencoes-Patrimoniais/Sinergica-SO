import { type Locator, type Page, expect, test } from "@playwright/test";

// E01-S150: além do drag-and-drop nativo (frágil em trackpad), todo card do Kanban tem um select
// de status embutido — jeito confiável e acessível de mover OS entre fases sem depender do gesto
// de arrastar.
//
// E00-S32: o teste usava a OS de produção "CH-0061" e a coluna Backlog (que saiu do Kanban na
// E01-S194). Agora abre o próprio Chamado e gera a OS dele (a guarda da E01-S193 não deixa OS sem
// Chamado ir para Planejamento), move Solicitação → Planejamento e volta — as transições que a
// matriz de status manual (E01-S200) permite a partir de Solicitação.
function coluna(page: Page, nome: string): Locator {
  return page
    .getByRole("button", { name: `Ocultar coluna ${nome}` })
    .locator("xpath=ancestor::div[contains(@class,'w-72')][1]");
}

function seletorDoCard(colunaDoCard: Locator, titulo: string): Locator {
  return (
    colunaDoCard
      .getByText(titulo, { exact: true })
      // o card mais próximo que tem o select de fase (nem todo card é arrastável em toda coluna)
      .locator("xpath=ancestor::div[.//select][1]")
      .getByRole("combobox", { name: /Mover .* para outra fase/ })
  );
}

test("card do Kanban move OS entre fases via select (sem drag)", async ({ page }) => {
  const titulo = `[TESTE E2E] OS Kanban ${Date.now()}`;

  await page.goto("/");
  await page.getByText("PCM · Operação", { exact: true }).first().click();
  await page.getByTitle("Chamados", { exact: true }).click();
  await page.getByRole("button", { name: "Novo Chamado" }).click();
  await page.getByLabel("Título *").fill(titulo);
  await page.getByRole("button", { name: "Criar Chamado" }).click();
  await expect(page.getByRole("heading", { name: "Novo Chamado" })).toBeHidden({
    timeout: 10_000,
  });
  const linha = page.getByRole("row", { name: titulo });
  await expect(linha).toBeVisible({ timeout: 10_000 });
  const gerarOs = page.getByRole("button", { name: "Gerar OS" });
  if (!(await gerarOs.isVisible())) await linha.click();
  await gerarOs.click();
  await expect(page.getByRole("button", { name: "Confirmar" })).toBeEnabled({ timeout: 10_000 });
  await page.getByRole("button", { name: "Confirmar" }).click();
  await expect(page.getByRole("heading", { name: "Gerar OS" })).toBeHidden({ timeout: 10_000 });

  await page.getByRole("button", { name: "Kanban" }).click();
  const solicitacao = coluna(page, "Solicitação");
  const planejamento = coluna(page, "Planejamento");
  await expect(solicitacao.getByText(titulo, { exact: true })).toBeVisible({ timeout: 15_000 });

  // O select de fase do card tem o número da OS no rótulo ("Mover CH-XXXX para outra fase"):
  // guarda o rótulo para achar o mesmo card depois de mudar de coluna.
  const rotulo = await seletorDoCard(solicitacao, titulo).getAttribute("aria-label");
  expect(rotulo).toMatch(/^Mover .+ para outra fase$/);
  const seletor = page.getByRole("combobox", { name: rotulo as string, exact: true });
  await seletor.selectOption("planejamento");
  // Planejamento abre a prévia de envio ao Auvo. O teste só confere que é prévia e fecha sem
  // confirmar: nada vai ao Auvo.
  const previaAuvo = page.getByRole("dialog", { name: "Abrir OS no Auvo?" });
  await expect(previaAuvo).toContainText("Nada foi enviado durante esta prévia.", {
    timeout: 10_000,
  });
  await previaAuvo.getByRole("button", { name: "Fechar" }).first().click();
  await expect(previaAuvo).toBeHidden();
  await expect(planejamento.getByText(titulo, { exact: true })).toBeVisible({ timeout: 10_000 });
  await expect(solicitacao.getByText(titulo, { exact: true })).toHaveCount(0);

  // volta para Solicitação (transição permitida pela matriz), sem deixar a OS fora do lugar
  await seletor.selectOption("solicitacao");
  await expect(solicitacao.getByText(titulo, { exact: true })).toBeVisible({ timeout: 10_000 });
  await expect(planejamento.getByText(titulo, { exact: true })).toHaveCount(0);
});
