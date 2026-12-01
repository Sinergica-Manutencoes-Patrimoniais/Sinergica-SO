// E00-S36 — leitura do .tool-versions e conferência de checksum (download adulterado é recusado).
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import test from "node:test";
import { hashEsperado, lerToolVersions, RECEITAS } from "./ferramentas.mjs";

const H = "a".repeat(64);

test(".tool-versions do repo fixa supabase 2.114.0 (o mesmo da CI), deno e gitleaks", () => {
  const v = lerToolVersions(readFileSync(resolve(import.meta.dirname, "../../.tool-versions"), "utf8"));
  assert.equal(v.supabase, "2.114.0");
  assert.equal(v.gitleaks, "8.18.4");
  assert.match(v.deno, /^2\.\d+\.\d+$/);
  const ci = readFileSync(resolve(import.meta.dirname, "../../.github/workflows/ci.yml"), "utf8");
  assert.ok(ci.includes(`version: ${v.supabase}`), "CI e .tool-versions divergem no Supabase CLI");
  assert.ok(ci.includes(`gitleaks_${v.gitleaks}_linux_x64`), "CI e .tool-versions divergem no gitleaks");
});

test("lerToolVersions ignora comentário e linha vazia", () => {
  assert.deepEqual(lerToolVersions("# x\nnodejs 22\n\nsupabase 2.114.0 # fixado\n"), { nodejs: "22", supabase: "2.114.0" });
});

test("hashEsperado acha o arquivo certo no checksums.txt e no .sha256sum de uma linha", () => {
  const lista = `${"b".repeat(64)}  supabase_2.114.0_linux_amd64.deb\n${H}  supabase_2.114.0_linux_amd64.tar.gz\n`;
  assert.equal(hashEsperado(lista, "supabase_2.114.0_linux_amd64.tar.gz"), H);
  assert.equal(hashEsperado(`${H}  deno-x86_64-unknown-linux-gnu.zip\n`, "deno-x86_64-unknown-linux-gnu.zip"), H);
  assert.equal(hashEsperado(lista, "outro.tar.gz"), null, "arquivo fora da lista → sem hash → instalação recusada");
});

test("receitas apontam para releases oficiais no GitHub", () => {
  for (const [nome, receita] of Object.entries(RECEITAS)) {
    const r = receita("1.2.3");
    assert.match(r.url, /^https:\/\/github\.com\/(supabase\/cli|denoland\/deno|gitleaks\/gitleaks)\/releases\/download\//, nome);
  }
});
