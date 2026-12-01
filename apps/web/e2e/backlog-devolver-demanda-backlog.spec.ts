import { execFileSync } from "node:child_process";
import { type Page, expect, test } from "@playwright/test";
import { abrirAba360 } from "./helpers/visao-360";

// E01-S193 fatia S4b (T6, BKL-02 p.2) no ambiente isolado: liberar parte do Item de Backlog →
// Chamado em Demanda → "Devolver ao Backlog" no card do Kanban → a Pendência volta ao Item
// ORIGINAL → liberar de novo. Contraprova: outra Pendência liberada num segundo Chamado, que NÃO é
// devolvido, continua fora do Item. Massa: Cliente C do e2e-infra/seed-backlog-e2e.sql (QD-02 com
// 3 Pendências já compostas). Rodar só por e2e-infra/rodar-e2e-backlog.sh.

const container = process.env.E2E_DB_CONTAINER as string;

function sql(comando: string): string {
  return execFileSync(
    "docker",
    ["exec", "-i", container, "psql", "-U", "postgres", "-d", "postgres", "-At", "-c", comando],
    { encoding: "utf8" },
  )
    .trim()
    .split("\n")[0] as string;
}
const uuid = (v: string) => {
  if (!/^[0-9a-f-]{36}$/.test(v)) throw new Error(`uuid inválido: ${v}`);
  return v;
};

async function abrirComposicoes(page: Page, clienteNome: string) {
  await page.goto("/");
  await page.getByText("PCM · Operação", { exact: true }).first().click();
  await page.getByText("Clientes", { exact: true }).click();
  await page
    .getByPlaceholder("Buscar por cliente, cidade, contato, CNPJ ou ID Auvo")
    .fill(clienteNome);
  await page.getByText(clienteNome, { exact: true }).first().click();
  await expect(page.getByRole("navigation", { name: "Áreas do Cliente 360" })).toBeVisible({
    timeout: 90_000,
  });
  await abrirAba360(page, "Preventivas");
  await expect(page.getByRole("heading", { name: "Composições de Backlog" })).toBeVisible({
    timeout: 30_000,
  });
}

/** Libera, pela tela, as Pendências de chave `chaves` do Item que hoje tem `total` Pendências. */
async function liberar(page: Page, total: number, chaves: string[], titulo: string) {
  const item = page
    .getByRole("article")
    .filter({ hasText: `${total} pendência(s)` })
    .filter({ has: page.getByRole("region", { name: "Liberar escopo" }) })
    .first();
  const form = item.getByRole("region", { name: "Liberar escopo" });
  for (const chave of chaves) {
    // A pergunta aparece como chave (p1) ou como texto do questionário (PR #167): aceita os dois.
    await form.getByRole("checkbox", { name: new RegExp(`^Liberar (${chave}) ·`) }).check({
      timeout: 30_000,
    });
  }
  await form.getByLabel("Título do Chamado").fill(titulo);
  await form.getByLabel("Motivo da liberação").fill("PCM escolheu liberar");
  await form.getByRole("checkbox", { name: /Confirmo a liberação/ }).check();
  await form.getByRole("button", { name: "Liberar escopo" }).click();
  // A confirmação na tela se perde: o form é remontado quando a revisão do Item muda (achado da
  // S2, registrado no PR). A prova é o banco: o Chamado nasceu em Demanda.
  await expect
    .poll(() => sql(`select status from pcm.chamados where titulo='${titulo}'`), {
      timeout: 30_000,
    })
    .toBe("demanda");
}

test("BKL-02 p.2: devolver o Chamado em Demanda ao Backlog leva a Pendência ao Item original e permite liberar de novo", async ({
  page,
}) => {
  test.setTimeout(300_000);
  const linha = sql(
    `select id || '|' || nome from pcm.clientes where nome like 'Cliente C Backlog S4b (E2E %' order by created_at desc limit 1`,
  );
  const clienteId = uuid(linha.split("|")[0] as string);
  const clienteNome = linha.slice(37);
  const item = uuid(
    sql(
      `select id from pcm.sso_backlog_composicoes where cliente_id='${clienteId}' order by criado_em limit 1`,
    ),
  );
  const pend = (chave: string) =>
    uuid(
      sql(
        `select id from pcm.sso_pendencias_tecnicas where cliente_id='${clienteId}' and pergunta='${chave}'`,
      ),
    );
  const [p1, p2, p3] = ["p1", "p2", "p3"].map(pend) as [string, string, string];
  const noItem = (p: string) =>
    sql(
      `select count(*) from pcm.sso_backlog_pendencias where composicao_id='${item}' and pendencia_id='${p}'`,
    );
  const ativas = (p: string) =>
    sql(
      `select count(*) from pcm.sso_backlog_parcelas where pendencia_id='${p}' and devolvida_em is null`,
    );
  const carimbo = Date.now();
  const tituloA = `Barramento (E2E ${carimbo})`;
  const tituloB = `Tampa (E2E ${carimbo})`;
  const tituloC = `Barramento de novo (E2E ${carimbo})`;

  // 1) Liberar p1 (Chamado A) e p2 (Chamado B), cada um em Demanda.
  await abrirComposicoes(page, clienteNome);
  await liberar(page, 3, ["p1|Barramento oxidado"], tituloA);
  await page.reload();
  await abrirComposicoes(page, clienteNome);
  await liberar(page, 2, ["p2|Tampa do quadro sem fecho"], tituloB);
  const chamadoA = uuid(sql(`select id from pcm.chamados where titulo='${tituloA}'`));
  const chamadoB = uuid(sql(`select id from pcm.chamados where titulo='${tituloB}'`));
  expect(sql(`select status from pcm.chamados where id='${chamadoA}'`)).toBe("demanda");
  expect([noItem(p1), ativas(p1)], "p1 saiu do Item para o Chamado A").toEqual(["0", "1"]);

  // 2) Kanban → card do Chamado A → Devolver ao Backlog.
  await page.goto("/");
  await page.getByText("PCM · Operação", { exact: true }).first().click();
  await page.getByTitle("Chamados", { exact: true }).click();
  await page.getByRole("button", { name: "Kanban" }).click();
  await page
    .getByRole("button", { name: new RegExp(tituloA.replace(/[()]/g, "\\$&")) })
    .first()
    .click({ timeout: 60_000 });
  const devolver = page.getByRole("region", { name: "Devolver ao Backlog" });
  await devolver.getByLabel("Motivo da devolução").fill("Cliente adiou sem data");
  await devolver.getByRole("checkbox", { name: /Confirmo devolver o escopo/ }).check();
  await devolver.getByRole("button", { name: "Devolver ao Backlog" }).click();
  await expect(devolver).toContainText("de volta ao Item de Backlog original", { timeout: 30_000 });

  // Banco: p1 de volta ao Item ORIGINAL, Chamado A cancelado com motivo, parcela devolvida.
  expect([noItem(p1), ativas(p1)], "p1 de volta ao Item original").toEqual(["1", "0"]);
  expect(
    sql(
      `select status || '|' || cancelamento_justificativa from pcm.chamados where id='${chamadoA}'`,
    ),
  ).toBe("cancelado|devolvido_backlog: Cliente adiou sem data");
  expect(
    sql(
      `select count(*) from pcm.sso_backlog_parcelas where pendencia_id='${p1}' and devolvida_em is not null`,
    ),
  ).toBe("1");
  // Contraprova: o Chamado B não foi devolvido — p2 continua em uso, fora do Item.
  expect(sql(`select status from pcm.chamados where id='${chamadoB}'`)).toBe("demanda");
  expect([noItem(p2), ativas(p2)], "p2 segue no Chamado B").toEqual(["0", "1"]);
  expect(noItem(p3), "p3 nunca saiu").toBe("1");

  // 3) Tela: o Item mostra de onde o escopo voltou; liberar p1 de novo.
  await abrirComposicoes(page, clienteNome);
  await expect(page.getByText(/Voltou do Chamado .*: Cliente adiou sem data/).first()).toBeVisible({
    timeout: 30_000,
  });
  await liberar(page, 2, ["p1|Barramento oxidado"], tituloC);
  const chamadoC = uuid(sql(`select id from pcm.chamados where titulo='${tituloC}'`));
  expect(sql(`select status from pcm.chamados where id='${chamadoC}'`)).toBe("demanda");
  expect(
    sql(
      `select count(*) || '/' || count(*) filter (where devolvida_em is null) from pcm.sso_backlog_parcelas where pendencia_id='${p1}'`,
    ),
    "p1: 1 vínculo devolvido + 1 ativo no Chamado novo",
  ).toBe("2/1");
  expect(
    sql(
      `select count(*) from pcm.ordens_servico where client_id='${clienteId}' and chamado_id is not null`,
    ),
    "nenhuma OS nasce de liberar/devolver",
  ).toBe("0");
});
