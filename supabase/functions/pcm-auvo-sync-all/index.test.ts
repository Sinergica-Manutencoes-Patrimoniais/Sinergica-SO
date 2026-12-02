// Testes de `runSyncAll` contra um `Caller` stub — sem fetch real, sem env vars. Cobre AC-1/AC-3
// de specs/E01-S37-botao-sincronizar-auvo/spec.md + as etapas de E01-S52/S54-S56/S58
// (deleted-tasks, gps e support-pull) + E01-S62 (orçamento por etapa e clientes antes do
// tasks-import — incidente 2026-07-13: tickets lento matava o worker antes do tasks-import).

import { assertEquals, assertRejects } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { type Caller, makeSupabaseCaller, runSyncAll } from "./index.ts";

const ETAPAS_FIXAS = 5; // tasks-import + deleted-tasks + gps + questionnaires + expenses
// E03-S11: "satisfactions" saiu das etapas fixas — a Sinérgica não usa a pesquisa de satisfação
// do Auvo (migration 0201). pcm-auvo-support-pull agora só aceita questionnaires/expenses.

Deno.test("runSyncAll — chama pull para cada entidade + etapas fixas, tudo ok; clientes vem primeiro", async () => {
  const chamadas: Array<{ path: string; body?: unknown }> = [];
  const caller: Caller = (path, body) => {
    chamadas.push({ path, body });
    return Promise.resolve({ ok: true });
  };

  const resultado = await runSyncAll(["funcionarios", "clientes"], caller);

  assertEquals(resultado.ok, true);
  assertEquals(resultado.results.length, 2 + ETAPAS_FIXAS);
  // clientes É a primeira chamada (dependência do tasks-import); o resto dispara em paralelo na
  // ordem de criação das promises.
  assertEquals(chamadas[0], { path: "pcm-auvo-pull", body: { entity: "clientes" } });
  assertEquals(chamadas.slice(1), [
    { path: "pcm-auvo-pull", body: { entity: "funcionarios" } },
    { path: "pcm-auvo-tasks-import", body: undefined },
    { path: "pcm-auvo-deleted-tasks-sync", body: undefined },
    { path: "pcm-auvo-gps-pull", body: undefined },
    { path: "pcm-auvo-support-pull", body: { resource: "questionnaires" } },
    { path: "pcm-auvo-support-pull", body: { resource: "expenses" } },
  ]);
  // Ordem estável do resultado: clientes, demais pulls, etapas fixas.
  assertEquals(resultado.results.map((r) => r.step), [
    "pull:clientes",
    "pull:funcionarios",
    "tasks-import",
    "deleted-tasks",
    "gps",
    "questionnaires",
    "expenses",
  ]);
});

Deno.test("runSyncAll — falha de UMA entidade não aborta as demais (AC-3)", async () => {
  const caller: Caller = (path, body) => {
    const entity = (body as { entity?: string } | undefined)?.entity;
    if (entity === "clientes") return Promise.reject(new Error("Auvo 500: erro simulado"));
    return Promise.resolve({ ok: true });
  };

  const resultado = await runSyncAll(["funcionarios", "clientes", "servicos"], caller);

  assertEquals(resultado.ok, false); // agregado reflete a falha
  assertEquals(resultado.results.length, 3 + ETAPAS_FIXAS); // nenhum step pulado
  const falhaClientes = resultado.results.find((r) => r.step === "pull:clientes");
  assertEquals(falhaClientes?.ok, false);
  assertEquals(falhaClientes?.error, "Auvo 500: erro simulado");
  const okFuncionarios = resultado.results.find((r) => r.step === "pull:funcionarios");
  assertEquals(okFuncionarios?.ok, true);
  const okServicos = resultado.results.find((r) => r.step === "pull:servicos");
  assertEquals(okServicos?.ok, true);
  // clientes falhou, mas tasks-import RODA mesmo assim (tarefa sem cliente resolvido fica pra
  // próxima rodada — comportamento já tolerado pelo próprio tasks-import).
  const okTasksImport = resultado.results.find((r) => r.step === "tasks-import");
  assertEquals(okTasksImport?.ok, true);
});

Deno.test("runSyncAll — falha das etapas novas (gps/support) fica isolada e nomeada", async () => {
  const caller: Caller = (path, body) => {
    if (path === "pcm-auvo-gps-pull") return Promise.reject(new Error("GPS 500 simulado"));
    const resource = (body as { resource?: string } | undefined)?.resource;
    if (path === "pcm-auvo-support-pull" && resource === "expenses") {
      return Promise.reject(new Error("Expenses 500 simulado"));
    }
    return Promise.resolve({ ok: true });
  };

  const resultado = await runSyncAll(["funcionarios"], caller);

  assertEquals(resultado.ok, false);
  assertEquals(resultado.results.length, 1 + ETAPAS_FIXAS);
  assertEquals(resultado.results.find((r) => r.step === "gps")?.ok, false);
  assertEquals(resultado.results.find((r) => r.step === "gps")?.error, "GPS 500 simulado");
  assertEquals(resultado.results.find((r) => r.step === "expenses")?.ok, false);
  assertEquals(resultado.results.find((r) => r.step === "questionnaires")?.ok, true);
  assertEquals(resultado.results.find((r) => r.step === "pull:funcionarios")?.ok, true);
});

Deno.test("runSyncAll — lista de entidades vazia roda só as etapas fixas", async () => {
  const chamadas: string[] = [];
  const caller: Caller = (path) => {
    chamadas.push(path);
    return Promise.resolve({ ok: true });
  };

  const resultado = await runSyncAll([], caller);

  assertEquals(resultado.ok, true);
  assertEquals(chamadas, [
    "pcm-auvo-tasks-import",
    "pcm-auvo-deleted-tasks-sync",
    "pcm-auvo-gps-pull",
    "pcm-auvo-support-pull",
    "pcm-auvo-support-pull",
  ]);
});

Deno.test("runSyncAll — repassa tasksImportBody pro tasks-import e pro deleted-tasks (backfill em fatias)", async () => {
  const chamadas: Array<{ path: string; body?: unknown }> = [];
  const caller: Caller = (path, body) => {
    chamadas.push({ path, body });
    return Promise.resolve({ ok: true });
  };

  const janela = { startDate: "2026-01-01T00:00:00", endDate: "2026-01-15T00:00:00" };
  await runSyncAll([], caller, janela);

  assertEquals(chamadas[0], { path: "pcm-auvo-tasks-import", body: janela });
  assertEquals(chamadas[1], { path: "pcm-auvo-deleted-tasks-sync", body: janela });
});

Deno.test("runSyncAll — cada etapa recebe orçamento de tempo próprio (E01-S62)", async () => {
  const orcamentos = new Map<string, number | undefined>();
  const caller: Caller = (path, body, opts) => {
    const entity = (body as { entity?: string } | undefined)?.entity;
    orcamentos.set(entity ? `pull:${entity}` : path, opts?.timeoutMs);
    return Promise.resolve({ ok: true });
  };

  await runSyncAll(["clientes", "tickets"], caller);

  assertEquals(orcamentos.get("pull:clientes"), 30_000);
  assertEquals(orcamentos.get("pull:tickets"), 60_000);
  assertEquals(orcamentos.get("pcm-auvo-tasks-import"), 90_000);
  assertEquals(orcamentos.get("pcm-auvo-deleted-tasks-sync"), 45_000);
  assertEquals(orcamentos.get("pcm-auvo-gps-pull"), 45_000);
  assertEquals(orcamentos.get("pcm-auvo-support-pull"), 45_000);
});

Deno.test("makeSupabaseCaller — aborta no orçamento e devolve erro honesto (E01-S62)", async () => {
  // fetch stub que nunca resolve por conta própria — só rejeita quando o signal aborta,
  // simulando uma etapa lenta (ex.: pull de tickets a ~150s).
  const fetchLento: typeof fetch = (_input, init) =>
    new Promise((_resolve, reject) => {
      init?.signal?.addEventListener("abort", () => {
        reject(new DOMException("The signal has been aborted", "AbortError"));
      });
    });

  const caller = makeSupabaseCaller("https://exemplo.supabase.co", "chave", fetchLento);
  await assertRejects(
    () => caller("pcm-auvo-pull", { entity: "tickets" }, { timeoutMs: 20 }),
    Error,
    "orçamento de 0s",
  );
});

Deno.test("makeSupabaseCaller — etapa desabilitada não conta como sincronização manual concluída", async () => {
  const fetchSemCredenciais: typeof fetch = () => Promise.resolve(
    Response.json({ estado: "desabilitado", motivo: "credenciais_auvo_ausentes" }),
  );
  const caller = makeSupabaseCaller("https://exemplo.supabase.co", "chave", fetchSemCredenciais);
  await assertRejects(
    () => caller("pcm-auvo-pull", { entity: "tickets" }),
    Error,
    "Credenciais do Auvo ausentes",
  );
});
