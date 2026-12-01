import { type Page, expect } from "@playwright/test";

/**
 * E00-S32: abre uma aba da Visão 360 do cliente pelo nome.
 *
 * As abas da 360 hoje ficam agrupadas (Operação / Ativos / Gestão e relacionamento) dentro da
 * navegação "Áreas do Cliente 360"; cada grupo mostra só as primeiras e manda o resto para um
 * "Mais" (`<details>`). Procurar a aba solta na página casa também o botão do módulo de mesmo
 * nome no cabeçalho (ex.: "Comercial"), então a busca fica restrita a essa navegação.
 */
export async function abrirAba360(page: Page, nome: string): Promise<void> {
  const nav = page.getByRole("navigation", { name: "Áreas do Cliente 360" });
  await expect(nav).toBeVisible({ timeout: 15_000 });
  const aba = nav.getByRole("button", { name: nome, exact: true });
  if (!(await aba.isVisible())) {
    // Dentro de um `<details>` fechado a aba fica fora da árvore de acessibilidade: acha o grupo
    // pela aba incluindo as ocultas e abre o "Mais" dele.
    const abaOculta = page.getByRole("button", { name: nome, exact: true, includeHidden: true });
    await nav.locator("section").filter({ has: abaOculta }).locator("summary").click();
  }
  await aba.click();
  await expect(aba).toHaveAttribute("aria-current", "page");
}

/**
 * E00-S32: abre uma tela pelo menu lateral do módulo (menu por função, E01-S190). Procurar o
 * rótulo solto casa também a aba de mesmo nome da Visão 360 ("Componentes", "Sistemas").
 */
export async function abrirMenuModulo(page: Page, nome: string): Promise<void> {
  await page
    .getByRole("complementary")
    .getByRole("navigation")
    .getByRole("button", { name: nome, exact: true })
    .click();
}

/**
 * E00-S32: texto exato visível fora de `<option>`. Nomes de Área/Local/marcação também aparecem
 * como opção dos filtros novos ("Filtrar estrutura por área", "Marcação"), e `getByText` casa as
 * opções.
 */
export function textoForaDeOpcao(page: Page, texto: string) {
  return page.getByText(texto, { exact: true }).and(page.locator(":not(option)"));
}

/**
 * E00-S32: o cadastro de Componente (e de Sistema) passou a exigir Categoria e as siglas do identificador. Para
 * os testes que não são sobre categoria, usa a categoria-padrão "Hidráulica (HID)" (seed das
 * migrations) e aceita as siglas recomendadas quando o formulário as pede.
 */
export async function completarCategoriaESiglas(
  page: Page,
  dialogoNome = "Novo componente",
): Promise<void> {
  const dialogo = page.getByRole("dialog", { name: dialogoNome });
  await dialogo.getByLabel("Categoria *").selectOption({ label: "Hidráulica (HID)" });
  // As siglas são calculadas depois da escolha (cliente/categoria/local): espera o pedido aparecer
  // em vez de checar na hora.
  const aplicar = dialogo.getByRole("button", { name: "Aplicar recomendações" });
  const pediuSiglas = await aplicar
    .waitFor({ state: "visible", timeout: 5_000 })
    .then(() => true)
    .catch(() => false);
  if (pediuSiglas) await aplicar.click();
  await expect(dialogo.getByText("Há siglas obrigatórias faltando.")).toBeHidden();
}
