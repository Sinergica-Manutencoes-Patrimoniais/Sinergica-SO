import { execFileSync } from "node:child_process";
import { expect, test } from "@playwright/test";
import { abrirAba360 } from "./helpers/visao-360";

// E01-S193 fatia S1 — caso BKL-01 passo 1 do caderno do Fabrício, no ambiente E2E isolado.
// O PCM seleciona 2 das 4 Pendências do QD-01 e compõe um Item de Backlog: nasce a composição,
// nenhum Chamado e nenhuma OS; as outras 2 continuam como Pendências fora do Backlog.
// Massa e gates: e2e-infra/seed-backlog-e2e.sql. Rodar só por e2e-infra/rodar-e2e-backlog.sh.

const clienteId = process.env.E2E_BACKLOG_CLIENTE_ID as string;
const clienteNome = process.env.E2E_BACKLOG_CLIENTE_NOME as string;
const container = process.env.E2E_DB_CONTAINER as string;

/** Leitura direta no Postgres LOCAL da suíte (container docker), para provar o que a tela não
 * mostra: zero Chamado e zero OS novos. O id vem do seed e é validado como uuid. */
function contar(sql: string): number {
  if (!/^[0-9a-f-]{36}$/.test(clienteId)) throw new Error("E2E_BACKLOG_CLIENTE_ID inválido");
  const saida = execFileSync(
    "docker",
    ["exec", "-i", container, "psql", "-U", "postgres", "-d", "postgres", "-At", "-c", sql],
    { encoding: "utf8" },
  );
  return Number(saida.trim().split("\n").at(-1));
}

test("BKL-01 p.1: compor 2 de 4 Pendências não cria Chamado nem OS; as outras 2 continuam fora do Backlog", async ({
  page,
}) => {
  test.setTimeout(240_000);
  const osAntes = contar(`select count(*) from pcm.ordens_servico where client_id='${clienteId}'`);
  // Outros specs do ambiente isolado criam Chamados no mesmo Cliente A: compara com a contagem inicial.
  const chamadosAntes = contar(`select count(*) from pcm.chamados where cliente_id='${clienteId}'`);

  await page.goto("/");
  await page.getByText("PCM · Operação", { exact: true }).first().click();
  await page.getByText("Clientes", { exact: true }).click();
  await page
    .getByPlaceholder("Buscar por cliente, cidade, contato, CNPJ ou ID Auvo")
    .fill(clienteNome);
  await page.getByText(clienteNome, { exact: true }).first().click();
  // A Visão 360 é carregada sob demanda (lazy); no dev server da suíte a primeira compilação demora.
  await expect(page.getByRole("navigation", { name: "Áreas do Cliente 360" })).toBeVisible({
    timeout: 90_000,
  });
  await abrirAba360(page, "Preventivas");

  await expect(page.getByRole("heading", { name: "Pendências técnicas" })).toBeVisible({
    timeout: 30_000,
  });
  const quadro = page.getByRole("region", { name: /Pendências de sistema · QD-01/ });
  await expect(quadro.getByRole("heading", { name: /QD-01 · 4 carregada/ })).toBeVisible({
    timeout: 30_000,
  });
  // A Pendência do Cliente B não vaza para a tela do Cliente A.
  await expect(page.getByText("Pendência do Cliente B")).toHaveCount(0);

  // A lista desta fonte mostra a chave da pergunta ("Pergunta p1"), não o texto do questionário
  // congelado — lacuna de leitura registrada para a S2 (origem por linha). Ordem do seed:
  // p1 disjuntor · p2 diagrama · p3 identificação · p4 aterramento.
  const pendencia = (chave: string) =>
    quadro
      .locator(":scope > div")
      .filter({ hasText: `Pergunta ${chave} · aberta` })
      .getByRole("checkbox", { name: "Selecionar pendência para composição" });
  await pendencia("p1").check(); // disjuntor
  await pendencia("p3").check(); // identificação

  const composicao = page.getByRole("region", { name: "Composição do Backlog" });
  await expect(composicao).toContainText("2 selecionada(s)");
  await composicao.getByRole("button", { name: "Compor Backlog" }).click();
  await expect(composicao).toContainText("Composição registrada, sem criar Chamado ou OS.", {
    timeout: 30_000,
  });

  // Banco: 1 composição com exatamente as 2 escolhidas; zero Chamado; nenhuma OS nova.
  expect(
    contar(`select count(*) from pcm.sso_backlog_composicoes where cliente_id='${clienteId}'`),
  ).toBe(1);
  expect(
    contar(`select count(*) from pcm.sso_backlog_pendencias b join pcm.sso_pendencias_tecnicas p
      on p.id=b.pendencia_id where p.cliente_id='${clienteId}'`),
  ).toBe(2);
  expect(
    contar(`select count(*) from pcm.chamados where cliente_id='${clienteId}'`),
    "nenhum Chamado nasce da composição",
  ).toBe(chamadosAntes);
  expect(
    contar(`select count(*) from pcm.ordens_servico where client_id='${clienteId}'`),
    "nenhuma OS nasce da composição",
  ).toBe(osAntes);
  expect(
    contar(`select count(*) from pcm.sso_pendencias_tecnicas p where p.cliente_id='${clienteId}'
      and p.estado='aberta'
      and not exists (select 1 from pcm.sso_backlog_pendencias b where b.pendencia_id=p.id)`),
    "Diagrama e Aterramento continuam Pendências abertas, fora do Backlog",
  ).toBe(2);

  // Tela: a composição aparece na lista de Composições de Backlog do Cliente.
  await expect(page.getByRole("heading", { name: "Composições de Backlog" })).toBeVisible();
  await expect(page.getByText("Nenhuma composição nesta fonte.")).toHaveCount(0);
});
