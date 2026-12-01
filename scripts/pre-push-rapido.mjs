#!/usr/bin/env node
// E00-S38 — typecheck e testes do pre-push abaixo de 60 s.
//
// O `turbo run typecheck test --filter=...[origin/main]` levava 107–162 s: qualquer arquivo de
// apps/web invalida a tarefa inteira (cache do turbo não ajuda) e roda as 579 suítes. Aqui:
//   • typecheck: `tsc --noEmit --incremental` só dos pacotes afetados, com o .tsbuildinfo em
//     <pacote>/node_modules/.cache/ (99 s → ~15 s depois da primeira vez). Worktree nova parte da
//     cópia em ~/.cache/sl-tsc/sinergica/ (caminhos no .tsbuildinfo são relativos ao pacote);
//   • testes: `vitest related --run` com os arquivos do push — só as suítes que os importam.
// A bateria inteira (typecheck, testes, build, arquitetura, pgTAP) é o selo antes do ready:
// `pnpm selo` + `scripts/pr-pronto.sh`. Paralelismo: SL_WORKERS do scripts/sl/run (carga da VM).
//
// Uso: scripts/sl/run -- node scripts/pre-push-rapido.mjs [--base origin/main] [--listar]
import { spawn } from "node:child_process";
import { copyFileSync, existsSync, mkdirSync, readFileSync } from "node:fs";
import { homedir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { performance } from "node:perf_hooks";
import { arquivosDaBranch, existeRef, opcoesBase } from "./_git-base.mjs";

const RAIZ = resolve(import.meta.dirname, "..");
const META_SEGUNDOS = 60;
const CACHE_TSC = process.env.SL_TSC_DIR || join(homedir(), ".cache", "sl-tsc", "sinergica");

/** Pacotes com typecheck; `testes` = tem `vitest run`; `importa` = pacotes que ele consome por paths. */
export const PACOTES = [
  { dir: "apps/web", testes: true, importa: ["packages/shared", "packages/ui", "packages/portal-core"] },
  { dir: "packages/ui", testes: true, importa: ["packages/shared"] },
  { dir: "packages/shared", testes: false, importa: [] },
  { dir: "packages/portal-core", testes: false, importa: ["packages/shared"] },
  { dir: "packages/database", testes: false, importa: [] },
];

// Mudou dependência ou config de compilação: todo pacote recompila; os testes ficam para o selo.
const CONFIG_GLOBAL = /^(package\.json|pnpm-lock\.yaml|pnpm-workspace\.yaml|turbo\.json|tsconfig[^/]*\.json|packages\/config\/)/;
const FONTE = /\.(ts|tsx|mts|cts|js|jsx|mjs)$/;

/**
 * @param {string[]} arquivos mudados desde a merge-base (paths do repo)
 * @param {(p: string) => boolean} existe
 * @returns {{ typecheck: string[], testes: Array<{ dir: string, arquivos: string[] }>, global: boolean }}
 */
export function planejar(arquivos, existe = (p) => existsSync(join(RAIZ, p))) {
  const global = arquivos.some((f) => CONFIG_GLOBAL.test(f));
  const de = (dir) => arquivos.filter((f) => f.startsWith(`${dir}/`));
  // pacote afetado: mudou ele mesmo (fora .md) ou fonte de algo que ele importa; config global → todos
  const typecheck = PACOTES.filter(
    (p) =>
      global ||
      de(p.dir).some((f) => !f.endsWith(".md")) ||
      p.importa.some((d) => de(d).some((f) => FONTE.test(f))),
  ).map((p) => p.dir);
  const testes = [];
  for (const p of PACOTES.filter((x) => x.testes)) {
    const candidatos = [...de(p.dir), ...p.importa.flatMap(de)].filter((f) => FONTE.test(f) && existe(f));
    if (candidatos.length) testes.push({ dir: p.dir, arquivos: candidatos });
  }
  return { typecheck, testes, global };
}

function executar(rotulo, cmd, args, cwd) {
  return new Promise((ok) => {
    const t0 = performance.now();
    const filho = spawn(cmd, args, { cwd, env: { ...process.env, FORCE_COLOR: "0", NO_COLOR: "1" }, stdio: ["ignore", "pipe", "pipe"] });
    let saida = "";
    filho.stdout.on("data", (d) => { saida += d; });
    filho.stderr.on("data", (d) => { saida += d; });
    filho.on("close", (code) => ok({ rotulo, ok: code === 0, s: (performance.now() - t0) / 1000, saida }));
  });
}

function buildinfo(dir) {
  return join(RAIZ, dir, "node_modules", ".cache", "sl-tsc.tsbuildinfo");
}
function copiaGlobal(dir) {
  return join(CACHE_TSC, `${dir.replaceAll("/", "__")}.tsbuildinfo`);
}

async function typecheck(dir) {
  const local = buildinfo(dir);
  let semeado = false;
  if (!existsSync(local) && existsSync(copiaGlobal(dir))) {
    mkdirSync(dirname(local), { recursive: true });
    copyFileSync(copiaGlobal(dir), local);
    semeado = true;
  }
  const r = await executar(`tsc ${dir}${semeado ? " (cache semeado)" : existsSync(local) ? "" : " (sem cache: 1ª vez)"}`, "pnpm", [
    "exec", "tsc", "--noEmit", "--incremental", "--tsBuildInfoFile", "node_modules/.cache/sl-tsc.tsbuildinfo", "-p", ".",
  ], join(RAIZ, dir));
  if (r.ok && existsSync(local)) {
    mkdirSync(CACHE_TSC, { recursive: true });
    copyFileSync(local, copiaGlobal(dir));
  }
  return r;
}

async function main() {
  const argv = process.argv.slice(2);
  const { base } = opcoesBase(argv);
  const t0 = performance.now();
  if (!existeRef(base)) {
    console.error(`✗ pre-push-rapido: ${base} não existe — rode git fetch origin main`);
    process.exit(1);
  }
  const plano = planejar(arquivosDaBranch(base));
  const workers = Math.max(1, Number(process.env.SL_WORKERS || 2));
  console.log(
    `Typecheck/testes afetados — tsc: ${plano.typecheck.join(", ") || "nenhum"} · vitest related: ${plano.testes.map((t) => `${t.dir} (${t.arquivos.length})`).join(", ") || "nenhum"} · workers ${workers}`,
  );
  if (plano.global) console.log("  ⚠ mudança de dependência/config: testes de todos os pacotes ficam para o selo (pnpm selo)");
  if (argv.includes("--listar")) return;

  const tarefas = [
    ...plano.typecheck.map((d) => () => typecheck(d)),
    ...plano.testes.map((t) => () =>
      executar(`vitest related ${t.dir}`, "pnpm", [
        "exec", "vitest", "related", "--run", "--passWithNoTests", `--maxWorkers=${workers}`, "--minWorkers=1",
        ...t.arquivos.map((f) => join(RAIZ, f)),
      ], join(RAIZ, t.dir))),
  ];
  // Carga alta (1 worker): uma tarefa por vez. Senão, tudo junto.
  const resultados = [];
  if (workers <= 1) for (const t of tarefas) resultados.push(await t());
  else resultados.push(...(await Promise.all(tarefas.map((t) => t()))));

  for (const r of resultados) console.log(`  ${r.ok ? "✓" : "✗"} ${r.rotulo.padEnd(40)} ${r.s.toFixed(1)} s`);
  const falhas = resultados.filter((r) => !r.ok);
  for (const r of falhas) console.log(`\n── ✗ ${r.rotulo}\n${r.saida.trim().split("\n").slice(-60).join("\n")}`);
  const total = (performance.now() - t0) / 1000;
  console.log(`\n${falhas.length ? "✗" : "✓"} typecheck/testes afetados: ${total.toFixed(1)} s (meta < ${META_SEGUNDOS} s)`);
  if (total > META_SEGUNDOS) console.warn(`⚠ passou da meta de ${META_SEGUNDOS} s (load ${readFileSync("/proc/loadavg", "utf8").split(" ")[0]}).`);
  if (falhas.length) process.exit(1);
}

if (import.meta.url === `file://${process.argv[1]}`) main();
