// E00-S41 — decisões do nível c que não precisam de Docker.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import { DESLOCAMENTO, excluir, LIMITES, lerGates, MASSAS, PROJETO } from "./e2e.mjs";

test("enxuto: nunca sobe studio/realtime/logflare…; edge-runtime só com --edge", () => {
  const sem = excluir({ edge: false }).split(",");
  for (const s of ["studio", "realtime", "logflare", "vector", "supavisor", "imgproxy", "postgres-meta", "edge-runtime"]) assert.ok(sem.includes(s), s);
  assert.ok(!excluir({ edge: true }).split(",").includes("edge-runtime"));
});

test("toda peça que sobe tem limite de memória e CPU", () => {
  for (const s of ["supabase_db", "supabase_kong", "supabase_auth", "supabase_rest", "supabase_storage", "supabase_inbucket", "supabase_edge_runtime"]) {
    assert.match(LIMITES[s]?.memoria ?? "", /^\d+m$/, s);
    assert.ok(Number(LIMITES[s]?.cpus) > 0, s);
  }
});

test("projeto e portas próprios: não colide com o caderno (574xx) nem com o nível b (573xx)", () => {
  assert.equal(PROJETO, "sl-e2e-sinergica");
  assert.equal(55322 + DESLOCAMENTO, 57522);
});

test("massas apontam para arquivos que existem e exigem a opção de seed de cada uma", () => {
  for (const [nome, m] of Object.entries(MASSAS)) {
    const sql = readFileSync(new URL(`../../${m.arquivo}`, import.meta.url), "utf8");
    assert.ok(sql.includes(m.opcao), `${nome}: ${m.arquivo} não confere ${m.opcao}`);
  }
});

test("lerGates ignora comentário e linha vazia (formato dos .gates do caderno)", () => {
  assert.deepEqual(lerGates("# rodada\nconfig.gate_a\n\n  config.gate_b  # nota\n"), ["config.gate_a", "config.gate_b"]);
  const rodada = readFileSync(new URL("../../apps/web/e2e-infra/caderno/jornadas/rodada.gates", import.meta.url), "utf8");
  assert.ok(lerGates(rodada).length > 0);
});
