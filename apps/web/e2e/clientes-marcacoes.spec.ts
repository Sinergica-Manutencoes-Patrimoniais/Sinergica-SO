import { type Page, expect, test } from "@playwright/test";
import { softDeletePorNome } from "./helpers/limpeza-e2e";
import { abrirMenuModulo, textoForaDeOpcao } from "./helpers/visao-360";

// E01-S146: este spec criava `[TESTE E2E] Cliente S91 <timestamp>` sem nunca limpar — achado real
// de 56 clientes acumulados em produção (2026-08-12). `afterEach` soft-deleta o cliente desta
// execução (mesmo padrão do botão "Excluir" de Clientes).
let clienteCriado: string | null = null;

test.afterEach(async ({ page }) => {
  if (!clienteCriado) return;
  await softDeletePorNome(page, "pcm", "clientes", clienteCriado);
});

/** Cria e edita uma marcação, cria um cliente, atribui a marcação e filtra a lista por ela. */
async function marcarClienteEFiltrar(page: Page) {
  const sufixo = Date.now();
  const nomeMarcacao = `[TESTE E2E] S91 ${sufixo}`;
  const nomeEditado = `${nomeMarcacao} editada`;
  const nomeCliente = `[TESTE E2E] Cliente S91 ${sufixo}`;
  clienteCriado = nomeCliente;

  await page.goto("/");
  await page.getByText("PCM · Operação", { exact: true }).first().click();
  await abrirMenuModulo(page, "Marcações de Cliente");

  await page.getByRole("button", { name: "Nova marcação" }).click();
  await page.getByLabel("Nome *").fill(nomeMarcacao);
  await page.getByLabel("Cor *").fill("#7c3aed");
  await page.getByRole("button", { name: "Salvar" }).click();
  await expect(page.getByText(nomeMarcacao, { exact: true })).toBeVisible({ timeout: 10_000 });

  const linhaMarcacao = page.getByText(nomeMarcacao, { exact: true }).locator("..");
  await linhaMarcacao.getByTitle("Editar").click();
  await page.getByLabel("Nome *").fill(nomeEditado);
  await page.getByRole("button", { name: "Salvar" }).click();
  await expect(page.getByText(nomeEditado, { exact: true })).toBeVisible({ timeout: 10_000 });

  await abrirMenuModulo(page, "Clientes");
  await page.getByRole("button", { name: "Novo cliente" }).click();
  await page.getByLabel("Nome *").fill(nomeCliente);
  await page.getByRole("button", { name: "Salvar" }).click();

  const busca = page.getByPlaceholder("Buscar por cliente, cidade, contato, CNPJ ou ID Auvo");
  await busca.fill(nomeCliente);
  const linhaCliente = page.getByRole("row").filter({ hasText: nomeCliente });
  await expect(linhaCliente).toBeVisible({ timeout: 10_000 });
  await linhaCliente.locator("select").selectOption({ label: nomeEditado });
  await expect(linhaCliente.locator("select")).toHaveValue(/.+/);

  await busca.fill("");
  await page.getByLabel("Marcação").selectOption({ label: nomeEditado });
  await expect(page.getByText(nomeCliente, { exact: true })).toBeVisible();
  await expect(page.getByText(/1 de .* cadastro\(s\) visíveis/)).toBeVisible();

  return { nomeCliente, nomeEditado };
}

test("gerencia marcação, atribui ao cliente e filtra a lista por ela", async ({ page }) => {
  await marcarClienteEFiltrar(page);
});

// E00-S32: separado do teste acima porque a marcação sumiu do cabeçalho da Visão 360 no redesign
// da E01-S163 (commit f4a71152) — regressão da E01-S91, pendente em e2e-infra/pendentes.ts como
// `defeito`. A asserção não foi afrouxada.
test("marcação do cliente aparece na Visão 360", async ({ page }) => {
  const { nomeCliente, nomeEditado } = await marcarClienteEFiltrar(page);
  await page.getByText(nomeCliente, { exact: true }).click();
  await expect(page.getByRole("navigation", { name: "Áreas do Cliente 360" })).toBeVisible({
    timeout: 10_000,
  });
  await expect(textoForaDeOpcao(page, nomeEditado)).toBeVisible({ timeout: 10_000 });
});
