import assert from "node:assert/strict";
import { test } from "node:test";
import { compararComBaseline, crescimentoDaBaseline, ehArquivoDeProducao, rpcsDoFonte } from "./check-rpcs-sso.mjs";

test("rpcsDoFonte pega literal simples, genérico e os dois lados do ternário", () => {
  const fonte = `
    supabase.schema("pcm").rpc("sso_contexto_vinculo_backlog",{p:1});
    supabase.rpc<Linha[]>('fn_listar_x', {});
    supabase.schema("pcm").rpc(mediado ? "sso_a_mediado" : "sso_a", { x });
    supabase.schema("pcm").rpc(modo === "mediado" ? "sso_b_ingestao" : "sso_b", { x });
    supabase.schema("pcm").rpc(funcao, { x });`;
  assert.deepEqual([...rpcsDoFonte(fonte)].sort(), ["fn_listar_x", "pcm.sso_a", "pcm.sso_a_mediado", "pcm.sso_b", "pcm.sso_b_ingestao", "pcm.sso_contexto_vinculo_backlog"]);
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

test("rpcsDoFonte qualifica pelo schema literal; schema variável ou ausente fica sem schema", () => {
  const fonte = `
    supabase.schema("pcm").rpc("sso_a",{});
    supabase
      .schema('financeiro')
      .rpc("sso_b", {});
    supabase.schema(esquema).rpc("sso_c", {});
    supabase.rpc("sso_d", {});`;
  assert.deepEqual([...rpcsDoFonte(fonte)].sort(), ["financeiro.sso_b", "pcm.sso_a", "sso_c", "sso_d"]);
});

test("crescimentoDaBaseline: PR ⊆ main passa; entrada fora da main reprova", () => {
  const main = { ambiguas: ["a", "b"], semGrant: ["x"] };
  assert.deepEqual(crescimentoDaBaseline({ ambiguas: ["a"], semGrant: [] }, main), { ambiguas: [], semGrant: [] });
  assert.deepEqual(crescimentoDaBaseline({ ambiguas: ["a", "c"], semGrant: ["x", "y"] }, main), { ambiguas: ["c"], semGrant: ["y"] });
});
