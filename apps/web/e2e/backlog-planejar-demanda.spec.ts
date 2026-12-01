import { execFileSync } from "node:child_process";
import { expect, test } from "@playwright/test";

// E01-S193 fatia S3 — OS-01 p.2 / BKL-02 p.1 no ambiente isolado: o Chamado em Demanda (nascido da
// liberação de escopo) é arrastado no Kanban para Planejamento; nasce a OS em Planejamento pelo
// caminho da 1861 (sem RPC nova), o Chamado sai de Demanda, e nada vai ao Auvo.
// Rodar só por e2e-infra/rodar-e2e-backlog.sh.

const clienteId = process.env.E2E_BACKLOG_CLIENTE_ID as string;
const container = process.env.E2E_DB_CONTAINER as string;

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

test("OS-01 p.2: arrastar Chamado em Demanda para Planejamento cria a OS sem enviar ao Auvo", async ({
  page,
}) => {
  test.setTimeout(240_000);
  const carimbo = Date.now();
  const titulo = `Disjuntor QD-01 (E2E ${carimbo})`;
  const numero = `CH-E2E-${carimbo}`;
  const chamadoId = sql(`insert into pcm.chamados(numero,cliente_id,titulo,origem,status,created_by)
    values ('${numero}','${clienteId}','${titulo}','manual','demanda','e2e00000-0000-4000-8000-000000000001')
    returning id`);

  await page.goto("/");
  await page.getByText("PCM · Operação", { exact: true }).first().click();
  await page.getByTitle("Chamados", { exact: true }).click();
  await page.getByRole("button", { name: "Kanban" }).click();
  const card = page.getByText(titulo, { exact: true }).first();
  await expect(card).toBeVisible({ timeout: 60_000 });
  expect(chamadoId).toMatch(/^[0-9a-f-]{36}$/);
  await page
    .getByRole("combobox", { name: `Mover ${numero} para outra fase` })
    .selectOption({ label: "Planejamento" });
  // O Kanban não muda a fase do Chamado sozinho: abre o painel do Chamado com "Criar OS".
  const criar = page.getByRole("region", { name: "Criar OS do Chamado" });
  await expect(criar.getByRole("button", { name: "Criar OS" })).toBeEnabled({ timeout: 60_000 });
  await criar.getByLabel("Título da OS").fill(`OS do ${titulo}`);
  await criar.getByRole("button", { name: "Criar OS" }).click();

  // Banco: 1 OS em Planejamento ligada ao Chamado, sem tarefa Auvo; o Chamado saiu de Demanda.
  await expect
    .poll(() => sql(`select count(*) from pcm.ordens_servico where chamado_id='${chamadoId}'`), {
      timeout: 60_000,
    })
    .toBe("1");
  expect(
    sql(
      `select status || '|' || coalesce(auvo_task_id::text,'sem-auvo') from pcm.ordens_servico where chamado_id='${chamadoId}'`,
    ),
  ).toBe("planejamento|sem-auvo");
  expect(sql(`select status from pcm.chamados where id='${chamadoId}'`)).toBe("convertido_os");
  expect(
    sql(
      `select count(*) from pcm.auvo_sync_outbox where entity='ordens_servico' and row_id in (select id from pcm.ordens_servico where chamado_id='${chamadoId}')`,
    ),
    "nada enfileirado para o Auvo",
  ).toBe("0");
});
