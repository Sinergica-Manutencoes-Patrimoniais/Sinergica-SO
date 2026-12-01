#!/usr/bin/env node
// E00-S37 — nível b da validação local: banco de verdade, incremental, sobre branch + origin/main.
//
// Pega as classes 4, 5 e 7 do relatório shift-left: migration que só quebra junto com a main
// (1861 recriando a view sem a coluna da 1858 → 42P16, cadeia parada em produção), GRANT/pgTAP
// vermelho, front × banco fora de sincronia (ACOES_SSO, flags de jornada).
//
//   scripts/sl/run --nivel b -- node scripts/sl/db.mjs [--completo] [--do-zero] [--manter] [--sem-fetch]
//
// Passos:
//   1. merge sintético `git merge-tree --write-tree origin/main HEAD` (conflito → para);
//   2. imagem de referência = volume docker com TODAS as migrations da origin/main aplicadas, na
//      imagem do Postgres de produção, identificada pelo hash da pasta de migrations. Existe → reusa.
//      Não existe → parte da referência anterior se a main só ACRESCENTOU migrations (aplica o
//      delta), senão aplica do zero. cron.launch_active_jobs = off (nada de job local disparando);
//   3. clona a referência (≈1 s), sobe só o Postgres e aplica SÓ as migrations novas da árvore
//      mesclada com `supabase migration up` — a mesma regra de ordem da Integration;
//   4. check-acoes-sso + check-jornadas-flags + check-rpcs-sso contra esse banco;
//   5. pgTAP seletivo: testes que a branch tocou + os que citam objetos das migrations novas
//      (--completo: a suíte inteira, como a CI);
//   6. derruba tudo (--manter deixa o banco de pé na porta 57322).
// --do-zero: ignora a referência e aplica a árvore mesclada inteira (migration renumerada/editada).
import { execFileSync, spawnSync } from "node:child_process";
import { createHash } from "node:crypto";
import { existsSync, mkdirSync, readdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { join, resolve } from "node:path";
import { performance } from "node:perf_hooks";
import { buscarBase, existeRef, git, mergeBase, opcoesBase } from "../_git-base.mjs";
import { lerFixadas } from "./ferramentas.mjs";

const RAIZ = resolve(import.meta.dirname, "../..");
const CACHE = process.env.SL_DB_DIR || join(homedir(), ".cache", "sl-db", "sinergica");
const DESLOCAMENTO_PORTAS = 2000; // 553xx → 573xx: não briga com a pilha padrão do repo (55322)
const PORTA_DB = 55322 + DESLOCAMENTO_PORTAS;
const PROJETO_REF = "sl-ref-sinergica";
const PROJETO_TRABALHO = "sl-b-sinergica";
// Só o Postgres: os outros serviços não participam de migration/pgTAP e custam RAM.
const EXCLUIR = "gotrue,realtime,storage-api,imgproxy,kong,mailpit,postgrest,postgres-meta,studio,edge-runtime,logflare,vector,supavisor";
const DIR_MIG = "supabase/migrations";

// ───────────────────────────── funções puras (testadas) ─────────────────────────────

/** `ls-tree` → Map nome → blob, só *.sql. */
export function lerLsTree(saida) {
  const m = new Map();
  for (const linha of saida.split("\n")) {
    const r = /^\d+ blob ([0-9a-f]+)\t(.+\.sql)$/.exec(linha.trim());
    if (r) m.set(r[2], r[1]);
  }
  return m;
}

/**
 * Compara as migrations da main com as da árvore mesclada.
 * @returns {{ novas: string[], alteradas: string[], removidas: string[] }}
 */
export function classificarMigrations(main, mesclada) {
  const novas = [...mesclada.keys()].filter((n) => !main.has(n)).sort();
  const alteradas = [...main.keys()].filter((n) => mesclada.has(n) && mesclada.get(n) !== main.get(n)).sort();
  const removidas = [...main.keys()].filter((n) => !mesclada.has(n)).sort();
  return { novas, alteradas, removidas };
}

/** Chave da referência: conteúdo exato das migrations + versão do CLI + imagem do Postgres. */
export function chaveReferencia(migrations, cli, imagem) {
  const h = createHash("sha256");
  for (const [n, b] of [...migrations].sort(([a], [b]) => a.localeCompare(b))) h.update(`${n}\0${b}\n`);
  h.update(`cli=${cli}\nimagem=${imagem}\n`);
  return h.digest("hex").slice(0, 12);
}

/**
 * Referência anterior que serve de ponto de partida: mesma CLI/imagem, todas as migrations dela
 * estão na main com o mesmo conteúdo, e as que a main tem a mais vêm DEPOIS da última dela.
 * Entre as candidatas, a que tem mais migrations. null → aplicar do zero.
 */
export function escolherBase(alvo, candidatas) {
  const num = (n) => Number(/^(\d+)_/.exec(n)?.[1] ?? Number.NaN);
  let melhor = null;
  for (const c of candidatas) {
    if (c.cli !== alvo.cli || c.imagem !== alvo.imagem) continue;
    const dela = new Map(c.migrations);
    if ([...dela].some(([n, b]) => alvo.migrations.get(n) !== b)) continue;
    const maxDela = Math.max(...[...dela.keys()].map(num));
    const extras = [...alvo.migrations.keys()].filter((n) => !dela.has(n));
    if (extras.some((n) => !(num(n) > maxDela))) continue;
    if (!melhor || dela.size > melhor.migrations.length) melhor = c;
  }
  return melhor;
}

/** Nomes de objetos criados/alterados por SQL de migration (sem schema, ≥ 4 caracteres). */
export function objetosTocados(sql) {
  const limpo = sql.replace(/--[^\n]*/g, " ");
  const nomes = new Set();
  const re =
    /\b(?:create(?:\s+or\s+replace)?\s+(?:function|procedure|view|materialized\s+view|table(?:\s+if\s+not\s+exists)?|type|trigger\s+"?\w+"?\s+\w+(?:\s+or\s+\w+)*\s+on|policy\s+"[^"]+"\s+on|policy\s+\w+\s+on)|alter\s+(?:table|view|function)(?:\s+if\s+exists)?(?:\s+only)?)\s+((?:"?\w+"?\.)?"?\w+"?)/gi;
  // GRANT/REVOKE também mudam comportamento testado (pgTAP de privilégio): pega o objeto do ON.
  const reGrant = /\b(?:grant|revoke)\b[^;]*?\bon\s+(?:function|procedure|table|sequence|view)?\s*((?:"?\w+"?\.)?"?\w+"?)/gi;
  for (const m of [...limpo.matchAll(re), ...limpo.matchAll(reGrant)]) {
    const nome = m[1].replace(/"/g, "").split(".").pop();
    if (nome && nome.length >= 4 && !/^(all|schema|tables|functions)$/i.test(nome)) nomes.add(nome.toLowerCase());
  }
  return [...nomes].sort();
}

/** Testes pgTAP a rodar: os que a branch tocou + os que citam algum objeto tocado. */
export function selecionarTestes(testes, { tocados, objetos }) {
  const sel = new Set(tocados.filter((t) => testes.has(t)));
  if (objetos.length) {
    const re = new RegExp(`\\b(${objetos.map((o) => o.replace(/[^\w]/g, "")).join("|")})\\b`, "i");
    for (const [nome, texto] of testes) if (re.test(texto)) sel.add(nome);
  }
  return [...sel].sort();
}

/** Reescreve o config.toml para um projeto isolado (project_id próprio, portas deslocadas). */
export function isolarConfig(toml, projectId, deslocamento = DESLOCAMENTO_PORTAS) {
  return toml
    .replace(/^project_id = ".*"/m, `project_id = "${projectId}"`)
    .replace(/^(\s*(?:port|shadow_port|inspector_port)\s*=\s*)(\d+)/gm, (_, p, n) => `${p}${Number(n) + deslocamento}`);
}

// ───────────────────────────── execução ─────────────────────────────

const tempos = [];
export async function passo(nome, fn) {
  const t0 = performance.now();
  process.stdout.write(`▸ ${nome}… `);
  try {
    const r = await fn();
    const s = (performance.now() - t0) / 1000;
    tempos.push([nome, s, true]);
    console.log(`ok (${s.toFixed(1)} s)`);
    return r;
  } catch (e) {
    const s = (performance.now() - t0) / 1000;
    tempos.push([nome, s, false]);
    console.log(`FALHOU (${s.toFixed(1)} s)`);
    throw e;
  }
}

export class Falha extends Error {}

export function sh(cmd, args, { cwd = RAIZ, env = process.env, mostrar = false } = {}) {
  const r = spawnSync(cmd, args, { cwd, env, encoding: "utf8", maxBuffer: 256 * 1024 * 1024 });
  if (r.status !== 0) {
    const saida = `${r.stdout ?? ""}${r.stderr ?? ""}`.trim().split("\n").slice(-40).join("\n");
    throw new Falha(`${cmd} ${args.join(" ")}\n${saida}`);
  }
  if (mostrar) process.stdout.write(r.stdout);
  return r.stdout;
}

export const docker = (...args) => sh("docker", args);
export const volumeExiste = (nome) => spawnSync("docker", ["volume", "inspect", nome], { stdio: "ignore" }).status === 0;
export const supabase = (workdir, ...args) => sh("supabase", ["--workdir", workdir, ...args], { cwd: workdir });

export function exportarArvore(arvore, destino, imagem, projectId, deslocamento = DESLOCAMENTO_PORTAS, caminhos = ["supabase"]) {
  rmSync(destino, { recursive: true, force: true });
  mkdirSync(destino, { recursive: true });
  const tar = execFileSync("git", ["archive", "--format=tar", arvore, ...caminhos], { cwd: RAIZ, maxBuffer: 512 * 1024 * 1024 });
  execFileSync("tar", ["-x", "-C", destino], { input: tar });
  const toml = join(destino, "supabase/config.toml");
  writeFileSync(toml, isolarConfig(readFileSync(toml, "utf8"), projectId, deslocamento));
  mkdirSync(join(destino, "supabase/.temp"), { recursive: true });
  writeFileSync(join(destino, "supabase/.temp/postgres-version"), imagem); // imagem de produção
}

export function copiarVolume(de, para, imagem) {
  if (volumeExiste(para)) docker("volume", "rm", "-f", para);
  docker("volume", "create", "--label", "sl.projeto=sinergica", para);
  docker("run", "--rm", "-v", `${de}:/de:ro`, "-v", `${para}:/para`, "--entrypoint", "sh", `public.ecr.aws/supabase/postgres:${imagem}`, "-c", "cp -a /de/. /para/");
}

// Sem `supabase stop`: ele faz `docker container prune` global, que falha ("a prune operation is
// already running") quando outra pilha da VM está parando ao mesmo tempo. Aqui só o que tem o
// rótulo deste projeto é tocado.
export const doProjeto = (tipo, projectId) =>
  sh("docker", [tipo, "ls", "-q", ...(tipo === "container" ? ["-a"] : []), "--filter", `label=com.supabase.cli.project=${projectId}`])
    .split("\n").filter(Boolean);

// O PID 1 do container do banco é um `sh -c` que não repassa SIGTERM: `docker stop` esperaria o
// timeout e mataria o Postgres (cópia só "crash-consistent"). Desliga o Postgres por dentro, limpo.
export function parar(projectId) {
  const db = `supabase_db_${projectId}`;
  // Quando o Postgres sai, o container para junto e o `docker exec` morre com ele: o status do
  // exec não diz nada. O que vale é o container ter parado e o log dizer "database system is shut down".
  docker("update", "--restart=no", db); // o CLI sobe com restart policy: sem isto o Docker religa o banco
  spawnSync("docker", ["exec", "-u", "postgres", db, "pg_ctl", "-D", "/var/lib/postgresql/data", "stop", "-m", "fast", "-w"], { stdio: "ignore" });
  const espera = spawnSync("timeout", ["120", "docker", "wait", db], { encoding: "utf8" });
  if (espera.status !== 0) throw new Falha(`o banco ${db} não parou em 120 s`);
  const log = spawnSync("docker", ["logs", "--tail", "20", db], { encoding: "utf8" });
  if (!/database system is shut down/.test(`${log.stdout}${log.stderr}`)) {
    throw new Falha(`o Postgres de ${db} não registrou desligamento limpo; referência descartada`);
  }
  const ids = doProjeto("container", projectId);
  if (ids.length) docker("stop", "-t", "10", ...ids);
}

export function derrubar(projectId) {
  const conts = doProjeto("container", projectId);
  if (conts.length) spawnSync("docker", ["rm", "-f", "-v", ...conts], { stdio: "ignore" });
  for (const v of [...doProjeto("volume", projectId), `supabase_db_${projectId}`]) {
    spawnSync("docker", ["volume", "rm", "-f", v], { stdio: "ignore" });
  }
  for (const n of doProjeto("network", projectId)) spawnSync("docker", ["network", "rm", n], { stdio: "ignore" });
}

const metaDir = join(CACHE, "refs");
function lerMetas() {
  if (!existsSync(metaDir)) return [];
  return readdirSync(metaDir)
    .filter((n) => n.endsWith(".json"))
    .map((n) => JSON.parse(readFileSync(join(metaDir, n), "utf8")))
    .filter((m) => volumeExiste(m.volume));
}

async function construirReferencia({ dir, base, chave, volume, migrations, imagem }) {
  if (base) {
    await passo(`referência ${chave}: parte da ${base.chave} (+${migrations.size - base.migrations.length} migrations da main)`, () => {
      copiarVolume(base.volume, `supabase_db_${PROJETO_REF}`, imagem);
      supabase(dir, "start", "-x", EXCLUIR);
      supabase(dir, "migration", "up", "--local");
    });
  } else {
    await passo(`referência ${chave}: aplica ${migrations.size} migrations do zero`, () => supabase(dir, "start", "-x", EXCLUIR));
  }
  await passo("referência: desliga pg_cron local e congela o volume", () => {
    // ALTER SYSTEM: só superusuário (supabase_admin), fora de transação; fica no postgresql.auto.conf do volume.
    sh("docker", ["exec", `supabase_db_${PROJETO_REF}`, "psql", "-U", "supabase_admin", "-d", "postgres", "-v", "ON_ERROR_STOP=1", "-q",
      "-c", "alter system set cron.launch_active_jobs = off", "-c", "select pg_reload_conf()"]);
    parar(PROJETO_REF);
    copiarVolume(`supabase_db_${PROJETO_REF}`, volume, imagem); // o original sai no derrubar()
  });
}

/** Garante a referência da árvore `arvore` (main ou, com --do-zero, a mesclada). */
export async function garantirReferencia({ arvore, migrations, cli, imagem, doZero }) {
  const chave = chaveReferencia(migrations, cli, imagem);
  const volume = `sl-ref-sinergica-${chave}`;
  if (volumeExiste(volume)) {
    console.log(`  referência ${chave} já existe (${migrations.size} migrations) — reusando`);
    return volume;
  }
  const base = doZero ? null : escolherBase({ migrations, cli, imagem }, lerMetas().map((m) => ({ ...m, migrations: m.migrations })));
  const dir = join(CACHE, "ref");
  derrubar(PROJETO_REF);
  exportarArvore(arvore, dir, imagem, PROJETO_REF);
  try {
    await construirReferencia({ dir, base, chave, volume, migrations, imagem });
  } finally {
    derrubar(PROJETO_REF); // sucesso ou falha: não deixa container/volume de construção para trás
  }
  mkdirSync(metaDir, { recursive: true });
  writeFileSync(join(metaDir, `${chave}.json`), JSON.stringify({ chave, volume, cli, imagem, migrations: [...migrations], criadaEm: new Date().toISOString() }));
  // Mantém só as 3 mais recentes (cada uma ~200 MB).
  const metas = lerMetas().sort((a, b) => b.criadaEm.localeCompare(a.criadaEm));
  for (const velha of metas.slice(3)) {
    spawnSync("docker", ["volume", "rm", "-f", velha.volume], { stdio: "ignore" });
    rmSync(join(metaDir, `${velha.chave}.json`), { force: true });
  }
  return volume;
}

async function main() {
  const argv = process.argv.slice(2);
  if (process.env.SL_NIVEL !== "b") {
    console.error("✗ rode pelo runner (trava anti-produção, ferramentas fixadas e fila da VM):\n  scripts/sl/run --nivel b -- node scripts/sl/db.mjs");
    process.exit(2);
  }
  const { base, semFetch } = opcoesBase(argv);
  const completo = argv.includes("--completo") || process.env.SL_PGTAP === "todos";
  const doZero = argv.includes("--do-zero");
  const manter = argv.includes("--manter");
  const fixadas = lerFixadas();
  const cli = fixadas.supabase;
  const imagem = fixadas["supabase-postgres"];
  const t0 = performance.now();
  const trabalho = join(CACHE, "trabalho");

  try {
    if (!semFetch) {
      const aviso = buscarBase(base);
      if (aviso) console.warn(`⚠ ${aviso}`);
    }
    if (!existeRef(base)) throw new Falha(`ref ${base} não existe — rode git fetch origin main`);

    const arvore = await passo("merge sintético branch + origin/main", () => {
      const r = spawnSync("git", ["merge-tree", "--write-tree", "--no-messages", base, "HEAD"], { cwd: RAIZ, encoding: "utf8" });
      if (r.status !== 0) {
        throw new Falha(`a branch conflita com ${base}; mescle a main antes:\n${r.stdout.split("\n").slice(1).join("\n")}`);
      }
      return r.stdout.split("\n")[0].trim();
    });

    const naMain = lerLsTree(git(["ls-tree", `${base}:${DIR_MIG}`]));
    const mesclada = lerLsTree(git(["ls-tree", `${arvore}:${DIR_MIG}`]));
    const { novas, alteradas, removidas } = classificarMigrations(naMain, mesclada);
    console.log(`  migrations: ${naMain.size} na main, ${novas.length} nova(s) da branch${novas.length ? `: ${novas.join(", ")}` : ""}`);
    if ((alteradas.length || removidas.length) && !doZero) {
      throw new Falha(
        `a branch altera/remove migration que já está na main (${[...alteradas, ...removidas].join(", ")}).\n` +
          "Migration aplicada não se edita (crie outra). Se for renumeração ainda não publicada, rode com --do-zero.",
      );
    }

    const volumeRef = await garantirReferencia(
      doZero ? { arvore, migrations: mesclada, cli, imagem, doZero } : { arvore: base, migrations: naMain, cli, imagem, doZero },
    );

    await passo("sobe o Postgres a partir da referência", () => {
      derrubar(PROJETO_TRABALHO);
      exportarArvore(arvore, trabalho, imagem, PROJETO_TRABALHO);
      copiarVolume(volumeRef, `supabase_db_${PROJETO_TRABALHO}`, imagem);
      supabase(trabalho, "start", "-x", EXCLUIR);
    });

    if (!doZero && novas.length) {
      await passo(`aplica ${novas.length} migration(s) da branch sobre a main`, () => supabase(trabalho, "migration", "up", "--local"));
    }

    const urlBanco = `postgresql://postgres:postgres@127.0.0.1:${PORTA_DB}/postgres`;
    const envBanco = { ...process.env, SUPABASE_DB_URL: urlBanco, PGHOST: "127.0.0.1", PGPORT: String(PORTA_DB), PGPASSWORD: "postgres", PGUSER: "postgres" };
    await passo("check-acoes-sso (ACOES_SSO do front = config.sso_acoes)", () => sh("node", ["scripts/check-acoes-sso.mjs"], { env: envBanco }));
    await passo("check-jornadas-flags (flags do registro existem no front)", () => sh("node", ["scripts/check-jornadas-flags.mjs"], { env: envBanco }));
    await passo("check-rpcs-sso (RPC ambígua 42702; .rpc() do front sem GRANT)", () => sh("node", ["scripts/check-rpcs-sso.mjs"], { env: envBanco }));

    const dirTestes = join(trabalho, "supabase/tests");
    const testes = new Map(
      readdirSync(dirTestes).filter((n) => n.endsWith(".test.sql")).map((n) => [n, readFileSync(join(dirTestes, n), "utf8")]),
    );
    let alvo;
    if (completo) {
      alvo = [...testes.keys()].sort();
    } else {
      const mb = mergeBase(base);
      const tocados = git(["diff", "--name-only", "--diff-filter=AM", mb, "HEAD", "--", "supabase/tests"])
        .split("\n").filter(Boolean).map((f) => f.split("/").pop());
      const objetos = novas.flatMap((n) => objetosTocados(readFileSync(join(trabalho, DIR_MIG, n), "utf8")));
      alvo = selecionarTestes(testes, { tocados, objetos });
      console.log(`  pgTAP seletivo: ${alvo.length} de ${testes.size} arquivo(s) (tocados pela branch ou citando ${objetos.length} objeto(s) das migrations novas)`);
    }
    if (alvo.length) {
      await passo(`pgTAP (${alvo.length} arquivo(s))`, () =>
        supabase(trabalho, "test", "db", ...alvo.map((n) => `supabase/tests/${n}`)),
      );
    }
  } catch (e) {
    console.error(`\n✗ nível b: ${e instanceof Falha ? e.message : e.stack}`);
    process.exitCode = 1;
  } finally {
    if (manter) { // também na falha: é quando mais se precisa inspecionar o banco
      console.log(`  banco mantido de pé: postgresql://postgres:postgres@127.0.0.1:${PORTA_DB}/postgres (derrube: docker rm -f supabase_db_${PROJETO_TRABALHO})`);
    } else {
      derrubar(PROJETO_TRABALHO);
    }
  }

  const total = (performance.now() - t0) / 1000;
  console.log("\nTempo por passo:");
  for (const [nome, s, ok] of tempos) console.log(`  ${ok ? "✓" : "✗"} ${s.toFixed(1).padStart(6)} s  ${nome}`);
  console.log(`${process.exitCode ? "✗" : "✓"} nível b: ${total.toFixed(1)} s no total`);
}

if (import.meta.url === `file://${process.argv[1]}`) main();
