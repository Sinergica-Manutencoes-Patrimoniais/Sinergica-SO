import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { buscarTaskAuvoPorExternalId, extrairTaskIdAuvo, montarPayloadTaskAuvo } from "./index.ts";

Deno.test("montarPayloadTaskAuvo — envia tipo e alvo com nomes do contrato Auvo", () => {
  assertEquals(
    montarPayloadTaskAuvo({
      externalId: "os-1",
      customerId: 2,
      taskType: 3,
      priority: 1,
      orientation: "Inspecionar",
      equipmentId: 9,
    }),
    {
      externalId: "os-1",
      customerId: 2,
      taskType: 3,
      priority: 1,
      orientation: "Inspecionar",
      equipmentsId: [9],
    },
  );
});

Deno.test("extrairTaskIdAuvo — lê taskID em result array", () => {
  assertEquals(extrairTaskIdAuvo({ result: [{ taskID: 80612378 }] }), 80612378);
});

Deno.test("busca de tarefa — lê a coleção paginada do GET /tasks e exige externalId exato", async () => {
  // https://developer.auvo.com.br/openapi/api-reference/tarefas/retrieve-a-list-of-tasks
  const outra = { taskID: 23, externalId: "outra-os" };
  const tarefa = { taskID: 24, externalId: "os-1" };
  const resposta = {
    result: {
      entityList: [outra, tarefa],
      pagedSearchReturnData: { order: 0, pageSize: 10, page: 1, totalItems: 2 },
      links: [],
    },
  };
  const consultar = (caminho: string) => {
    const url = new URL(caminho, "https://api.auvo.com.br");
    assertEquals(url.pathname, "/tasks");
    assertEquals(JSON.parse(url.searchParams.get("paramFilter")!), { externalId: "os-1" });
    return Promise.resolve(resposta);
  };
  assertEquals(await buscarTaskAuvoPorExternalId("os-1", consultar), tarefa);
  assertEquals(
    await buscarTaskAuvoPorExternalId("os-2", () => Promise.resolve(resposta)),
    undefined,
  );
  assertEquals(
    await buscarTaskAuvoPorExternalId("os-1", () => Promise.resolve({ result: [tarefa] })),
    tarefa,
  );
});
