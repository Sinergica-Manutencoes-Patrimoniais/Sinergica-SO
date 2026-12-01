import { type Locator, type Page, expect, test } from "@playwright/test";
import { softDeletePorNome } from "./helpers/limpeza-e2e";
import { abrirAba360, abrirMenuModulo } from "./helpers/visao-360";

async function selecionarPorTexto(select: Locator, textoParcial: string) {
  await expect
    .poll(async () =>
      (await select.locator("option").allTextContents()).some((opcao) =>
        opcao.includes(textoParcial),
      ),
    )
    .toBe(true);
  const opcao = (await select.locator("option").allTextContents()).find((texto) =>
    texto.includes(textoParcial),
  );
  if (!opcao) throw new Error(`Opção contendo "${textoParcial}" não encontrada`);
  await select.selectOption({ label: opcao });
}

let nomes: {
  cliente: string;
  area: string;
  local: string;
  categoria: string;
  item: string;
} | null = null;

test.afterEach(async ({ page }) => {
  if (!nomes) return;
  await softDeletePorNome(page, "pcm", "equipamentos", nomes.item);
  await softDeletePorNome(page, "pcm", "locais", nomes.local);
  await softDeletePorNome(page, "pcm", "areas", nomes.area);
  await softDeletePorNome(page, "pcm", "equipamento_categorias", nomes.categoria);
  await softDeletePorNome(page, "pcm", "clientes", nomes.cliente);
});

/** Sufixo único só com letras (A–J no lugar de 0–9). */
function semDigitos(n: number): string {
  return String(n).replace(/\d/g, (d) => "ABCDEFGHIJ"[Number(d)]);
}

/** Cria cliente, Área, Local e categoria fictícios e o 1º componente (prévia "-01"), e salva. */
async function cadastrarPrimeiroComponente(page: Page): Promise<NonNullable<typeof nomes>> {
  const sufixo = Date.now();
  nomes = {
    cliente: `[TESTE E2E] Cliente ID ${sufixo}`,
    area: `Torre ${sufixo}`,
    local: `Sala ${sufixo}`,
    categoria: `[TESTE E2E] Categoria ID ${sufixo}`,
    // E00-S32: o nome do componente não pode ter número — desde a E01-S157 o número do nome vira
    // o NN do identificador, e este teste prova a reserva sequencial (-01, -02).
    item: `[TESTE E2E] Bomba ${semDigitos(sufixo)}`,
  };

  await page.goto("/");
  await page.getByText("PCM · Operação", { exact: true }).first().click();
  await page.getByText("Clientes", { exact: true }).click();
  await page.getByRole("button", { name: "Novo cliente" }).click();
  await page.getByLabel("Nome *").fill(nomes.cliente);
  await page.getByLabel("Sigla").blur();
  await page.getByRole("button", { name: "Salvar" }).click();
  await page
    .getByPlaceholder("Buscar por cliente, cidade, contato, CNPJ ou ID Auvo")
    .fill(nomes.cliente);
  await page.getByText(nomes.cliente, { exact: true }).first().click();

  await abrirAba360(page, "Estrutura");
  await page.getByRole("button", { name: "Nova Área" }).click();
  await page.getByLabel("Nome *").fill(nomes.area);
  await page.getByLabel("Sigla").blur();
  await page.getByRole("button", { name: "Salvar" }).click();
  await page.getByRole("button", { name: "Local", exact: true }).click();
  await page.getByLabel("Nome *").fill(nomes.local);
  await page.getByLabel("Sigla").blur();
  await page.getByRole("button", { name: "Salvar" }).click();

  await page.getByText("PCM · Operação", { exact: true }).first().click();
  await abrirMenuModulo(page, "Componentes");
  await page.getByRole("button", { name: "Novo componente" }).click();
  await page.getByRole("button", { name: "+ Nova categoria" }).click();
  await page.getByLabel("Nome *").last().fill(nomes.categoria);
  await page.getByLabel("Nome *").last().blur();
  await page.getByRole("button", { name: "Criar" }).click();
  await page.getByLabel("Nome *").first().fill(nomes.item);
  await selecionarPorTexto(
    page.getByRole("dialog").getByRole("combobox", { name: "Cliente *" }),
    nomes.cliente,
  );
  // E00-S32: o Local agora depende da Área escolhida (cascata Área > Local).
  await selecionarPorTexto(
    page.getByRole("dialog").getByRole("combobox", { name: "Área", exact: true }),
    nomes.area,
  );
  await selecionarPorTexto(
    page.getByRole("dialog").getByRole("combobox", { name: "Local", exact: true }),
    nomes.local,
  );
  // E00-S32: o identificador só é montado quando as siglas (cliente/área/local) existem; o
  // formulário oferece as recomendadas. Sem elas fica "—".
  const aplicarSiglas = page
    .getByRole("dialog")
    .getByRole("button", { name: "Aplicar recomendações" });
  if (
    await aplicarSiglas
      .waitFor({ state: "visible", timeout: 5_000 })
      .then(() => true)
      .catch(() => false)
  ) {
    await aplicarSiglas.click();
  }
  // E00-S32: o preview já mostra o NN reservado (antes era o marcador "-##").
  await expect(page.getByLabel("Identificador")).toHaveValue(/-01$/);
  await page.getByRole("button", { name: "Salvar" }).click();
  await expect(page.getByText(nomes.item, { exact: true }).first()).toBeVisible({
    timeout: 10_000,
  });
  return nomes;
}

function linhaDoItem(page: Page, indice: number) {
  return page
    .getByText((nomes as NonNullable<typeof nomes>).item, { exact: true })
    .nth(indice)
    .locator("xpath=ancestor::div[.//button[normalize-space()='Editar']][1]");
}

// E00-S32: a 2ª parte do teste antigo ("Editar identificador" com confirmação) saiu — desde a
// E01-S165 o código é imutável depois de salvo (correção só pela consulta de códigos públicos, com
// autorização). O teste agora prova a regra vigente: o NN reservado é gravado e não se edita.

// E00-S32: jornada longa (cria cliente, estrutura, componentes…); sob carga da VM passava dos 30s
// padrão e falhava onde o tempo acabasse. Só o tempo muda; as asserções são as mesmas.
test.describe.configure({ timeout: 60_000 });

test("Identificador: reserva o NN e não se edita depois de salvo", async ({ page }) => {
  await cadastrarPrimeiroComponente(page);
  // A lista global não mostra mais o identificador na linha; confere pelo "Editar".
  await linhaDoItem(page, 0).getByRole("button", { name: "Editar" }).click();
  const dialogo = page.getByRole("dialog", { name: "Editar componente" });
  await expect(dialogo.getByLabel("Identificador")).toHaveValue(/-01$/);
  await expect(dialogo.getByLabel("Identificador")).toHaveAttribute("readonly", "");
  await expect(dialogo.getByRole("button", { name: "Editar identificador" })).toHaveCount(0);
  await expect(dialogo.getByText(/use a consulta de códigos públicos/)).toBeVisible();
});

// E00-S32: separado porque falha por defeito de produto — depois de salvar o 1º componente com as
// siglas aplicadas (gravadas no cliente/Área/Local), o 2º cadastro na mesma sessão volta a pedir
// as mesmas siglas (prévia "—") até recarregar a página. Pendente como `defeito`.
test("Identificador: 2º componente do mesmo prefixo recebe o NN seguinte", async ({ page }) => {
  const n = await cadastrarPrimeiroComponente(page);
  await page.getByRole("button", { name: "Novo componente" }).click();
  await page.getByLabel("Nome *").fill(n.item);
  await selecionarPorTexto(
    page.getByRole("dialog").getByRole("combobox", { name: "Cliente *" }),
    n.cliente,
  );
  // E00-S32: o Local agora depende da Área escolhida (cascata Área > Local).
  await selecionarPorTexto(
    page.getByRole("dialog").getByRole("combobox", { name: "Área", exact: true }),
    n.area,
  );
  await selecionarPorTexto(
    page.getByRole("dialog").getByRole("combobox", { name: "Local", exact: true }),
    n.local,
  );
  await selecionarPorTexto(page.getByLabel("Categoria *"), n.categoria);
  // Mesmo prefixo: a reserva sequencial dá o próximo NN, sem pedir de novo as siglas já gravadas.
  await expect(page.getByRole("dialog").getByLabel("Identificador")).toHaveValue(/-02$/);
  await page.getByRole("button", { name: "Salvar" }).click();
  await expect(page.getByText(n.item, { exact: true })).toHaveCount(2, { timeout: 10_000 });
});
