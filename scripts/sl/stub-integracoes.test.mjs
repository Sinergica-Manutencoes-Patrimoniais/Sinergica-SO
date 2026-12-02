// E00-S40 — o stub em si: registro com credencial mascarada, programação de resposta e recusa do desconhecido.
import assert from "node:assert/strict";
import test from "node:test";
import { criarStub, mascarar } from "./stub-integracoes.mjs";

test("mascarar esconde Authorization e parâmetros de credencial, mantém o resto", () => {
  const r = mascarar({ authorization: "Bearer segredo", "x-idempotency-key": "k", host: "x" }, "/v2/login?apiKey=a&apiToken=b&page=2");
  assert.deepEqual(r.cabecalhos, { authorization: "Bearer ***", "x-idempotency-key": "k" });
  assert.deepEqual(r.query, { apiKey: "***", apiToken: "***", page: "2" });
});

test("fixture, /__calls, /__programar (vezes) e limpeza", async () => {
  const stub = await criarStub();
  try {
    const r1 = await fetch(`${stub.url}/resend/emails`, { method: "POST", body: JSON.stringify({ to: ["a@exemplo.invalid"] }) });
    assert.equal(r1.status, 200);
    assert.deepEqual(await r1.json(), { id: "stub-email-0001" });

    await fetch(`${stub.url}/__programar`, {
      method: "POST",
      body: JSON.stringify({ integracao: "resend", metodo: "POST", caminho: "^/emails$", status: 422, corpo: { erro: "x" }, vezes: 1 }),
    });
    assert.equal((await fetch(`${stub.url}/resend/emails`, { method: "POST" })).status, 422);
    assert.equal((await fetch(`${stub.url}/resend/emails`, { method: "POST" })).status, 200, "programação vale só 1 vez");

    const calls = await (await fetch(`${stub.url}/__calls?integracao=resend`)).json();
    assert.equal(calls.length, 3);
    assert.deepEqual(calls[0].corpo, { to: ["a@exemplo.invalid"] });
    await fetch(`${stub.url}/__calls`, { method: "DELETE" });
    assert.deepEqual(await (await fetch(`${stub.url}/__calls`)).json(), []);
  } finally {
    await stub.fechar();
  }
});

test("integração desconhecida → 404; rota sem fixture → 501 (nunca resposta inventada)", async () => {
  const stub = await criarStub();
  try {
    assert.equal((await fetch(`${stub.url}/stripe/v1/charges`)).status, 404);
    assert.equal((await fetch(`${stub.url}/mercadopago/v1/refunds`, { method: "DELETE" })).status, 501);
  } finally {
    await stub.fechar();
  }
});

test("caderno: Equipment fictício e reagendamento preservam a identidade da tarefa", async () => {
  const stub = await criarStub();
  try {
    const base = `${stub.url}/auvo/v2`;
    const equipamento = await fetch(`${base}/equipments/990300002`);
    assert.equal(equipamento.status, 200);
    assert.deepEqual((await equipamento.json()).result, {
      equipmentId: 990300002,
      identifier: "EXT-TRA",
      name: "Extintores Torre A",
      associatedCustomerId: 990000001,
    });

    const original = {
      externalId: "cade0000-0000-4000-8000-000000051011",
      equipmentId: 990300002,
      idUserTo: 990100002,
      taskDate: "2026-12-02T20:00:00",
    };
    const criada = await fetch(`${base}/tasks`, { method: "POST", body: JSON.stringify(original) });
    assert.equal(criada.status, 201);
    const { taskID } = (await criada.json()).result;
    const reagendada = "2026-12-04T14:30:00";
    const patch = await fetch(`${base}/tasks/${taskID}`, {
      method: "PATCH",
      body: JSON.stringify([{ op: "replace", path: "taskDate", value: reagendada }]),
    });
    assert.equal(patch.status, 200);
    const detalhe = await fetch(`${base}/tasks/${taskID}`);
    assert.deepEqual((await detalhe.json()).result, { ...original, taskStatus: 1, taskDate: reagendada, taskID });
    const filtro = new URLSearchParams({ paramFilter: JSON.stringify({ externalId: original.externalId }) });
    const lista = await fetch(`${base}/tasks?${filtro}`);
    assert.deepEqual((await lista.json()).result.entityList.map((tarefa) => tarefa.taskID), [taskID]);
  } finally {
    await stub.fechar();
  }
});

test("CLI recusa escutar fora de loopback/interface do Docker (0.0.0.0, IP de LAN na faixa 172.16/12)", async () => {
  const { spawnSync } = await import("node:child_process");
  for (const host of ["0.0.0.0", "172.31.255.254", "192.168.0.10"]) {
    const r = spawnSync(process.execPath, [new URL("./stub-integracoes.mjs", import.meta.url).pathname, "--host", host], { encoding: "utf8" });
    assert.equal(r.status, 2, host);
    assert.match(r.stderr, /recusado/);
  }
});
