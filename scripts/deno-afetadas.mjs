#!/usr/bin/env node
// E00-S44 — Edge Functions afetadas pelo diff, para o `deno check`/`deno test` da CI rodar só nelas.
// Mesma regra do pre-push (gates-estaticos.mjs → alvosDeno): função tocada → só ela; _shared,
// _template, deno.*, .tool-versions ou arquivo de fora que alguma função importa → todas.
//
//   node scripts/deno-afetadas.mjs check|test [--base origin/main] [--tudo]
// Imprime os caminhos separados por espaço (nada = nenhuma função afetada).
import { existsSync, globSync } from "node:fs";
import { arquivosDaBranch, opcoesBase } from "./_git-base.mjs";
import { alvosDeno, importsDeForaDasFuncoes } from "./gates-estaticos.mjs";

const [modo, ...argv] = process.argv.slice(2);
if (modo !== "check" && modo !== "test") {
  console.error("uso: deno-afetadas.mjs check|test [--base origin/main] [--tudo]");
  process.exit(2);
}
const tudo = argv.includes("--tudo");
const { base } = opcoesBase(argv);
const alvos = alvosDeno(tudo ? [] : arquivosDaBranch(base), { tudo, importadosDeFora: importsDeForaDasFuncoes() });
if (alvos) {
  const lista = (modo === "check" ? alvos.check.flatMap((g) => (g.includes("*") ? globSync(g) : [g])) : alvos.test).filter(
    (f) => existsSync(f), // função apagada pela branch não é alvo
  );
  process.stdout.write(lista.join(" "));
}
