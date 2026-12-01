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
