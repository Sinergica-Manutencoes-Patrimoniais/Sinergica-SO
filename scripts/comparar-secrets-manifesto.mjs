#!/usr/bin/env node
// E00-S42 — compara os NOMES dos secrets das Edge Functions em produção com o manifesto
// (supabase/functions/env.manifest.json). Só nomes: o valor nunca entra aqui.
//
//   curl …/v1/projects/<ref>/secrets | jq '[.[].name]' | node scripts/comparar-secrets-manifesto.mjs
//   node scripts/comparar-secrets-manifesto.mjs nomes.json      # ["AUVO_API_KEY", …]
//
// Falha (exit 1) se: segredo/config do manifesto ausente em produção (salvo `opcional`, ou
// `exigidaQuando` com a flag desligada); variável `local` (stub,
// experimento) presente em produção. Informa: flags de servidor ligadas/ausentes (ausente =
// desligada, ADR-0768) e nomes em produção que o código não lê (morto ou typo).
// Roda no workflow manual "Diagnóstico de ambiente (produção)".
import { readFileSync } from "node:fs";
import { resolve } from "node:path";

const RAIZ = resolve(import.meta.dirname, "..");

/** @returns {{ erros: string[], avisos: string[], flagsPresentes: string[], flagsAusentes: string[] }} */
export function comparar(manifesto, nomesProducao) {
  const prod = new Set(nomesProducao);
  const vars = manifesto.variaveis;
  const erros = [];
  const avisos = [];
  for (const [n, v] of Object.entries(vars)) {
    if ((v.origem === "segredo" || v.origem === "config") && !prod.has(n)) {
      if (v.opcional) avisos.push(`${n} ausente em produção; usa o padrão: ${v.padrao}`);
      else if (v.exigidaQuando && !prod.has(v.exigidaQuando)) continue; // recurso desligado: não precisa
      else erros.push(`${n} (${v.origem}) não existe em produção${v.exigidaQuando ? ` e ${v.exigidaQuando} está ligada` : ""} — a função que o lê falha`);
    }
    if (v.origem === "local" && prod.has(n)) erros.push(`${n} é só de pilha local e está em produção`);
  }
  for (const n of prod) {
    if (n.startsWith("SUPABASE_")) continue; // injetadas pela plataforma
    if (!vars[n]) avisos.push(`${n} está em produção e nenhuma Edge Function lê (morto ou typo)`);
  }
  const flags = Object.entries(vars).filter(([, v]) => v.origem === "flag-servidor").map(([n]) => n);
  return {
    erros,
    avisos,
    flagsPresentes: flags.filter((n) => prod.has(n)),
    flagsAusentes: flags.filter((n) => !prod.has(n)),
  };
}

function main() {
  const entrada = process.argv[2] ? readFileSync(process.argv[2], "utf8") : readFileSync(0, "utf8");
  const nomes = JSON.parse(entrada);
  if (!Array.isArray(nomes) || nomes.some((n) => typeof n !== "string")) {
    console.error("✗ entrada esperada: array JSON de nomes de secret");
    process.exit(2);
  }
  const manifesto = JSON.parse(readFileSync(resolve(RAIZ, "supabase/functions/env.manifest.json"), "utf8"));
  const r = comparar(manifesto, nomes);
  console.log(`## Secrets das Edge Functions × manifesto (${nomes.length} nomes em produção)\n`);
  for (const e of r.erros) console.log(`- ✗ ${e}`);
  for (const a of r.avisos) console.log(`- ⚠ ${a}`);
  console.log(`\nFlags de servidor presentes (${r.flagsPresentes.length}): ${r.flagsPresentes.join(", ") || "nenhuma"}`);
  console.log(`Flags de servidor ausentes = desligadas (${r.flagsAusentes.length}): ${r.flagsAusentes.join(", ") || "nenhuma"}`);
  if (r.erros.length) process.exit(1);
}

if (import.meta.url === `file://${process.argv[1]}`) main();
