// E00-S38 — o que o pre-push rápido checa para cada tipo de mudança.
import assert from "node:assert/strict";
import test from "node:test";
import { planejar } from "./pre-push-rapido.mjs";

const existe = () => true;

test("só docs/SQL: nem tsc nem vitest", () => {
  assert.deepEqual(planejar(["docs/STATE.md", "supabase/migrations/1930_x.sql"], existe), { typecheck: [], testes: [], global: false });
});

test("arquivo do apps/web: tsc do web e vitest related com ele", () => {
  const r = planejar(["apps/web/src/features/pcm/Tela.tsx"], existe);
  assert.deepEqual(r.typecheck, ["apps/web"]);
  assert.deepEqual(r.testes, [{ dir: "apps/web", arquivos: ["apps/web/src/features/pcm/Tela.tsx"] }]);
});

test("packages/shared mudou: tsc de quem importa e related no web e no ui com o arquivo do shared", () => {
  const r = planejar(["packages/shared/src/datas.ts"], existe);
  assert.deepEqual(r.typecheck.sort(), ["apps/web", "packages/portal-core", "packages/shared", "packages/ui"]);
  assert.deepEqual(r.testes.map((t) => t.dir).sort(), ["apps/web", "packages/ui"]);
});

test("dependência/config mudou: tsc de todos, testes ficam para o selo", () => {
  const r = planejar(["pnpm-lock.yaml"], existe);
  assert.equal(r.global, true);
  assert.equal(r.typecheck.length, 5);
  assert.deepEqual(r.testes, []);
});

test("arquivo apagado não vai para o vitest related", () => {
  const r = planejar(["apps/web/src/a.ts", "apps/web/src/apagado.ts"], (p) => !p.includes("apagado"));
  assert.deepEqual(r.testes[0].arquivos, ["apps/web/src/a.ts"]);
});
