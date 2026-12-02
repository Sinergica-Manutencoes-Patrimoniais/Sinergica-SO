#!/usr/bin/env node
// E00-S45 — gate das duas classes de RPC quebrada que o caderno do Fabrício achou só na tela
// (execução local de 2026-12-01): 13 RPCs com 42702 e 5 sem GRANT, todas com gate e pgTAP verdes.
//
//   1. AMBÍGUA (42702 "column reference … is ambiguous"): em PL/pgSQL as colunas de
//      `returns table(id …)` são variáveis, e `select habilitado from pcm.X_gate where id` não
//      compila — mas só em EXECUÇÃO, quando o comando roda. Chamar a RPC com argumentos nulos não
//      pega (para antes, em parametros_invalidos ou no gate fechado). O `plpgsql_check` (extensão
//      da imagem do Supabase) compila todos os comandos de todas as funções plpgsql, inclusive os
//      ramos atrás de gate fechado, sem executar nada.
//   2. SEM GRANT (42501 "permission denied for function"): nome passado a `.rpc("…")` em
//      apps/web/src (fora de teste) sem nenhuma sobrecarga executável por `authenticated`, ou que
//      nem existe no banco. Sem ver o código do front o banco não sabe o que é chamado, por isso
//      este script e não pgTAP. Limite: `.rpc(variavel)` não é visto (só literais).
//
// Baseline (scripts/check-rpcs-sso.baseline.json) = dívida conhecida na criação do gate. Só
// encolhe: entrada nova fora dela reprova; entrada da baseline que deixou de falhar também reprova
// (tire-a da lista no mesmo PR que a corrige).
//
// Roda com o Postgres de pé: job db-tests da CI (antes do pgTAP) e passo 4 do nível b
// (scripts/sl/db.mjs). Toca o banco só dentro de transação desfeita (rollback).
//   node scripts/check-rpcs-sso.mjs [--atualizar-baseline]
import { execFileSync } from "node:child_process";
import { readdirSync, readFileSync, statSync, writeFileSync } from "node:fs";
import { join, resolve } from "node:path";

const RAIZ = resolve(import.meta.dirname, "..");
const ARQ_BASELINE = join(RAIZ, "scripts/check-rpcs-sso.baseline.json");
const URL_BANCO = process.env.SUPABASE_DB_URL ?? "postgresql://postgres:postgres@127.0.0.1:55322/postgres";
const SCHEMAS = ["pcm", "comercial", "financeiro", "config", "atendimento", "marketing", "growth", "estoque", "lgpd", "relacionamento", "audit", "public"];

// ───────────────────────────── funções puras (testadas) ─────────────────────────────

/**
 * Nomes literais passados a `.rpc(` — inclusive os dois lados de um ternário. Com
 * `.schema("pcm")` literal logo antes, o nome sai qualificado (`pcm.sso_x`) e é conferido só
 * naquele schema; sem schema literal (`.rpc("x")` direto ou `.schema(variavel)`), sai sem schema
 * e basta existir executável em algum schema da aplicação.
 */
export function rpcsDoFonte(fonte) {
  const nomes = new Set();
  for (const m of fonte.matchAll(/\.rpc(?:<[^>]*>)?\(([^,{)]*)/g)) {
    const antes = fonte.slice(Math.max(0, m.index - 200), m.index);
    const schema = /\.schema\(\s*["'`]([a-z_][a-z0-9_]*)["'`]\s*\)\s*$/.exec(antes)?.[1];
    // `modo === "mediado" ? "a" : "b"`: o literal comparado não é nome de função.
    const arg = m[1].replace(/(?:[!=]==?)\s*["'`][^"'`]*["'`]|["'`][^"'`]*["'`]\s*(?:[!=]==?)/g, " ");
    for (const lit of arg.matchAll(/["'`]([a-z][a-z0-9_]*)["'`]/g)) nomes.add(schema ? `${schema}.${lit[1]}` : lit[1]);
  }
  return nomes;
}

export function ehArquivoDeProducao(caminho) {
  return /\.(ts|tsx)$/.test(caminho) && !/\.(test|spec)\.tsx?$/.test(caminho) && !/(^|\/)(__tests__|__mocks__|test|tests)\//.test(caminho);
}

/**
 * Compara o achado com a baseline.
 * @returns {{ novas: string[], resolvidas: string[] }} novas = falham e não estão na baseline;
 *   resolvidas = estão na baseline e não falham mais (baseline velha).
 */
export function compararComBaseline(achadas, baseline) {
  const a = new Set(achadas);
  const b = new Set(baseline);
  return { novas: [...a].filter((x) => !b.has(x)).sort(), resolvidas: [...b].filter((x) => !a.has(x)).sort() };
}

/**
 * A baseline do PR só pode ter entradas que a da main já tem (só encolhe também entre commits):
 * sem isto, `--atualizar-baseline` absorveria em silêncio uma RPC quebrada nova.
 * @returns {{ ambiguas: string[], semGrant: string[] }} entradas do PR ausentes na main.
 */
export function crescimentoDaBaseline(doPr, daMain) {
  const fora = (chave) => (doPr[chave] ?? []).filter((x) => !new Set(daMain[chave] ?? []).has(x)).sort();
  return { ambiguas: fora("ambiguas"), semGrant: fora("semGrant") };
}

// ───────────────────────────── I/O ─────────────────────────────

function listarArquivos(dir) {
  const saida = [];
  for (const nome of readdirSync(dir)) {
    const p = join(dir, nome);
    if (statSync(p).isDirectory()) saida.push(...listarArquivos(p));
    else saida.push(p);
  }
  return saida;
}

function rpcsDoFront() {
  const nomes = new Set();
  for (const arq of listarArquivos(join(RAIZ, "apps/web/src"))) {
    if (!ehArquivoDeProducao(arq.slice(RAIZ.length + 1))) continue;
    for (const n of rpcsDoFonte(readFileSync(arq, "utf8"))) nomes.add(n);
  }
  return [...nomes].sort();
}

function psql(sql) {
  return execFileSync("psql", [URL_BANCO, "-X", "-At", "-v", "ON_ERROR_STOP=1", "-q"], { input: sql, encoding: "utf8", maxBuffer: 64 * 1024 * 1024 })
    .split("\n").map((l) => l.trim()).filter(Boolean);
}

const lista = (xs) => xs.map((x) => `'${x.replace(/'/g, "''")}'`).join(",");

function consultarBanco(nomesFront) {
  const sql = `
set client_min_messages = warning;
begin;
create extension if not exists plpgsql_check;
select 'A|' || p.oid::regprocedure::text
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace join pg_language l on l.oid = p.prolang
  cross join lateral plpgsql_check_function_tb(p.oid, fatal_errors => false, other_warnings => false, extra_warnings => false, performance_warnings => false) c
 where l.lanname = 'plpgsql' and p.prorettype not in ('trigger'::regtype, 'event_trigger'::regtype)
   and n.nspname in (${lista(SCHEMAS)}) and c.sqlstate = '42702'
 group by p.oid;
select 'B|' || f.ref
  from unnest(array[${lista(nomesFront)}]::text[]) f(ref)
 cross join lateral (select case when strpos(f.ref, '.') > 0 then split_part(f.ref, '.', 1) end as esquema,
                            case when strpos(f.ref, '.') > 0 then split_part(f.ref, '.', 2) else f.ref end as nome) r
 where not exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                    where p.proname = r.nome and (n.nspname = r.esquema or (r.esquema is null and n.nspname in (${lista(SCHEMAS)})))
                      and has_function_privilege('authenticated', p.oid, 'execute'));
rollback;`;
  const linhas = psql(sql);
  return {
    ambiguas: linhas.filter((l) => l.startsWith("A|")).map((l) => l.slice(2)).sort(),
    semGrant: linhas.filter((l) => l.startsWith("B|")).map((l) => l.slice(2)).sort(),
  };
}

/** Baseline da origin/main; null se a main ainda não tem o arquivo. Na CI, sem a ref → erro. */
function baselineDaMain() {
  try {
    return JSON.parse(execFileSync("git", ["show", "origin/main:scripts/check-rpcs-sso.baseline.json"], { cwd: RAIZ, encoding: "utf8", stdio: ["ignore", "pipe", "pipe"] }));
  } catch (e) {
    const msg = String(e.stderr ?? e.message);
    if (/does not exist in|exists on disk, but not in/.test(msg)) return null; // primeira versão do gate
    if (process.env.CI) throw new Error(`não consegui ler a baseline da origin/main (faça git fetch da main antes): ${msg.trim()}`);
    console.warn(`⚠ sem origin/main local: a baseline do PR não foi comparada com a da main (${msg.trim().split("\n")[0]}).`);
    return null;
  }
}

function main() {
  const baseline = JSON.parse(readFileSync(ARQ_BASELINE, "utf8"));
  const daMain = process.argv.includes("--atualizar-baseline") ? null : baselineDaMain();
  if (daMain) {
    const cresceu = crescimentoDaBaseline(baseline, daMain);
    const total = cresceu.ambiguas.length + cresceu.semGrant.length;
    if (total) {
      console.error(`✗ a baseline do PR cresceu em relação à origin/main (${total} entrada(s) nova(s)); ela só encolhe — corrija em vez de absorver:\n${[...cresceu.ambiguas, ...cresceu.semGrant].map((n) => `    ${n}`).join("\n")}`);
      process.exit(1);
    }
    console.log("✓ baseline do PR ⊆ baseline da origin/main.");
  }
  const achado = consultarBanco(rpcsDoFront());
  if (process.argv.includes("--atualizar-baseline")) {
    writeFileSync(ARQ_BASELINE, `${JSON.stringify({ ...baseline, ambiguas: achado.ambiguas, semGrant: achado.semGrant }, null, 2)}\n`);
    console.log(`baseline reescrita: ${achado.ambiguas.length} ambígua(s), ${achado.semGrant.length} sem GRANT.`);
    return;
  }
  const classes = [
    ["ambiguas", "função plpgsql com referência ambígua (42702 em execução)",
      "qualifique a coluna com alias (`from pcm.x_gate g where g.id`) ou renomeie a variável — não use #variable_conflict às cegas"],
    ["semGrant", "RPC chamada por apps/web sem execute para authenticated (ou inexistente no banco)",
      "conceda `grant execute … to authenticated` (com a checagem de capacidade no corpo) ou crie a função; nunca a anon"],
  ];
  let falhou = false;
  for (const [chave, rotulo, conserto] of classes) {
    const { novas, resolvidas } = compararComBaseline(achado[chave], baseline[chave]);
    if (novas.length) {
      falhou = true;
      console.error(`✗ ${rotulo} — ${novas.length} nova(s):\n${novas.map((n) => `    ${n}`).join("\n")}\n  → ${conserto}.`);
    }
    if (resolvidas.length) {
      falhou = true;
      console.error(`✗ baseline velha (${chave}): já não falha(m) — tire de scripts/check-rpcs-sso.baseline.json:\n${resolvidas.map((n) => `    ${n}`).join("\n")}`);
    }
    if (!novas.length && !resolvidas.length) console.log(`✓ ${rotulo}: nenhuma nova (${achado[chave].length} na baseline).`);
  }
  if (falhou) process.exit(1);
}

if (import.meta.url === `file://${process.argv[1]}`) main();
