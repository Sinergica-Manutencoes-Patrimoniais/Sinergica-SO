import { execFileSync } from "node:child_process";
import { expect, test } from "@playwright/test";

// E01-S193 fatia S4a — OS-01 p.2 (P-04) no ambiente isolado: a OS em Planejamento, ainda sem
// tarefa Auvo, é devolvida a Demanda pelo detalhe da OS no Kanban; a OS é cancelada com motivo e o
// card do Chamado reaparece na coluna Demanda. Rodar só por e2e-infra/rodar-e2e-backlog.sh.

const clienteId = process.env.E2E_BACKLOG_CLIENTE_ID as string;
const container = process.env.E2E_DB_CONTAINER as string;
const ATOR = "e2e00000-0000-4000-8000-000000000001";

function sql(comando: string): string {
  if (!/^[0-9a-f-]{36}$/.test(clienteId)) throw new Error("E2E_BACKLOG_CLIENTE_ID inválido");
  return execFileSync(
    "docker",
    ["exec", "-i", container, "psql", "-U", "postgres", "-d", "postgres", "-At", "-c", comando],
    { encoding: "utf8" },
  )
    .trim()
    .split("\n")[0] as string;
}

test("OS-01 p.2: devolver OS em Planejamento sem Auvo leva o Chamado de volta a Demanda", async ({
  page,
}) => {
  test.setTimeout(240_000);
  const carimbo = Date.now();
  const numeroChamado = `CH-E2E-${carimbo}`;
  const numeroOs = `OS-E2E-${carimbo}`;
  const chamadoId = sql(`insert into pcm.chamados(numero,cliente_id,titulo,origem,status,created_by)
    values ('${numeroChamado}','${clienteId}','Aterramento QD-01 (E2E ${carimbo})','manual','aberto','${ATOR}') returning id`);
  const osId =
    sql(`insert into pcm.ordens_servico(client_id,chamado_id,numero,titulo,categoria,status,created_by)
    values ('${clienteId}','${chamadoId}','${numeroOs}','OS aterramento (E2E ${carimbo})','corretiva','planejamento','${ATOR}') returning id`);
  sql(
    `update pcm.chamados set status='convertido_os', ordem_servico_id='${osId}' where id='${chamadoId}'`,
  );

  await page.goto("/");
  await page.getByText("PCM · Operação", { exact: true }).first().click();
  await page.getByTitle("Chamados", { exact: true }).click();
  await page.getByRole("button", { name: "Kanban" }).click();
  // O card da OS leva o número do Chamado (trigger sso_numero_os_chamado); o título a identifica.
  await page
    .getByRole("button", { name: new RegExp(`OS aterramento \\(E2E ${carimbo}\\)`) })
    .click({ timeout: 60_000 });

  const devolver = page.getByRole("region", { name: "Devolver a Demanda" });
  await devolver.getByLabel("Motivo do adiamento").fill("Cliente pediu para adiar, sem data");
  await devolver.getByRole("checkbox", { name: /Confirmo cancelar esta OS/ }).check();
  await devolver.getByRole("button", { name: "Devolver a Demanda" }).click();
  await expect(devolver).toContainText("O Chamado voltou para Demanda", { timeout: 30_000 });

  expect(sql(`select status from pcm.ordens_servico where id='${osId}'`)).toBe("cancelado");
  expect(sql(`select status from pcm.chamados where id='${chamadoId}'`)).toBe("demanda");
  expect(sql(`select motivo from pcm.sso_devolucoes_os_demanda where os_id='${osId}'`)).toBe(
    "Cliente pediu para adiar, sem data",
  );
  // O card do Chamado volta à coluna Demanda do Kanban.
  await expect(
    page.getByRole("button", { name: new RegExp(`Aterramento QD-01 \\(E2E ${carimbo}\\)`) }),
  ).toBeVisible({ timeout: 60_000 });
});
