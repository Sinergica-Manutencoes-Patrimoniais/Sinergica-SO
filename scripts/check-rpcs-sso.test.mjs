import assert from "node:assert/strict";
import { test } from "node:test";
import { compararComBaseline, ehArquivoDeProducao, rpcsDoFonte } from "./check-rpcs-sso.mjs";

test("rpcsDoFonte pega literal simples, genérico e os dois lados do ternário", () => {
  const fonte = `
    supabase.schema("pcm").rpc("sso_contexto_vinculo_backlog",{p:1});
    supabase.rpc<Linha[]>('fn_listar_x', {});
    supabase.schema("pcm").rpc(mediado ? "sso_a_mediado" : "sso_a", { x });
    supabase.schema("pcm").rpc(modo === "mediado" ? "sso_b_ingestao" : "sso_b", { x });
    supabase.schema("pcm").rpc(funcao, { x });`;
  assert.deepEqual([...rpcsDoFonte(fonte)].sort(), ["fn_listar_x", "sso_a", "sso_a_mediado", "sso_b", "sso_b_ingestao", "sso_contexto_vinculo_backlog"]);
});

test("rpcsDoFonte não confunde literal comparado com nome de função", () => {
  assert.deepEqual([...rpcsDoFonte(`x.rpc(c.origem !== "backlog" ? "sso_c" : "sso_d")`)].sort(), ["sso_c", "sso_d"]);
  assert.deepEqual([...rpcsDoFonte(`x.rpc("visita" === tipo ? "sso_e" : "sso_f")`)].sort(), ["sso_e", "sso_f"]);
});

test("ehArquivoDeProducao ignora testes e mocks", () => {
  assert.equal(ehArquivoDeProducao("apps/web/src/features/pcm/x.ts"), true);
  assert.equal(ehArquivoDeProducao("apps/web/src/features/pcm/X.tsx"), true);
  assert.equal(ehArquivoDeProducao("apps/web/src/features/pcm/X.test.tsx"), false);
  assert.equal(ehArquivoDeProducao("apps/web/src/features/pcm/__tests__/x.ts"), false);
  assert.equal(ehArquivoDeProducao("apps/web/src/features/pcm/x.css"), false);
});

test("compararComBaseline: nova reprova, resolvida também (baseline só encolhe)", () => {
  assert.deepEqual(compararComBaseline(["a", "b"], ["a", "b"]), { novas: [], resolvidas: [] });
  assert.deepEqual(compararComBaseline(["a", "c"], ["a", "b"]), { novas: ["c"], resolvidas: ["b"] });
});
