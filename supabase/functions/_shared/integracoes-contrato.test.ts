// E00-S40 (ADR-1711) — testes de CONTRATO: o cliente real de cada integração fala com o stub único
// (scripts/sl/stub-integracoes.mjs) e o teste confere (a) que a resposta da fixture anonimizada é
// entendida pelo cliente e (b) que o pedido gravado em /__calls tem a forma que a API espera, com a
// credencial mascarada. Fixture desatualizada em relação à API real é risco conhecido (ADR-1711).
import { assert, assertEquals, assertRejects } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { criarStub } from "../../../scripts/sl/stub-integracoes.mjs";
import { auvoGet, auvoPatchUmaVez, auvoPost, buildParamFilter } from "./auvo/client.ts";
import { consultarPagamento, criarPagamentoPix, MercadoPagoApiError } from "./mercadopago/client.ts";
import { metaRequestComToken } from "./meta.ts";
import { chamarOpenRouterComUso } from "./openrouter.ts";
import { enviarEmailResend } from "./resend.ts";

type Chamada = { integracao: string; metodo: string; caminho: string; query: Record<string, string>; cabecalhos: Record<string, string>; corpo: unknown };

async function comStub(fn: (stub: { url: string; chamadas: Chamada[] }) => Promise<void>) {
  const stub = await criarStub();
  const antes = { SUPABASE_URL: Deno.env.get("SUPABASE_URL"), INTEGRACOES_STUB_URL: Deno.env.get("INTEGRACOES_STUB_URL") };
  Deno.env.set("SUPABASE_URL", "http://127.0.0.1:54321");
  Deno.env.set("INTEGRACOES_STUB_URL", stub.url);
  try {
    await fn(stub as { url: string; chamadas: Chamada[] });
  } finally {
    for (const [k, v] of Object.entries(antes)) v === undefined ? Deno.env.delete(k) : Deno.env.set(k, v);
    await stub.fechar();
  }
}

const opcoes = { sanitizeOps: false, sanitizeResources: false };

// 1º teste do arquivo: o token do cliente Auvo ainda não está em cache, então o login passa pelo stub.
Deno.test({ name: "Auvo: login + GET de tarefa; apiKey/apiToken e Bearer mascarados no registro", ...opcoes, fn: () => comStub(async ({ chamadas }) => {
  Deno.env.set("AUVO_API_KEY", "chave-que-nao-pode-vazar");
  Deno.env.set("AUVO_USER_TOKEN", "token-que-nao-pode-vazar");
  const tarefa = await auvoGet<{ result: { taskID: number; duration: string; customerId: number } }>("/tasks/900001");
  assertEquals(tarefa.result.taskID, 900001);
  assertEquals(typeof tarefa.result.duration, "string"); // DEF-06: duração vem como texto "HH:MM", não número
  const [login, get] = chamadas;
  assertEquals([login.metodo, login.caminho], ["GET", "/v2/login"]);
  assertEquals(login.query, { apiKey: "***", apiToken: "***" });
  assertEquals([get.metodo, get.caminho, get.cabecalhos.authorization], ["GET", "/v2/tasks/900001", "Bearer ***"]);
  assert(!JSON.stringify(chamadas).includes("nao-pode-vazar"));
})});

Deno.test({ name: "Auvo: tarefa enviada pode ser reencontrada e atualizada pelo mesmo ID", ...opcoes, fn: () => comStub(async ({ chamadas }) => {
  Deno.env.set("AUVO_API_KEY", "k");
  Deno.env.set("AUVO_USER_TOKEN", "t");
  const payload = {
    externalId: "OS-1",
    idUserTo: 702,
    taskDate: "2026-12-02T08:00:00",
    equipmentsId: [803],
  };
  const criada = await auvoPost<{ result: { taskID: number } }>("/tasks/", payload);
  const { taskID } = criada.result;
  assertEquals(taskID, 900002);
  const post = chamadas.find((c) => c.metodo === "POST");
  assertEquals(post?.cabecalhos["content-type"], "application/json");
  assertEquals(post?.corpo, payload);

  type Tarefa = typeof payload & { taskID: number; taskStatus: number };
  const esperada = { ...payload, taskID, taskStatus: 1 };
  const buscar = (externalId: string) =>
    auvoGet<{ result: { entityList: Tarefa[] } }>(
      `/tasks?${buildParamFilter({ externalId })}&page=1&pageSize=10`,
    );
  const ler = () => auvoGet<{ result: Tarefa }>(`/tasks/${taskID}`);
  assertEquals((await ler()).result, esperada);
  assertEquals((await buscar("OS-1")).result.entityList, [esperada]);
  assertEquals((await buscar("OS-2")).result.entityList, []);

  const taskDate = "2026-12-03T08:00:00";
  await auvoPatchUmaVez(`/tasks/${taskID}`, [{ op: "replace", path: "taskDate", value: taskDate }]);
  assertEquals((await ler()).result, { ...esperada, taskDate });
  assertEquals((await buscar("OS-1")).result.entityList, [{ ...esperada, taskDate }]);
})});

const CHAVE_IDEMPOTENCIA = ["lancamento", "123"].join("-"); // montada: o gitleaks lê "key: '…'" como segredo

Deno.test({ name: "Mercado Pago: PIX em reais, idempotência no cabeçalho, QR da resposta lido", ...opcoes, fn: () => comStub(async ({ chamadas }) => {
  const pagamento = await criarPagamentoPix("APP_USR-segredo", {
    idempotencyKey: CHAVE_IDEMPOTENCIA,
    valorCentavos: 15025,
    descricao: "Cobrança fictícia",
    payer: { email: "pagador@exemplo.invalid" },
  });
  assertEquals(pagamento.status, "pending");
  assert(pagamento.point_of_interaction?.transaction_data?.qr_code);
  const post = chamadas[0];
  assertEquals([post.metodo, post.caminho], ["POST", "/v1/payments"]);
  assertEquals(post.cabecalhos["x-idempotency-key"], `${CHAVE_IDEMPOTENCIA}:pix`); // o cliente separa a chave por meio de pagamento
  assertEquals(post.cabecalhos.authorization, "Bearer ***");
  const corpo = post.corpo as { transaction_amount: number; payment_method_id: string };
  assertEquals([corpo.transaction_amount, corpo.payment_method_id], [150.25, "pix"]);
  assertEquals((await consultarPagamento("APP_USR-segredo", "99000001")).status, "approved");
})});

Deno.test({ name: "Mercado Pago: erro programado em /__programar vira MercadoPagoApiError com o status", ...opcoes, fn: () => comStub(async ({ url }) => {
  await fetch(`${url}/__programar`, {
    method: "POST",
    body: JSON.stringify({ integracao: "mercadopago", metodo: "GET", caminho: "^/v1/payments/", status: 503, corpo: { message: "indisponível" } }),
  }).then((r) => r.body?.cancel());
  const erro = console.error;
  console.error = () => {};
  try {
    await assertRejects(() => consultarPagamento("x", "1"), MercadoPagoApiError, "503");
  } finally {
    console.error = erro;
  }
})});

Deno.test({ name: "Resend: e-mail com remetente da configuração; resposta aceita", ...opcoes, fn: () => comStub(async ({ chamadas }) => {
  const db = {
    schema: () => ({
      from: () => ({ select: () => ({ eq: () => ({ maybeSingle: async () => ({ data: { ativo: true, config_publico: { fromEmail: "nao-responda@exemplo.invalid", fromName: "Teste" } } }) }) }) }),
      rpc: async () => ({ data: "re_segredo" }),
    }),
  };
  const r = await enviarEmailResend(db, { to: "destino@exemplo.invalid", subject: "Assunto", html: "<p>oi</p>" });
  assertEquals(r, { sent: true });
  const post = chamadas[0];
  assertEquals([post.metodo, post.caminho, post.cabecalhos.authorization], ["POST", "/emails", "Bearer ***"]);
  assertEquals((post.corpo as { from: string; to: string[] }).from, "Teste <nao-responda@exemplo.invalid>");
})});

Deno.test({ name: "OpenRouter: texto e custo lidos da resposta; modelo e mensagens no pedido", ...opcoes, fn: () => comStub(async ({ chamadas }) => {
  const r = await chamarOpenRouterComUso({ apiKey: "sk-or-segredo", modelo: "stub/modelo", promptSistema: "s", mensagemUsuario: "u" });
  assertEquals(r.texto, "Resposta fictícia do stub.");
  assertEquals(r.uso?.promptTokens, 12);
  const corpo = chamadas[0].corpo as { model: string; messages: { role: string }[] };
  assertEquals([chamadas[0].caminho, corpo.model, corpo.messages.map((m) => m.role).join(",")], ["/api/v1/chat/completions", "stub/modelo", "system,user"]);
})});

Deno.test({ name: "Meta: envio pelo Graph com o token do canal mascarado; message_id lido", ...opcoes, fn: () => comStub(async ({ chamadas }) => {
  const r = await metaRequestComToken("EAAG-segredo", "100000000000009/messages", { method: "POST", body: JSON.stringify({ recipient: { id: "1" } }) }, "v22.0");
  assertEquals(r.message_id, "m_STUB_0001");
  assertEquals([chamadas[0].caminho, chamadas[0].cabecalhos.authorization], ["/v22.0/100000000000009/messages", "Bearer ***"]);
})});
