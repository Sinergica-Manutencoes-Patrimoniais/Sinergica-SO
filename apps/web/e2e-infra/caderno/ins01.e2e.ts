import { type Page, expect, test } from "@playwright/test";
import { abrirAba360, abrirMenuModulo } from "../../e2e/helpers/visao-360";

const api = new URL(process.env.CADERNO_API ?? "http://127.0.0.1:57421").origin;
const achado = "Quadro QD-01 sem identificação dos circuitos";
const diagnostico = "Diagnóstico Inicial — Cliente A (Caderno)";
const cliente = "Cliente A — Condomínio Fictício Aurora (Caderno)";

async function entrar(page: Page, perfil: "inspetor" | "gestor-pcm") {
  await page.goto("/login");
  await page.locator("#email").fill(`caderno-${perfil}@sinergica.invalid`);
  await page.locator("#password").fill("caderno-local-somente");
  const login = page.waitForResponse(
    (resposta) => resposta.url().startsWith(`${api}/auth/v1/token`) && resposta.ok(),
  );
  await page.getByRole("button", { name: "Entrar", exact: true }).click();
  await login;
  await page.getByRole("button", { name: "PCM · Operação" }).first().click();
}

async function rpcPcm(
  page: Page,
  nome: string,
  args: Record<string, string | number | boolean | null>,
) {
  return page.evaluate(
    async ({ caminho, nome, args }) => {
      const { supabase } = await import(caminho);
      const { data, error } = await supabase.schema("pcm").rpc(nome, args);
      return { data, error };
    },
    { caminho: "/src/lib/supabase-client.ts", nome, args },
  );
}

test("INS-01: GUT 4/4/3 sem IA e inconformidade no Backlog de escopo", async ({
  browser,
  context,
  page,
  baseURL,
}, teste) => {
  async function restringirRede(ctx: typeof context) {
    await ctx.route("**/*", (rota) => {
      const url = new URL(rota.request().url());
      if (url.origin !== baseURL && url.origin !== api) return rota.abort();
      return rota.continue();
    });
  }

  await restringirRede(context);
  await context.route("**/functions/v1/pcm-classificar-itens-gutd", (rota) => {
    if (new URL(rota.request().url()).origin !== api) return rota.abort();
    return rota.fulfill({ status: 503, json: { message: "IA indisponível no caderno" } });
  });
  await entrar(page, "inspetor");
  await abrirMenuModulo(page, "Inspeções");

  await page
    .getByPlaceholder("Buscar por cliente ou título…")
    .fill("Diagnóstico Inicial — Cliente A");
  await page.getByText(diagnostico, { exact: true }).first().click();
  const item = page.getByRole("article").filter({ hasText: achado });
  await item.getByRole("button", { name: "Expandir detalhes" }).click();
  await expect(item.getByRole("button", { name: "Abrir chamado" })).toHaveCount(0);
  await item.getByRole("button", { name: "Recolher detalhes" }).click();
  await item.getByRole("checkbox", { name: "Selecionar p/ backlog" }).check();
  const respostaIa = page.waitForResponse(
    (r) => r.url() === `${api}/functions/v1/pcm-classificar-itens-gutd`,
  );
  await page.getByRole("button", { name: "Gerar backlog (1)" }).click();
  expect((await respostaIa).status()).toBe(503);

  const revisao = page.getByRole("dialog", { name: "Revisar antes de gerar backlog" });
  await expect(
    revisao.getByText("A IA não classificou todos os itens.", { exact: false }),
  ).toBeVisible();
  await expect(revisao.getByLabel("Gravidade")).toHaveValue("4");
  await expect(revisao.getByLabel("Urgência")).toHaveValue("4");
  await expect(revisao.getByLabel("Tendência")).toHaveValue("3");
  const confirmar = revisao.getByRole("button", { name: "Gerar backlog (1)" });
  await expect(confirmar).toBeDisabled();
  await revisao.getByRole("button", { name: "QD-01", exact: true }).click();
  await expect(confirmar).toBeEnabled();
  await page.screenshot({ path: teste.outputPath("01-revisao-gut-preservado.png") });

  const registro = page.waitForResponse(
    (r) => r.url() === `${api}/rest/v1/rpc/sso_gerar_backlog_inspecao`,
  );
  await confirmar.click();
  const recibo = await registro;
  expect(recibo.ok()).toBe(true);
  const [{ pendenciaId }] = (await recibo.json()) as [{ pendenciaId: string }];
  await expect(revisao).toBeHidden();
  await expect(item.getByText("No backlog", { exact: true })).toBeVisible();
  await page.screenshot({ path: teste.outputPath("02-inspecao-encaminhada.png") });

  const gestor = await browser.newContext({ baseURL });
  try {
    await restringirRede(gestor);
    const pcm = await gestor.newPage();
    await entrar(pcm, "gestor-pcm");
    await abrirMenuModulo(pcm, "Clientes");
    await pcm
      .getByPlaceholder("Buscar por cliente, cidade, contato, CNPJ ou ID Auvo")
      .fill(cliente);
    await pcm.getByText(cliente, { exact: true }).first().click();
    await abrirAba360(pcm, "Preventivas");

    const pendencias = pcm.getByRole("region", { name: /Pendências de sistema · QD-01/ });
    const pendencia = pendencias.getByText(achado, { exact: false });
    await expect(pendencia).toBeVisible();
    await pendencia.scrollIntoViewIfNeeded();
    await pcm.screenshot({ path: teste.outputPath("03-pendencia-na-visao-360.png") });
    const composicoes = pcm.getByRole("heading", { name: "Composições de Backlog" });
    await expect(composicoes).toBeVisible();
    await composicoes.scrollIntoViewIfNeeded();
    await expect(pcm.getByText("1 pendência(s) · GUTD 3.67", { exact: false })).toBeVisible();
    await pcm.screenshot({ path: teste.outputPath("04-item-de-backlog.png") });

    // A decisão e o diagnóstico operam sobre a Pendência real criada pela UI. As rotas
    // de evidência vindas de retorno precisam responder sem simular uma origem preventiva.
    const ficha = pendencias
      .locator(":scope > div")
      .filter({ has: pcm.getByText(achado, { exact: false }) });
    await expect(ficha.getByText(/Parcela não vinculada; OS não atribuída/)).toBeVisible();
    await ficha.getByRole("button", { name: "Ver evidências de origem" }).click();
    await expect(ficha.getByText("Nenhuma foto privada registrada nesta fonte.")).toBeVisible();
    await pcm.screenshot({ path: teste.outputPath("05-foto-origem-sem-retorno.png") });

    const fonte = { p_pendencia_id: pendenciaId };
    const decisao = await rpcPcm(pcm, "sso_decidir_pendencia", {
      ...fonte,
      p_request_id: crypto.randomUUID(),
      p_revision: 1,
      p_decisao: "risco_aceito",
      p_motivo: "Decisão fictícia para o reteste",
    });
    expect(decisao).toMatchObject({
      error: null,
      data: { pendenciaId, estado: "risco_aceito", revision: 2 },
    });
    const diagnosticoPcm = await rpcPcm(pcm, "sso_diagnostico_resolucao_pendencia", fonte);
    expect(diagnosticoPcm).toMatchObject({
      error: null,
      data: {
        pendenciaId,
        estado: "risco_aceito",
        revision: 2,
        parcelaVinculada: false,
        osAtribuida: false,
        osFinalizada: false,
      },
    });
    const reaberta = await rpcPcm(pcm, "sso_decidir_pendencia", {
      ...fonte,
      p_request_id: crypto.randomUUID(),
      p_revision: 2,
      p_decisao: "reaberta",
      p_motivo: "Reabertura fictícia para verificar a resolução",
    });
    expect(reaberta).toMatchObject({
      error: null,
      data: { pendenciaId, estado: "aberta", revision: 3 },
    });

    const contexto = await rpcPcm(pcm, "sso_registrar_contexto_pendencia", {
      ...fonte,
      p_request_id: crypto.randomUUID(),
      p_revision: 3,
      p_norma: null,
      p_condicao: "Identificar o circuito",
      p_motivo: "Condição fictícia verificada em campo",
    });
    expect(contexto).toMatchObject({ error: null, data: { pendenciaId, revision: 4 } });
    const evidencias = await rpcPcm(pcm, "sso_listar_evidencias_resolucao", {
      ...fonte,
      p_revision: 4,
      p_apos: null,
      p_limite: 20,
    });
    expect(evidencias).toMatchObject({ error: null, data: [] });

    const evidenciaId = crypto.randomUUID();
    const resolucao = {
      ...fonte,
      p_revision: 4,
      p_contexto_revision: 4,
      p_evidencia_id: evidenciaId,
      p_atestacao: "Atestação fictícia",
      p_motivo: "Resolução sem evidência vinculada",
    };
    const humana = await rpcPcm(pcm, "sso_resolver_pendencia_humana_v2", {
      ...resolucao,
      p_request_id: crypto.randomUUID(),
      p_atesta_condicao: true,
    });
    expect(humana.error).toMatchObject({ code: "23514", message: "evidencia_indisponivel" });
    const manual = await rpcPcm(pcm, "sso_resolver_pendencia_foto_manual", {
      ...resolucao,
      p_request_id: crypto.randomUUID(),
      p_confirma: true,
    });
    expect(manual.error).toMatchObject({ code: "23514", message: "evidencia_indisponivel" });
    const foto = await rpcPcm(pcm, "sso_decisao_foto_origem_mediada", {
      ...fonte,
      p_ator_id: "cade0000-0000-4000-8000-000000000002",
      p_cliente_id: "cade0000-0000-4000-8000-00000000c00a",
      p_evidencia_id: evidenciaId,
    });
    expect(foto.error).toMatchObject({ code: "42501", message: "evidencia_indisponivel" });
    const apos = await rpcPcm(pcm, "sso_diagnostico_resolucao_pendencia", fonte);
    expect(apos).toMatchObject({
      error: null,
      data: { pendenciaId, estado: "aberta", revision: 4 },
    });

    await teste.attach("pendencia-origem-inspecao.json", {
      body: JSON.stringify(
        { decisao, diagnosticoPcm, reaberta, contexto, evidencias, humana, manual, foto, apos },
        null,
        2,
      ),
      contentType: "application/json",
    });
  } finally {
    await gestor.close();
  }
});
