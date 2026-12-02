#!/usr/bin/env node
// E00-S35 — gates estáticos baratos no pre-push (fatia 1 do relatório shift-left).
//
// Os gates abaixo custam < 1 s cada e eram a maior parte do vermelho na CI (design, esteira,
// fidelidade, flags, edge functions), porque só rodavam lá e no `ci:local` manual. Aqui eles
// rodam em paralelo, numa só saída, e só os que o diff da branch (desde a merge-base com a
// origin/main) afeta. Os que comparam com a main (numeração de migration, ID de story) e os
// que custam quase nada e olham o repo inteiro rodam sempre.
//
// Uso:
//   node scripts/gates-estaticos.mjs            # pre-push: só os afetados, com fetch da base
//   node scripts/gates-estaticos.mjs --tudo     # todos (ci:local)
//   opções: --base <ref> (padrão origin/main) · --sem-fetch · --listar (só mostra o que rodaria)
import { spawn } from "node:child_process";
import { availableParallelism } from "node:os";
import { existsSync, globSync, readdirSync, readFileSync } from "node:fs";
import { dirname, join, relative, resolve } from "node:path";
import { performance } from "node:perf_hooks";
import { arquivosDaBranch, buscarBase, existeRef, opcoesBase } from "./_git-base.mjs";
import { binarioFixado, lerFixadas } from "./sl/ferramentas.mjs";

const META_SEGUNDOS = 60;

const FRONT = /^(apps\/(web|portal)\/(src\/|package\.json)|packages\/)/;
const MIGRATIONS = /^(supabase|db)\/migrations\//;
const MARKDOWN = /\.(md|mmd)$/;
const SEMPRE = null;

/** Rótulo legível da área de cada padrão (para o "pulado" da saída). */
const AREA = new Map([
  [FRONT, "apps/*/src, packages/"],
  [MIGRATIONS, "supabase|db/migrations/"],
  [MARKDOWN, "*.md"],
]);
const area = (re) => AREA.get(re) ?? re.source.replace(/\\\//g, "/").replace(/^\^/, "");

const DESIGN = [
  ["tokens-cor", "0 hex cru fora dos tokens semânticos (E00-S14)"],
  ["primitivas", "0 table/modal/button cru fora de packages/ui (E00-S15)"],
  ["dialogos-nativos", "0 window.confirm/alert/prompt (E00-S16)"],
  ["catch-silencioso", "0 catch vazio/só-console (E00-S16)"],
  ["reticencia", "0 '...' ASCII em texto de UI (E00-S17)"],
  ["sombras", "0 shadow-* default do Tailwind (E00-S20)"],
  ["movimento", "0 transition-all / lib de animação (E00-S19)"],
  ["tipografia", "0 text-[Npx] arbitrário (E00-S18)"],
  ["div-clicavel", "0 div/span com onClick sem role (E00-S22)"],
  ["data-civil", "0 new Date(<string>) por fuso (E04-S14)"],
];

/** @typedef {{ id: string, script: string, args?: string[], quando: RegExp | null, motivo: string }} Gate */
/** @type {Gate[]} */
export const GATES = [
  ...DESIGN.map(([id, motivo]) => ({ id, script: `check-${id}.mjs`, quando: FRONT, motivo })),
  { id: "flags-declaradas", script: "check-flags-declaradas.mjs", quando: FRONT, motivo: "flag VITE_SSO_* no registro (E00-S28)" },
  { id: "revogacao-coberta", script: "check-revogacao-coberta.mjs", quando: /^supabase\/migrations\//, motivo: "policy com releitura ao vivo (E00-S27)" },
  { id: "escopo-edge", script: "check-escopo-edge.mjs", quando: /^supabase\/functions\//, motivo: "escopo por Cliente nas Edge Functions com service_role (E00-S46 F6)" },
  { id: "policy-readonly", script: "check-policy-readonly.mjs", quando: /^supabase\/migrations\//, motivo: "policy de leitura sem FOR SHARE/UPDATE (25006 em GET, E00-S43)" },
  { id: "lint-migrations", script: "lint-migrations.mjs", quando: MIGRATIONS, motivo: "DROP com reverso, POLICY com GRANT, Squawk" },
  { id: "api-dominio", script: "check-api-dominio-cinco-camadas.mjs", quando: /^supabase\/functions\/(pcm-api-dominio|_shared)\//, motivo: "API de domínio em 5 camadas (E01-S198)" },
  { id: "mcp-ferramentas", script: "check-mcp-ferramentas-controladas.mjs", quando: /^supabase\/functions\/(pcm-mcp|_shared)\//, motivo: "MCP sem acesso direto ao banco (E02-S43)" },
  { id: "validate-mermaid", script: "validate-mermaid.mjs", quando: MARKDOWN, motivo: "diagramas Mermaid válidos" },
  { id: "serve-importado", script: "check-serve-importado.mjs", quando: /^supabase\/functions\//, motivo: "teste não abre a porta 8000 ao importar index.ts (E00-S44)" },
  { id: "env-manifesto", script: "check-env-manifesto.mjs", quando: SEMPRE, motivo: "env das Edge Functions no manifesto; flags × netlify.toml × .env.example (E00-S42)" },
  { id: "edge-functions", script: "check-edge-functions.mjs", quando: SEMPRE, motivo: "função declarada no config.toml / invoke sem função (E00-S11)" },
  { id: "audit-esteira", script: "audit-esteira.mjs", quando: SEMPRE, motivo: "frontmatter, links, rastreio da esteira" },
  { id: "eval-spec", script: "eval-spec-fidelity.mjs", quando: SEMPRE, motivo: "fidelidade spec → implementação" },
  { id: "migrations-numeracao", script: "check-migrations-numeracao.mjs", args: ["--sem-fetch"], quando: SEMPRE, motivo: "número de migration contra a origin/main (E00-S35)" },
  { id: "story-id", script: "check-story-id.mjs", args: ["--sem-fetch"], quando: SEMPRE, motivo: "ID de story contra a origin/main (E00-S35)" },
];

const FUNCOES = /^(supabase\/functions\/|deno\.(json|jsonc|lock)$|\.tool-versions$)/;

/**
 * E00-S36 — `deno check` + `deno test` só das Edge Functions afetadas (classe 11: só rodava na CI).
 * `_shared`, `_template` ou config do deno mudou → todas. Retorna os alvos ou null (nada afetado).
 */
export function alvosDeno(arquivos, { tudo = false, importadosDeFora = new Set() } = {}) {
  // Arquivo de fora de supabase/functions que alguma função importa (ex.: apps/web/src/…/dominio.ts)
  // também afeta as funções; sem saber quais, roda todas.
  const deFora = arquivos.some((f) => importadosDeFora.has(f));
  const tocadas = arquivos.filter((f) => FUNCOES.test(f));
  if (!tudo && !deFora && tocadas.length === 0) return null;
  const todas = tudo || deFora || tocadas.some((f) => /^(supabase\/functions\/(_shared|_template)\/|deno\.)/.test(f) || /^supabase\/functions\/[^/]+$/.test(f) || f === ".tool-versions");
  if (todas) return { check: ["supabase/functions/*/index.ts"], test: ["supabase/functions"] };
  const dirs = [...new Set(tocadas.map((f) => f.split("/")[2]))].sort();
  return { check: dirs.map((d) => `supabase/functions/${d}/index.ts`), test: dirs.map((d) => `supabase/functions/${d}`) };
}

/** Arquivos fora de supabase/functions importados por alguma Edge Function, transitivamente. */
export function importsDeForaDasFuncoes(raiz = process.cwd()) {
  const fora = new Set();
  const importsDe = (p) => {
    let codigo = "";
    try {
      codigo = readFileSync(p, "utf8");
    } catch {
      return [];
    }
    return [...codigo.matchAll(/\b(?:from|import)\s*\(?\s*["'](\.{1,2}\/[^"']+)["']/g)].map((m) => resolve(dirname(p), m[1]));
  };
  const pendentes = [];
  const visitar = (dir) => {
    for (const nome of readdirSync(dir, { withFileTypes: true })) {
      const p = join(dir, nome.name);
      if (nome.isDirectory()) {
        if (nome.name !== "node_modules") visitar(p);
      } else if (/\.(ts|mts|js|mjs)$/.test(nome.name)) pendentes.push(...importsDe(p));
    }
  };
  visitar(join(raiz, "supabase/functions"));
  while (pendentes.length) {
    const abs = pendentes.pop();
    const alvo = relative(raiz, abs);
    if (alvo.startsWith("supabase/functions/") || alvo.startsWith("..") || fora.has(alvo)) continue;
    fora.add(alvo);
    pendentes.push(...importsDe(abs));
  }
  return fora;
}

const MUDA_TUDO = /^(scripts\/(gates-estaticos|_git-base)\.mjs|scripts\/sl\/ferramentas\.mjs|\.tool-versions|lefthook\.yml|package\.json)$/;

/**
 * Decide o que roda. Gate roda se: --tudo, ou é SEMPRE, ou o diff toca o padrão dele, ou o
 * próprio script do gate mudou. Testes `node --test` dos scripts rodam se algum script mudou.
 * @returns {{ rodar: Gate[], pular: Gate[], testesDeScripts: boolean }}
 */
export function selecionar(arquivos, { tudo = false } = {}) {
  const tudoMesmo = tudo || arquivos.some((f) => MUDA_TUDO.test(f));
  const rodar = [];
  const pular = [];
  for (const g of GATES) {
    const afetado =
      tudoMesmo || g.quando === SEMPRE || arquivos.some((f) => g.quando.test(f) || f === `scripts/${g.script}`);
    (afetado ? rodar : pular).push(g);
  }
  return { rodar, pular, testesDeScripts: tudoMesmo || arquivos.some((f) => /^scripts\/.*\.mjs$/.test(f)) };
}

function executar(id, comando, args, env) {
  return new Promise((resolver) => {
    const t0 = performance.now();
    const filho = spawn(comando, args, { env, stdio: ["ignore", "pipe", "pipe"] });
    let saida = "";
    filho.stdout.on("data", (d) => { saida += d; });
    filho.stderr.on("data", (d) => { saida += d; });
    filho.on("close", (codigo) => resolver({ id, ok: codigo === 0, segundos: (performance.now() - t0) / 1000, saida }));
    filho.on("error", (e) => resolver({ id, ok: false, segundos: (performance.now() - t0) / 1000, saida: String(e) }));
  });
}

async function emParalelo(tarefas, limite) {
  const resultados = new Array(tarefas.length);
  let proxima = 0;
  const trabalhador = async () => {
    while (proxima < tarefas.length) {
      const i = proxima++;
      resultados[i] = await tarefas[i]();
    }
  };
  await Promise.all(Array.from({ length: Math.min(limite, tarefas.length) }, trabalhador));
  return resultados;
}

async function main() {
  const argv = process.argv.slice(2);
  const tudo = argv.includes("--tudo");
  const { base, semFetch } = opcoesBase(argv);
  const t0 = performance.now();

  const aviso = semFetch ? null : buscarBase(base);
  if (aviso) console.warn(`⚠ ${aviso}`);
  let arquivos = [];
  if (!tudo) {
    if (!existeRef(base)) {
      console.warn(`⚠ ${base} não existe localmente; rodando todos os gates.`);
    } else {
      arquivos = arquivosDaBranch(base);
    }
  }
  const forcarTudo = tudo || !existeRef(base);
  const { rodar, pular, testesDeScripts } = selecionar(arquivos, { tudo: forcarTudo });

  const titulo = forcarTudo ? "todos" : `${arquivos.length} arquivo(s) mudado(s) desde a merge-base com ${base}`;
  console.log(`Gates estáticos — ${titulo}`);
  if (argv.includes("--listar")) {
    for (const g of rodar) console.log(`  rodaria  ${g.id}`);
    for (const g of pular) console.log(`  pularia  ${g.id}`);
    console.log(`  testes dos scripts: ${testesDeScripts ? "rodaria" : "pularia"}`);
    return;
  }

  const env = { ...process.env, SL_SEM_FETCH: "1", FORCE_COLOR: "0", NO_COLOR: "1" };
  const tarefas = rodar.map((g) => () => executar(g.id, process.execPath, [`scripts/${g.script}`, ...(g.args ?? [])], env));
  if (testesDeScripts) {
    const testes = ["scripts", "scripts/sl"].flatMap((d) =>
      readdirSync(d).filter((n) => n.endsWith(".test.mjs")).map((n) => `${d}/${n}`),
    );
    tarefas.push(() => executar("testes-dos-scripts", process.execPath, ["--test", ...testes], env));
  }
  const deno = alvosDeno(arquivos, { tudo: forcarTudo, importadosDeFora: importsDeForaDasFuncoes() });
  const avisos = [];
  if (deno) {
    const bin = binarioFixado("deno", lerFixadas());
    const check = deno.check.flatMap((g) => (g.includes("*") ? globSync(g) : [g])).filter((f) => existsSync(f));
    const testar = deno.test.filter((d) => existsSync(d));
    if (!bin) {
      avisos.push("deno-functions pulado: deno fixado não instalado (node scripts/sl/ferramentas.mjs --instalar)");
    } else if (check.length || testar.length) {
      // --no-lock: o deno.lock do repo é de outra versão do deno; reescrevê-lo no hook sujaria a árvore.
      // --node-modules-dir=none (E00-S38): com `auto` o deno REESCREVE os symlinks do node_modules do
      // pnpm (ex.: node_modules/typescript → .deno/…), quebrando o cache do tsc e a instalação local.
      const comum = ["--node-modules-dir=none", "--no-lock"];
      const passos = [];
      if (check.length) passos.push([bin, "check", ...comum, ...check]);
      if (testar.length) passos.push([bin, "test", ...comum, "--permit-no-files", "--allow-env", "--allow-net", ...testar]);
      tarefas.push(async () => {
        let ultimo = { id: "deno-functions", ok: true, segundos: 0, saida: "" };
        for (const [cmd, ...args] of passos) {
          const r = await executar("deno-functions", cmd, args, env);
          ultimo = { ...r, segundos: ultimo.segundos + r.segundos, saida: ultimo.saida + r.saida };
          if (!r.ok) break;
        }
        return ultimo;
      });
    }
  }
  const limite = Math.max(2, Math.min(8, availableParallelism() - 1));
  const resultados = await emParalelo(tarefas, limite);

  const largura = Math.max(...resultados.map((r) => r.id.length), ...pular.map((g) => g.id.length));
  for (const r of resultados) {
    console.log(`  ${r.ok ? "✓" : "✗"} ${r.id.padEnd(largura)}  ${r.segundos.toFixed(2)}s`);
  }
  for (const g of pular) console.log(`  – ${g.id.padEnd(largura)}  pulado (o diff não toca ${area(g.quando)})`);

  for (const a of avisos) console.log(`  ⚠ ${a}`);
  const falhas = resultados.filter((r) => !r.ok);
  for (const r of falhas) {
    console.log(`\n── ✗ ${r.id} ${"─".repeat(Math.max(0, 60 - r.id.length))}`);
    console.log(r.saida.trimEnd());
  }

  const total = (performance.now() - t0) / 1000;
  const resumo =
    `${resultados.length} rodaram, ${falhas.length} falharam, ${pular.length} pulados — ` +
    `${total.toFixed(1)} s (meta < ${META_SEGUNDOS} s)`;
  console.log(`\n${falhas.length ? "✗" : "✓"} Gates estáticos: ${resumo}`);
  if (total > META_SEGUNDOS) console.warn(`⚠ passou da meta de ${META_SEGUNDOS} s — vale olhar qual gate ficou lento.`);
  if (falhas.length) {
    console.log("  Cada gate acima é o mesmo passo da CI; corrija e rode de novo: node scripts/gates-estaticos.mjs");
    process.exit(1);
  }
}

if (import.meta.url === `file://${process.argv[1]}`) main();
