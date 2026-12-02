import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { atender } from "./index.ts";

const pedido = {
  versao: "v1",
  acao: "levantamento.criar_lote",
  requestId: "00000000-0000-4000-8000-000000000001",
  clienteId: "00000000-0000-4000-8000-000000000002",
  payload: {
    origem: "auvo",
    chaveOrigem: "levantamento-teste",
    linhas: [{ chave: "a1", tipo: "area", atributos: { nome: "Área de teste" } }],
  },
};

function requisicao(): Request {
  return new Request("http://localhost/pcm-api-dominio", {
    method: "POST",
    body: JSON.stringify(pedido),
  });
}

Deno.test("INT-01 recebe lote na RPC manual e repassa a origem declarada", async () => {
  const chamadas: unknown[] = [];
  const recibo = { aggregateId: "lote-teste", requestId: pedido.requestId };
  const resposta = await atender(requisicao(), {
    requireAuth: () => Promise.resolve(chamadas.push("autenticou")),
    criarCliente: () => ({
      schema: (schema) => ({
        rpc: (nome, parametros) => {
          chamadas.push({ schema, nome, parametros });
          return Promise.resolve({ data: recibo, error: null });
        },
      }),
    }),
  });

  assertEquals(resposta.status, 200);
  assertEquals(await resposta.json(), recibo);
  assertEquals(chamadas, ["autenticou", {
    schema: "pcm",
    nome: "sso_receber_levantamento_manual",
    parametros: {
      p_request_id: pedido.requestId,
      p_cliente_id: pedido.clienteId,
      p_origem_declarada: pedido.payload.origem,
      p_chave_origem: pedido.payload.chaveOrigem,
      p_linhas: pedido.payload.linhas,
    },
  }]);
});

for (const [code, message, status] of [
  ["55000", "recepcao_cancelada", 409],
  ["55P03", "autorizacao_em_alteracao", 503],
  ["25001", "isolamento_nao_suportado", 503],
] as const) {
  Deno.test(`INT-01 traduz SQLSTATE ${code} em HTTP ${status}`, async () => {
    const resposta = await atender(requisicao(), {
      requireAuth: () => Promise.resolve(),
      criarCliente: () => ({
        schema: () => ({
          rpc: () => Promise.resolve({ data: null, error: { code, message } }),
        }),
      }),
    });

    assertEquals(resposta.status, status);
    assertEquals(resposta.headers.get("content-type"), "application/problem+json");
    const problema = await resposta.json();
    assertEquals(problema.status, status);
    assertEquals(problema.detail.includes(message), false);
  });
}
