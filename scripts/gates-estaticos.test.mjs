// E00-S35 — o seletor do pre-push: roda o gate quando o diff toca a área dele, pula quando não.
import assert from "node:assert/strict";
import test from "node:test";
import { alvosDeno, GATES, selecionar } from "./gates-estaticos.mjs";

const ids = (gates) => gates.map((g) => g.id).sort();
const SEMPRE = ids(GATES.filter((g) => g.quando === null));

test("diff só em docs roda os gates de sempre + mermaid, pula design e migrations", () => {
  const { rodar, pular, testesDeScripts } = selecionar(["docs/STATE.md"]);
  assert.deepEqual(ids(rodar), [...SEMPRE, "validate-mermaid"].sort());
  assert.ok(ids(pular).includes("tokens-cor"));
  assert.ok(ids(pular).includes("lint-migrations"));
  assert.equal(testesDeScripts, false);
});

test("diff no front liga os 9 gates de design, data civil e flags", () => {
  const { rodar } = selecionar(["apps/web/src/features/pcm/interfaces/Tela.tsx"]);
  for (const id of ["tokens-cor", "primitivas", "div-clicavel", "data-civil", "flags-declaradas"]) {
    assert.ok(ids(rodar).includes(id), id);
  }
  assert.ok(!ids(rodar).includes("revogacao-coberta"));
});

test("diff em migration liga revogação e lint-migrations, não o design", () => {
  const { rodar } = selecionar(["supabase/migrations/1927_E00-S34_x.sql"]);
  assert.ok(ids(rodar).includes("revogacao-coberta"));
  assert.ok(ids(rodar).includes("lint-migrations"));
  assert.ok(!ids(rodar).includes("tokens-cor"));
});

test("mudar o script de um gate roda esse gate e os testes dos scripts", () => {
  const { rodar, testesDeScripts } = selecionar(["scripts/check-sombras.mjs"]);
  assert.ok(ids(rodar).includes("sombras"));
  assert.ok(!ids(rodar).includes("tokens-cor"));
  assert.equal(testesDeScripts, true);
});

test("mudar o próprio runner ou o lefthook roda tudo", () => {
  for (const f of ["scripts/gates-estaticos.mjs", "lefthook.yml"]) {
    assert.equal(selecionar([f]).pular.length, 0, f);
  }
});

test("--tudo roda tudo mesmo sem diff", () => {
  const r = selecionar([], { tudo: true });
  assert.equal(r.pular.length, 0);
  assert.equal(r.testesDeScripts, true);
});

test("edge-functions roda sempre (função não declarada só dá 404 em produção)", () => {
  assert.ok(ids(selecionar(["README.md"]).rodar).includes("edge-functions"));
});

test("deno: só as funções tocadas; _shared ou deno.json → todas; nada de functions → não roda", () => {
  assert.equal(alvosDeno(["apps/web/src/x.tsx"]), null);
  assert.deepEqual(alvosDeno(["supabase/functions/pcm-mcp/index.ts", "supabase/functions/pcm-mcp/lib.ts"]), {
    check: ["supabase/functions/pcm-mcp/index.ts"],
    test: ["supabase/functions/pcm-mcp"],
  });
  for (const f of ["supabase/functions/_shared/auth.ts", "deno.json", "deno.lock", ".tool-versions"]) {
    assert.deepEqual(alvosDeno([f]).check, ["supabase/functions/*/index.ts"], f);
  }
  assert.deepEqual(alvosDeno([], { tudo: true }).test, ["supabase/functions"]);
});

test("deno: arquivo de fora que alguma função importa (apps/web/src) → todas as funções", () => {
  const fora = new Set(["apps/web/src/features/pcm/application/xml-parser.ts"]);
  assert.deepEqual(alvosDeno(["apps/web/src/features/pcm/application/xml-parser.ts"], { importadosDeFora: fora }).check, ["supabase/functions/*/index.ts"]);
  assert.equal(alvosDeno(["apps/web/src/features/pcm/Tela.tsx"], { importadosDeFora: fora }), null);
});

test("importsDeForaDasFuncoes acha, transitivamente, o que as funções importam de apps/web", async () => {
  const { importsDeForaDasFuncoes } = await import("./gates-estaticos.mjs");
  const fora = importsDeForaDasFuncoes(new URL("..", import.meta.url).pathname);
  assert.ok([...fora].some((f) => f.startsWith("apps/web/src/")));
  assert.ok(![...fora].some((f) => f.startsWith("supabase/functions/")));
});
