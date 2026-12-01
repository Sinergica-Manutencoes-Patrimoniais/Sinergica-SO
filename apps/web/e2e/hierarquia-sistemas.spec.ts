import { type Locator, expect, test } from "@playwright/test";
import { softDeletePorNome } from "./helpers/limpeza-e2e";
import {
  abrirAba360,
  abrirMenuModulo,
  completarCategoriaESiglas,
  textoForaDeOpcao,
} from "./helpers/visao-360";

/** selectOption({label}) só aceita string exata, não RegExp/substring — resolve o texto completo
 * da <option> que contém `textoParcial` (ex.: nome com sufixo Auvo) e seleciona por ele. Faz
 * polling: opções de Local/Item vêm de fetch assíncrono disparado por outra escolha do form. */
async function selecionarPorTexto(select: Locator, textoParcial: string) {
  await expect
    .poll(async () =>
      (await select.locator("option").allTextContents()).some((o) => o.includes(textoParcial)),
    )
    .toBe(true);
  const textos = await select.locator("option").allTextContents();
  const completo = textos.find((t) => t.includes(textoParcial));
  if (!completo) throw new Error(`Opção contendo "${textoParcial}" não encontrada`);
  await select.selectOption({ label: completo });
}

// E01-S76 — AC-1..AC-8: cria Área "Torre A" > Local "3º andar" > sub-local "Sala 302", atribui um
// equipamento ao sub-local, cria "Sistema de Hidrante Torre A" com esse item, abre o Item e
// confirma breadcrumb Cliente>Área>Local + chip do sistema. Confirma também que criar o Sistema
// enfileira no outbox mas não grava no Auvo real (writeEnabled:false, dry-run) — sem chamada de
// rede ao Auvo observável pela UI, só o status "Pendente (dry-run)".
//
// Dev server local (pnpm dev), Supabase de PRODUÇÃO (mesmo padrão de ferramentas.spec.ts/
// ordens-servico.spec.ts) — NUNCA contra a URL Netlify de produção. Cliente prefixado com
// timestamp garante que "Torre A"/"3º andar"/"Sala 302"/"Sistema de Hidrante Torre A" (nomes do
// AC) não colidem com execuções anteriores (unique index é por cliente).
// E01-S146: cliente + item ficavam em produção pra sempre (achado real: 56 clientes/35
// equipamentos acumulados, 2026-08-12). Soft-deleta os dois desta execução ao final — áreas/
// locais/sistemas ligados ao cliente ficam órfãos mas invisíveis (não aparecem nas telas
// Clientes/Equipamentos que motivaram o achado; cleanup completo da hierarquia fica pra story
// futura se o Lucas pedir).
let clienteCriado: string | null = null;
let itemCriado: string | null = null;
let sistemasCriados: string[] = [];

test.afterEach(async ({ page }) => {
  for (const nomeSistema of sistemasCriados) {
    await softDeletePorNome(page, "pcm", "sistemas", nomeSistema);
  }
  if (clienteCriado) await softDeletePorNome(page, "pcm", "clientes", clienteCriado);
  if (itemCriado) await softDeletePorNome(page, "pcm", "equipamentos", itemCriado);
  clienteCriado = null;
  itemCriado = null;
  sistemasCriados = [];
});

// E00-S32: jornada longa (cria cliente, estrutura, componentes…); sob carga da VM passava dos 30s
// padrão e falhava onde o tempo acabasse. Só o tempo muda; as asserções são as mesmas.
test.describe.configure({ timeout: 60_000 });

test("cria hierarquia Área>Local, instala Item, cria Sistema e confirma breadcrumb + chip", async ({
  page,
}) => {
  const sufixo = Date.now();
  const nomeCliente = `[TESTE E2E] Cliente S76 ${sufixo}`;
  const nomeItem = `[TESTE E2E] Hidrante ${sufixo}`;
  clienteCriado = nomeCliente;
  itemCriado = nomeItem;
  // SistemasPage lista Sistemas de TODOS os clientes (sem filtro) — sufixo evita colidir com
  // "Sistema de Hidrante Torre A" de execuções anteriores do mesmo spec.
  const nomeSistema = `Sistema de Hidrante Torre A ${sufixo}`;
  sistemasCriados.push(nomeSistema);

  // ── Cliente de teste ──────────────────────────────────────────────────
  await page.goto("/");
  await page.getByText("PCM · Operação", { exact: true }).first().click();
  await abrirMenuModulo(page, "Clientes");
  await page.getByRole("button", { name: "Novo cliente" }).click();
  await page.getByLabel("Nome *").fill(nomeCliente);
  await page.getByRole("button", { name: "Salvar" }).click();

  await page
    .getByPlaceholder("Buscar por cliente, cidade, contato, CNPJ ou ID Auvo")
    .fill(nomeCliente);
  await expect(page.getByText(nomeCliente, { exact: true }).first()).toBeVisible({
    timeout: 10_000,
  });
  await page.getByText(nomeCliente, { exact: true }).first().click();

  // ── AC-1/AC-2: Estrutura — Área "Torre A" > Local "3º andar" > sub-local "Sala 302" ────────
  await abrirAba360(page, "Estrutura");
  await page.getByRole("button", { name: "Nova Área" }).click();
  await page.getByLabel("Nome *").fill("Torre A");
  await page.getByRole("button", { name: "Salvar" }).click();
  await expect(textoForaDeOpcao(page, "Torre A")).toBeVisible({ timeout: 10_000 });

  await page.getByRole("button", { name: "Local", exact: true }).click();
  await page.getByLabel("Nome *").fill("3º andar");
  await page.getByRole("button", { name: "Salvar" }).click();
  await expect(textoForaDeOpcao(page, "3º andar")).toBeVisible({ timeout: 10_000 });

  await page.getByRole("button", { name: "Novo sub-local" }).click();
  await page.getByLabel("Nome *").fill("Sala 302");
  await page.getByRole("button", { name: "Salvar" }).click();
  await expect(textoForaDeOpcao(page, "Sala 302")).toBeVisible({ timeout: 10_000 });

  // ── AC-4: cria Item (equipamento) e instala em "Sala 302" ──────────────────────────────────
  await page.getByText("PCM · Operação", { exact: true }).first().click();
  await abrirMenuModulo(page, "Componentes");
  await page.getByRole("button", { name: "Novo componente" }).click();
  await page.getByLabel("Nome *").fill(nomeItem);
  await selecionarPorTexto(
    page.getByRole("dialog").getByRole("combobox", { name: "Cliente *" }),
    nomeCliente,
  );
  // Local depende de fetch assíncrono (listarLocaisDoCliente) disparado pela troca de cliente —
  // selecionarPorTexto já faz o polling da opção aparecer.
  // E00-S32: o Local agora depende da Área escolhida (cascata Área > Local).
  await selecionarPorTexto(
    page.getByRole("dialog").getByRole("combobox", { name: "Área", exact: true }),
    "Torre A",
  );
  await selecionarPorTexto(
    page.getByRole("dialog").getByRole("combobox", { name: "Local", exact: true }),
    "Sala 302",
  );
  await completarCategoriaESiglas(page);
  await page.getByRole("button", { name: "Salvar" }).click();
  await expect(page.getByText(nomeItem, { exact: true }).first()).toBeVisible({ timeout: 10_000 });

  // ── AC-7/AC-8: cria Sistema, adiciona o Item, confirma status dry-run ───────────────────────
  await abrirMenuModulo(page, "Sistemas");
  await page.getByRole("button", { name: "Novo Sistema" }).click();
  await selecionarPorTexto(
    page.getByRole("dialog").getByRole("combobox", { name: "Cliente *" }),
    nomeCliente,
  );
  await page.getByPlaceholder('ex.: "Sistema de Hidrante Torre A"').fill(nomeSistema);
  await completarCategoriaESiglas(page, "Novo Sistema");
  await page.getByRole("button", { name: "Salvar" }).click();
  await expect(page.getByText(nomeSistema, { exact: true })).toBeVisible({
    timeout: 10_000,
  });
  // AC-8: writeEnabled:false — o Sistema fica visivelmente pendente de sync, nunca "Sincronizado".
  await expect(page.getByText("Pendente (dry-run)").first()).toBeVisible();

  const linhaSistema = page
    .getByText(nomeSistema, { exact: true })
    .locator("xpath=ancestor::section[1]");
  await linhaSistema.getByRole("button", { name: "Itens" }).click();
  // E01-S86: seletor checkbox+filtro (substituiu o antigo select+"Adicionar"). Itens disponíveis
  // vêm de fetch assíncrono — filtra pelo nome, marca o checkbox e salva a composição.
  await linhaSistema.getByPlaceholder("Filtrar por nome…").fill(nomeItem);
  await linhaSistema.getByLabel(nomeItem, { exact: true }).check();
  await linhaSistema.getByRole("button", { name: "Salvar composição" }).click();
  await expect(linhaSistema.getByLabel(nomeItem, { exact: true })).toBeChecked({ timeout: 10_000 });

  // ── AC-6: abre o Item e confirma breadcrumb Cliente>Área>Local + chip do Sistema ───────────
  await page.getByText("PCM · Operação", { exact: true }).first().click();
  await abrirMenuModulo(page, "Componentes");
  const linhaItem = page
    .getByText(nomeItem, { exact: true })
    .locator('xpath=ancestor::div[contains(@class,"py-2.5")][1]');
  await linhaItem.getByRole("button", { name: "Detalhe" }).click();

  const breadcrumb = page.getByTestId("item-breadcrumb");
  await expect(breadcrumb).toContainText(nomeCliente, { timeout: 10_000 });
  await expect(breadcrumb).toContainText("Torre A");
  await expect(breadcrumb).toContainText("Sala 302");
  await expect(page.getByText(nomeSistema, { exact: false })).toBeVisible();

  // ── Ativos (Visão 360): confirma que "Itens PCM" mostra o Item com o Local já atribuído,
  // e que dá pra atribuir/trocar o Local direto dali (feedback do Lucas: editar sem sair do
  // cliente, sem precisar achar o item na lista global de Equipamentos).
  await page.getByRole("button", { name: "Fechar" }).click(); // fecha o modal de Detalhe
  await abrirMenuModulo(page, "Clientes");
  await page
    .getByPlaceholder("Buscar por cliente, cidade, contato, CNPJ ou ID Auvo")
    .fill(nomeCliente);
  await page.getByText(nomeCliente, { exact: true }).first().click();
  await abrirAba360(page, "Componentes");
  // E00-S32: a aba Componentes da 360 foi redesenhada — a seção "Itens PCM (estrutura)" com o
  // seletor inline "Local de …" saiu; a linha do componente mostra a posição (Local > sub-local)
  // e o Sistema, e a troca de Local é pelo "Editar" (coberto em cadastro-ativos-360.spec.ts).
  const linhaNa360 = page
    .getByText(nomeItem, { exact: true })
    .locator("xpath=following-sibling::p[1]");
  await expect(linhaNa360).toContainText("3º andar > Sala 302", { timeout: 10_000 });
  await expect(linhaNa360).toContainText(nomeSistema);

  // ── E01-S86 AC-2/AC-3: aba "Sistemas" na Visão 360 usa o MESMO componente de composição do
  // PCM — o Item marcado lá aparece já marcado aqui, sem repetir a composição manualmente.
  await abrirAba360(page, "Sistemas");
  await expect(page.getByText(nomeSistema, { exact: true })).toBeVisible({ timeout: 10_000 });
  // E00-S32: a composição abre pelo botão "Itens" da linha do Sistema (mesmo componente do PCM).
  const linhaSistemaNa360 = page
    .getByText(nomeSistema, { exact: true })
    .locator("xpath=ancestor::section[1]");
  await linhaSistemaNa360.getByRole("button", { name: "Itens" }).click();
  await linhaSistemaNa360.getByPlaceholder("Filtrar por nome…").fill(nomeItem);
  await expect(linhaSistemaNa360.getByLabel(nomeItem, { exact: true })).toBeChecked({
    timeout: 10_000,
  });

  // ── E01-S87 AC-2/AC-3: "Histórico" do Sistema — sem OS vinculada de verdade (Item/Sistema
  // criados manualmente aqui nunca ganharam auvo_equipment_id via sync real), o estado vazio
  // aparece sem erro (AC-3, mesma garantia do equipamento).
  await page.getByText("PCM · Operação", { exact: true }).first().click();
  await abrirMenuModulo(page, "Sistemas");
  const linhaSistemaHistorico = page
    .getByText(nomeSistema, { exact: true })
    .locator("xpath=ancestor::section[1]");
  await linhaSistemaHistorico.getByRole("button", { name: "Histórico" }).click();
  await expect(
    linhaSistemaHistorico.getByText("Nenhuma OS registrada para este sistema.", { exact: true }),
  ).toBeVisible({ timeout: 10_000 });
});

// E01-S154 AC-4: Componente pertence a no máximo 1 Sistema — compõe num Sistema A e confirma que
// o seletor de outro Sistema (B) mostra o item desabilitado com "em «Sistema A»".
test("Componente em um Sistema aparece desabilitado no seletor de outro Sistema (E01-S154 AC-4)", async ({
  page,
}) => {
  const sufixo = Date.now();
  const nomeCliente = `[TESTE E2E] Cliente S154 ${sufixo}`;
  const nomeItem = `[TESTE E2E] Bomba ${sufixo}`;
  clienteCriado = nomeCliente;
  itemCriado = nomeItem;
  const nomeSistemaA = `Sistema A ${sufixo}`;
  const nomeSistemaB = `Sistema B ${sufixo}`;
  sistemasCriados.push(nomeSistemaA, nomeSistemaB);

  await page.goto("/");
  await page.getByText("PCM · Operação", { exact: true }).first().click();
  await abrirMenuModulo(page, "Clientes");
  await page.getByRole("button", { name: "Novo cliente" }).click();
  await page.getByLabel("Nome *").fill(nomeCliente);
  await page.getByRole("button", { name: "Salvar" }).click();
  await page
    .getByPlaceholder("Buscar por cliente, cidade, contato, CNPJ ou ID Auvo")
    .fill(nomeCliente);
  await expect(page.getByText(nomeCliente, { exact: true }).first()).toBeVisible({
    timeout: 10_000,
  });

  // Componente do cliente de teste.
  await page.getByText("PCM · Operação", { exact: true }).first().click();
  await abrirMenuModulo(page, "Componentes");
  await page.getByRole("button", { name: "Novo componente" }).click();
  await page.getByLabel("Nome *").fill(nomeItem);
  await selecionarPorTexto(
    page.getByRole("dialog").getByRole("combobox", { name: "Cliente *" }),
    nomeCliente,
  );
  await completarCategoriaESiglas(page);
  await page.getByRole("button", { name: "Salvar" }).click();
  await expect(page.getByText(nomeItem, { exact: true }).first()).toBeVisible({ timeout: 10_000 });

  // Dois Sistemas do mesmo cliente.
  await abrirMenuModulo(page, "Sistemas");
  for (const nomeSistema of [nomeSistemaA, nomeSistemaB]) {
    await page.getByRole("button", { name: "Novo Sistema" }).click();
    await selecionarPorTexto(
      page.getByRole("dialog").getByRole("combobox", { name: "Cliente *" }),
      nomeCliente,
    );
    await page.getByPlaceholder('ex.: "Sistema de Hidrante Torre A"').fill(nomeSistema);
    await completarCategoriaESiglas(page, "Novo Sistema");
    await page.getByRole("button", { name: "Salvar" }).click();
    await expect(page.getByText(nomeSistema, { exact: true })).toBeVisible({ timeout: 10_000 });
  }

  // Compõe o Componente no Sistema A.
  const linhaSistemaA = page
    .getByText(nomeSistemaA, { exact: true })
    .locator("xpath=ancestor::section[1]");
  await linhaSistemaA.getByRole("button", { name: "Itens" }).click();
  await linhaSistemaA.getByPlaceholder("Filtrar por nome…").fill(nomeItem);
  await linhaSistemaA.getByLabel(nomeItem, { exact: true }).check();
  await linhaSistemaA.getByRole("button", { name: "Salvar composição" }).click();
  await expect(linhaSistemaA.getByLabel(nomeItem, { exact: true })).toBeChecked({
    timeout: 10_000,
  });

  // No Sistema B, o mesmo item aparece desabilitado, com "em «Sistema A ...»".
  const linhaSistemaB = page
    .getByText(nomeSistemaB, { exact: true })
    .locator("xpath=ancestor::section[1]");
  await linhaSistemaB.getByRole("button", { name: "Itens" }).click();
  await linhaSistemaB.getByPlaceholder("Filtrar por nome…").fill(nomeItem);
  await expect(linhaSistemaB.getByText(`em «${nomeSistemaA}»`, { exact: true })).toBeVisible({
    timeout: 10_000,
  });
  // E00-S32: o rótulo do checkbox agora inclui o Sistema onde o componente já está.
  const checkboxNoB = linhaSistemaB.getByRole("checkbox", {
    name: `${nomeItem} em «${nomeSistemaA}»`,
    exact: true,
  });
  await expect(checkboxNoB).toBeDisabled();
  await expect(checkboxNoB).not.toBeChecked();
});

// E01-S155 AC-1/AC-3/AC-8: Componente só na Área preserva breadcrumb Cliente>Área; Sistema
// criado num Local reabre com Local selecionado. Dados usam prefixo de teste e cleanup genérico.
test("Componente só na Área e Sistema no Local preservam posição (E01-S155)", async ({ page }) => {
  const sufixo = Date.now();
  const nomeCliente = `[TESTE E2E] Cliente S155 ${sufixo}`;
  const nomeComponente = `[TESTE E2E] Portão ${sufixo}`;
  const nomeSistema = `Sistema Portaria ${sufixo}`;
  clienteCriado = nomeCliente;
  itemCriado = nomeComponente;
  sistemasCriados.push(nomeSistema);

  await page.goto("/");
  await page.getByText("PCM · Operação", { exact: true }).first().click();
  await abrirMenuModulo(page, "Clientes");
  await page.getByRole("button", { name: "Novo cliente" }).click();
  await page.getByLabel("Nome *").fill(nomeCliente);
  await page.getByRole("button", { name: "Salvar" }).click();
  await page
    .getByPlaceholder("Buscar por cliente, cidade, contato, CNPJ ou ID Auvo")
    .fill(nomeCliente);
  await page.getByText(nomeCliente, { exact: true }).first().click();

  await abrirAba360(page, "Estrutura");
  await page.getByRole("button", { name: "Nova Área" }).click();
  await page.getByLabel("Nome *").fill("Garagem");
  await page.getByRole("button", { name: "Salvar" }).click();
  await expect(textoForaDeOpcao(page, "Garagem")).toBeVisible({ timeout: 10_000 });
  await page.getByRole("button", { name: "Local", exact: true }).click();
  await page.getByLabel("Nome *").fill("Portaria");
  await page.getByRole("button", { name: "Salvar" }).click();
  await expect(textoForaDeOpcao(page, "Portaria")).toBeVisible({ timeout: 10_000 });

  await page.getByText("PCM · Operação", { exact: true }).first().click();
  await abrirMenuModulo(page, "Componentes");
  await page.getByRole("button", { name: "Novo componente" }).click();
  await page.getByLabel("Nome *").fill(nomeComponente);
  await selecionarPorTexto(
    page.getByRole("dialog").getByRole("combobox", { name: "Cliente *" }),
    nomeCliente,
  );
  await selecionarPorTexto(
    page.getByRole("dialog").getByRole("combobox", { name: "Área", exact: true }),
    "Garagem",
  );
  await completarCategoriaESiglas(page);
  await page.getByRole("button", { name: "Salvar" }).click();
  await expect(page.getByText(nomeComponente, { exact: true }).first()).toBeVisible({
    timeout: 10_000,
  });

  const linhaComponente = page
    .getByText(nomeComponente, { exact: true })
    .locator('xpath=ancestor::div[contains(@class,"py-2.5")][1]');
  await linhaComponente.getByRole("button", { name: "Detalhe" }).click();
  const breadcrumb = page.getByTestId("item-breadcrumb");
  await expect(breadcrumb).toContainText(nomeCliente, { timeout: 10_000 });
  await expect(breadcrumb).toContainText("Garagem");
  await expect(breadcrumb).not.toContainText("Portaria");
  await page.getByRole("button", { name: "Fechar" }).click();

  await abrirMenuModulo(page, "Sistemas");
  await page.getByRole("button", { name: "Novo Sistema" }).click();
  await selecionarPorTexto(
    page.getByRole("dialog").getByRole("combobox", { name: "Cliente *" }),
    nomeCliente,
  );
  await selecionarPorTexto(page.getByLabel("Local"), "Portaria");
  await page.getByPlaceholder('ex.: "Sistema de Hidrante Torre A"').fill(nomeSistema);
  await completarCategoriaESiglas(page, "Novo Sistema");
  await page.getByRole("button", { name: "Salvar" }).click();
  const linhaSistema = page
    .getByText(nomeSistema, { exact: true })
    .locator("xpath=ancestor::section[1]");
  await expect(linhaSistema).toBeVisible({ timeout: 10_000 });
  await linhaSistema.getByRole("button", { name: "Editar" }).click();
  await expect(page.getByLabel("Local")).toHaveValue(/.+/);
});
