#!/usr/bin/env node
// E00-S42 — configuração e ambiente fora de sincronia (classes 8 e 10 do relatório shift-left).
//
// Edge Functions × supabase/functions/env.manifest.json:
//   • toda variável lida (Deno.env.get("X") ou nome "SSO_/AUVO_/…" no código) está no manifesto;
//   • nada morto no manifesto; origem válida;
//   • Deno.env.get(<não literal>) só nos arquivos de `leiturasDinamicas`.
// Front: registro de flags (flags-sso.data.json) × netlify.toml × .env.example:
//   • toda VITE_SSO_* do netlify.toml e do .env.example existe no registro (pega chave truncada/typo);
//   • netlify.toml: sem chave duplicada e todo valor de VITE_SSO_* é "true" ou "false".
//
// Uso: node scripts/check-env-manifesto.mjs
import { readdirSync, readFileSync, statSync } from "node:fs";
import { join, relative, resolve } from "node:path";

const RAIZ = resolve(import.meta.dirname, "..");
const ORIGENS = new Set(["plataforma", "segredo", "config", "flag-servidor", "local"]);
const PREFIXOS = /^(SSO|SUPABASE|AUVO|EVOLUTION|META|OPENROUTER|ZE|CORS|INTEGRACOES|MERCADOPAGO|RESEND)_[A-Z0-9_]*[A-Z0-9]$/;

function arquivosTs(dir) {
  const out = [];
  for (const nome of readdirSync(dir)) {
    const p = join(dir, nome);
    if (statSync(p).isDirectory()) {
      if (nome !== "node_modules") out.push(...arquivosTs(p));
    } else if (nome.endsWith(".ts") && !nome.endsWith(".test.ts")) out.push(p);
  }
  return out;
}

/** Remove comentários de linha e de bloco (sem tocar em `//` dentro de string simples de URL). */
export function semComentarios(codigo) {
  return codigo.replace(/\/\*[\s\S]*?\*\//g, "").replace(/(^|[^:"'`])\/\/[^\n]*/g, "$1");
}

/** Leituras de ambiente num arquivo: nomes literais e se há leitura com nome não literal. */
export function leiturasDoCodigo(codigo) {
  const limpo = semComentarios(codigo);
  const nomes = new Set();
  for (const m of limpo.matchAll(/Deno\.env\.get\(\s*["'`]([A-Z0-9_]+)["'`]\s*\)/g)) nomes.add(m[1]);
  // Leitura indireta (ler("SSO_…"), configuracao.gate = "SSO_…"): todo literal com prefixo de ambiente.
  for (const m of limpo.matchAll(/["'`]([A-Z][A-Z0-9_]+)["'`]/g)) if (PREFIXOS.test(m[1])) nomes.add(m[1]);
  const dinamica = /Deno\.env\.get\(\s*[^"'`\s)]/.test(limpo);
  return { nomes, dinamica };
}

/**
 * @returns {string[]} problemas
 */
export function checarFuncoes({ arquivos, manifesto }) {
  const problemas = [];
  const variaveis = manifesto.variaveis ?? {};
  const dinamicas = new Set(Object.keys(manifesto.leiturasDinamicas ?? {}));
  const usadas = new Set();
  for (const [caminho, codigo] of arquivos) {
    const { nomes, dinamica } = leiturasDoCodigo(codigo);
    for (const n of nomes) {
      usadas.add(n);
      if (!variaveis[n]) problemas.push(`${caminho}: lê ${n}, que não está em supabase/functions/env.manifest.json`);
    }
    if (dinamica && !dinamicas.has(caminho)) {
      problemas.push(`${caminho}: Deno.env.get com nome não literal; declare o arquivo em leiturasDinamicas do manifesto`);
    }
  }
  for (const [n, v] of Object.entries(variaveis)) {
    if (!ORIGENS.has(v.origem)) problemas.push(`manifesto: ${n} com origem inválida "${v.origem}"`);
    if (!usadas.has(n)) problemas.push(`manifesto: ${n} não é lida por nenhuma Edge Function (morta)`);
  }
  for (const d of dinamicas) if (!arquivos.has(d)) problemas.push(`manifesto: leituraDinamica ${d} não existe`);
  return problemas;
}

/** Chaves VITE_SSO_* de um texto (toml ou .env), inclusive comentadas no .env.example. */
export function chavesFlags(texto, { comentadas = false } = {}) {
  const re = comentadas ? /^\s*#?\s*(VITE_SSO_[A-Z0-9_]*)\s*=\s*"?([^"\n#]*)"?/gm : /^\s*(VITE_SSO_[A-Z0-9_]*)\s*=\s*"?([^"\n#]*)"?/gm;
  return [...texto.matchAll(re)].map((m) => ({ nome: m[1], valor: m[2].trim() }));
}

export function checarFlags({ registro, toml, envExample }) {
  const problemas = [];
  const nomes = new Set(registro.map((f) => f.nome));
  const doToml = chavesFlags(toml);
  const vistos = new Set();
  for (const { nome, valor } of doToml) {
    if (vistos.has(nome)) problemas.push(`netlify.toml: ${nome} duplicada`);
    vistos.add(nome);
    if (!nomes.has(nome)) problemas.push(`netlify.toml: ${nome} não está no registro (flags-sso.data.json) — typo ou flag morta`);
    if (!/^(true|false)$/.test(valor)) problemas.push(`netlify.toml: ${nome} = "${valor}" (esperado "true" ou "false")`);
  }
  for (const { nome } of chavesFlags(envExample, { comentadas: true })) {
    if (!nomes.has(nome)) problemas.push(`.env.example: ${nome} não está no registro — chave truncada, typo ou flag morta`);
  }
  return problemas;
}

function main() {
  const manifesto = JSON.parse(readFileSync(join(RAIZ, "supabase/functions/env.manifest.json"), "utf8"));
  const arquivos = new Map(
    arquivosTs(join(RAIZ, "supabase/functions")).map((p) => [relative(RAIZ, p), readFileSync(p, "utf8")]),
  );
  const problemas = [
    ...checarFuncoes({ arquivos, manifesto }),
    ...checarFlags({
      registro: JSON.parse(readFileSync(join(RAIZ, "apps/web/src/config/flags-sso.data.json"), "utf8")),
      toml: readFileSync(join(RAIZ, "netlify.toml"), "utf8"),
      envExample: readFileSync(join(RAIZ, ".env.example"), "utf8"),
    }),
  ];
  if (problemas.length) {
    console.error(`✗ check-env-manifesto: ${problemas.length} problema(s)`);
    for (const p of problemas) console.error(`  • ${p}`);
    process.exit(1);
  }
  console.log(`✓ check-env-manifesto: ${Object.keys(manifesto.variaveis).length} variáveis das Edge Functions no manifesto; flags do netlify.toml e do .env.example no registro.`);
}

if (import.meta.url === `file://${process.argv[1]}`) main();
