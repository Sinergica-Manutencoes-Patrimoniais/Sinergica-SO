#!/usr/bin/env node
// E00-S44 — teste Deno que importa o index.ts de uma Edge Function não pode abrir servidor no import.
// `serve(…)`/`Deno.serve(…)` no topo do index.ts sobe na porta 8000 assim que o teste importa o
// arquivo: com outro deno de pé na VM, o teste cai com AddrInUse (seis arquivos caíam). O padrão é
// `if (import.meta.main) { serve(…) }`, já usado por pcm-auvo-push e outras.
import { existsSync, readdirSync, readFileSync } from "node:fs";
import { join, resolve } from "node:path";

const RAIZ = resolve(import.meta.dirname, "..");
const FUNCOES = join(RAIZ, "supabase/functions");

/** O index.ts abre servidor fora de `if (import.meta.main)`? (chamada no início da linha, nível 0). */
export function serveNoTopo(codigo) {
  return /^(?:Deno\.)?serve\(/m.test(codigo);
}

export function importaIndex(teste) {
  return /from\s+["']\.\/index\.ts["']/.test(teste);
}

function main() {
  const problemas = [];
  for (const dir of readdirSync(FUNCOES, { withFileTypes: true })) {
    if (!dir.isDirectory() || dir.name.startsWith("_")) continue;
    const base = join(FUNCOES, dir.name);
    const index = join(base, "index.ts");
    if (!existsSync(index) || !serveNoTopo(readFileSync(index, "utf8"))) continue;
    const testes = readdirSync(base).filter((n) => n.endsWith(".test.ts") && importaIndex(readFileSync(join(base, n), "utf8")));
    if (testes.length) problemas.push(`supabase/functions/${dir.name}/index.ts: serve no topo e importado por ${testes.join(", ")}`);
  }
  if (problemas.length) {
    console.error("✗ check-serve-importado: teste importa index.ts que abre a porta 8000 no import");
    for (const p of problemas) console.error(`  • ${p} — envolva em if (import.meta.main) { … }`);
    process.exit(1);
  }
  console.log("✓ check-serve-importado: nenhum teste importa index.ts que abre servidor no import.");
}

if (import.meta.url === `file://${process.argv[1]}`) main();
