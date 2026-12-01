#!/usr/bin/env node
// E00-S41 — nível c enxuto e persistente: pilha Supabase local para E2E e navegação, que fica de pé
// entre suítes e volta ao estado pós-massa em segundos.
//
//   scripts/sl/run --nivel c -- node scripts/sl/e2e.mjs subir [--massa e2e|caderno] [--jornadas a,b|todas] [--edge] [--recriar]
//   scripts/sl/run --nivel c -- node scripts/sl/e2e.mjs reset            # volta ao snapshot pós-massa
//   scripts/sl/run --nivel c -- node scripts/sl/e2e.mjs rodar [-- <args do playwright>]   # reset + suíte
//   scripts/sl/run --nivel c -- node scripts/sl/e2e.mjs auvo-retorno "Título" [chamado_id] [status]
//   node scripts/sl/e2e.mjs status | chamadas | derrubar [--tudo]       # sem fila (nível a)
//   (atalho: pnpm e2e:sl <subcomando>)
//
// Diferenças para o `supabase start` do zero e para o subir-caderno-local.sh (que continua sendo o do
// caderno e não é tocado aqui; daqui só se LÊ a massa, os gates e o simulador do Auvo dele):
//   • banco: clona a referência do nível b (todas as migrations da origin/main já aplicadas, imagem
//     de produção, pg_cron DESLIGADO) e aplica só as migrations novas da branch (merge sintético);
//   • enxuto: sem studio, realtime, imgproxy, logflare, vector, supavisor, postgres-meta; edge-runtime
//     só com --edge, e aí com o stub das integrações (E00-S40) na rede da pilha;
//   • limites: memória e CPU por container (docker update);
//   • persistente: projeto `sl-e2e-sinergica`, portas 575xx; `subir` com a pilha de pé não recria;
//   • snapshot pós-massa: cópia do volume do banco logo após a massa; `reset` restaura em segundos.
// Nunca toca em outra pilha: só no que tem o rótulo deste projeto.
import { spawnSync } from "node:child_process";
import { existsSync, readFileSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { join, resolve } from "node:path";
import { performance } from "node:perf_hooks";
import { buscarBase, existeRef, git, opcoesBase } from "../_git-base.mjs";
import {
  classificarMigrations,
  copiarVolume,
  derrubar,
  docker,
  exportarArvore,
  Falha,
  garantirReferencia,
  lerLsTree,
  sh,
  supabase,
  volumeExiste,
} from "./db.mjs";
import { lerFixadas } from "./ferramentas.mjs";

const RAIZ = resolve(import.meta.dirname, "../..");
const CACHE = process.env.SL_DB_DIR || join(homedir(), ".cache", "sl-db", "sinergica");
export const PROJETO = "sl-e2e-sinergica";
export const DESLOCAMENTO = 2200; // 553xx → 575xx (o caderno usa 574xx; o nível b, 573xx)
const WORKDIR = join(CACHE, "e2e");
const DB = `supabase_db_${PROJETO}`;
const CADERNO = join(RAIZ, "apps/web/e2e-infra/caderno");
const EXCLUIR_SEMPRE = ["studio", "imgproxy", "logflare", "vector", "supavisor", "postgres-meta", "realtime"];

/** Limites por serviço (nome do container sem o sufixo do projeto). Medidos com a suíte rodando: ~2x o pico. */
export const LIMITES = {
  supabase_db: { memoria: "1536m", cpus: "2" },
  supabase_kong: { memoria: "384m", cpus: "1" },
  supabase_auth: { memoria: "256m", cpus: "0.5" },
  supabase_rest: { memoria: "256m", cpus: "1" },
  supabase_storage: { memoria: "384m", cpus: "0.5" },
  supabase_inbucket: { memoria: "128m", cpus: "0.25" },
  supabase_edge_runtime: { memoria: "768m", cpus: "1" },
};

export const MASSAS = {
  e2e: { arquivo: "apps/web/e2e-infra/seed-e2e.sql", opcao: "app.e2e_permitir_seed" },
  caderno: { arquivo: "apps/web/e2e-infra/caderno/seed-caderno.sql", opcao: "app.caderno_permitir_seed" },
};

export function excluir({ edge }) {
  return [...EXCLUIR_SEMPRE, ...(edge ? [] : ["edge-runtime"])].join(",");
}

/** Gates de uma lista de jornadas (arquivos .gates do caderno), sem comentário nem linha vazia. */
export function lerGates(texto) {
  return texto.split("\n").map((l) => l.replace(/#.*/, "").trim()).filter(Boolean);
}

const snapshot = (massa) => `sl-e2e-snap-${massa}`;
const estadoArq = join(CACHE, "e2e-estado.json");
const lerEstado = () => (existsSync(estadoArq) ? JSON.parse(readFileSync(estadoArq, "utf8")) : {});
const gravarEstado = (e) => writeFileSync(estadoArq, JSON.stringify(e, null, 2));

const rodando = (nome) =>
  spawnSync("docker", ["inspect", "-f", "{{.State.Running}}", nome], { encoding: "utf8" }).stdout.trim() === "true";

function containersDoProjeto() {
  return sh("docker", ["ps", "-a", "--filter", `label=com.supabase.cli.project=${PROJETO}`, "--format", "{{.Names}}"])
    .split("\n")
    .filter(Boolean);
}

function psql(sqlOuArquivo, { opcao, vars = {}, arquivo = false } = {}) {
  const args = ["exec", "-i", ...(opcao ? ["-e", `PGOPTIONS=-c ${opcao}=sim`] : []), DB, "psql", "-U", "postgres", "-d", "postgres", "-v", "ON_ERROR_STOP=1", "-q", "-At"];
  for (const [k, v] of Object.entries(vars)) args.push("-v", `${k}=${v}`);
  if (!arquivo) args.push("-c", sqlOuArquivo);
  const r = spawnSync("docker", args, { encoding: "utf8", input: arquivo ? readFileSync(sqlOuArquivo) : undefined, maxBuffer: 64 * 1024 * 1024 });
  if (r.status !== 0) throw new Falha(`psql falhou: ${(r.stderr || r.stdout).trim().split("\n").slice(-15).join("\n")}`);
  return r.stdout;
}

/** Espera o healthcheck do Docker (não só o pg_isready): `supabase status` recusa container "starting". */
function esperarBanco() {
  for (let i = 0; i < 240; i++) {
    const saude = spawnSync("docker", ["inspect", "-f", "{{.State.Health.Status}}", DB], { encoding: "utf8" }).stdout.trim();
    if (saude === "healthy") return;
    spawnSync("sleep", ["0.5"]);
  }
  throw new Falha(`${DB} não ficou saudável em 120 s`);
}

/** Para só o Postgres, limpo (pg_ctl dentro; o container para junto). Os outros serviços ficam de pé. */
function pararBanco() {
  docker("update", "--restart=no", DB);
  spawnSync("docker", ["exec", "-u", "postgres", DB, "pg_ctl", "-D", "/var/lib/postgresql/data", "stop", "-m", "fast", "-w"], { stdio: "ignore" });
  const r = spawnSync("timeout", ["120", "docker", "wait", DB], { encoding: "utf8" });
  if (r.status !== 0) throw new Falha(`${DB} não parou`);
}

function religarBanco() {
  docker("start", DB);
  esperarBanco();
}

function tempo(rotulo, fn) {
  const t0 = performance.now();
  const r = fn();
  console.log(`  ✓ ${rotulo} (${((performance.now() - t0) / 1000).toFixed(1)} s)`);
  return r;
}

function statusEnv() {
  const env = supabase(WORKDIR, "status", "-o", "env");
  const ler = (k) => new RegExp(`^${k}="?([^"\\n]*)"?$`, "m").exec(env)?.[1];
  return { apiUrl: ler("API_URL"), anonKey: ler("ANON_KEY"), dbUrl: ler("DB_URL") };
}

function guardaAntiProducao({ apiUrl, anonKey }) {
  const r = spawnSync(
    "node",
    ["--experimental-strip-types", "-e", `import("./e2e-infra/guarda-banco.ts").then(({ verificarBancoE2E }) => verificarBancoE2E({ url: process.env.U, chaveAnon: process.env.K })).catch((e) => { console.error(e.message); process.exit(1); })`],
    { cwd: join(RAIZ, "apps/web"), env: { ...process.env, U: apiUrl, K: anonKey }, encoding: "utf8" },
  );
  if (r.status !== 0) throw new Falha(`trava anti-produção recusou ${apiUrl}: ${r.stderr.trim()}`);
  const rotulo = sh("docker", ["inspect", "-f", '{{index .Config.Labels "com.supabase.cli.project"}}', DB]).trim();
  if (rotulo !== PROJETO) throw new Falha(`${DB} não é da pilha ${PROJETO}`);
}

function aplicarLimites() {
  for (const nome of containersDoProjeto()) {
    const servico = nome.replace(`_${PROJETO}`, "");
    const l = LIMITES[servico];
    if (!l) continue;
    docker("update", "--memory", l.memoria, "--memory-swap", l.memoria, "--cpus", l.cpus, nome);
  }
}

async function subir(argv) {
  const massa = argv.includes("--massa") ? argv[argv.indexOf("--massa") + 1] : "e2e";
  if (!MASSAS[massa]) throw new Falha(`massa desconhecida: ${massa} (e2e|caderno)`);
  let jornadas = argv.includes("--jornadas") ? argv[argv.indexOf("--jornadas") + 1] : "";
  if (jornadas === "todas") jornadas = "estrutura,levantamento,backlog,plano,retorno,chamado-1n,visita,despesas";
  const edge = argv.includes("--edge");
  const estado = lerEstado();

  if (rodando(DB) && !argv.includes("--recriar")) {
    console.log(`pilha ${PROJETO} já de pé (massa ${estado.massa ?? "?"}). Use reset para massa limpa ou --recriar.`);
    return;
  }
  const { base, semFetch } = opcoesBase(argv);
  if (!semFetch) {
    const aviso = buscarBase(base);
    if (aviso) console.warn(`⚠ ${aviso}`);
  }
  if (!existeRef(base)) throw new Falha(`ref ${base} não existe`);
  const fixadas = lerFixadas();
  const imagem = fixadas["supabase-postgres"];
  const t0 = performance.now();

  derrubar(PROJETO);
  const r = spawnSync("git", ["merge-tree", "--write-tree", "--no-messages", base, "HEAD"], { cwd: RAIZ, encoding: "utf8" });
  if (r.status !== 0) throw new Falha(`a branch conflita com ${base}; mescle a main antes`);
  const arvore = r.stdout.split("\n")[0].trim();
  const naMain = lerLsTree(git(["ls-tree", `${base}:supabase/migrations`]));
  const mesclada = lerLsTree(git(["ls-tree", `${arvore}:supabase/migrations`]));
  const { novas, alteradas, removidas } = classificarMigrations(naMain, mesclada);
  if (alteradas.length || removidas.length) throw new Falha(`a branch altera/remove migration da main: ${[...alteradas, ...removidas].join(", ")}`);

  const volumeRef = await garantirReferencia({ arvore: base, migrations: naMain, cli: fixadas.supabase, imagem, doZero: false });
  tempo("árvore mesclada exportada e referência clonada", () => {
    // apps/web/src: 20 imports das Edge Functions apontam para lá (domínio compartilhado com o front).
    exportarArvore(arvore, WORKDIR, imagem, PROJETO, DESLOCAMENTO, edge ? ["supabase", "apps/web/src"] : ["supabase"]);
    if (edge) {
      // O edge-runtime fala com o stub (E00-S40) pelo nome do container, na rede da pilha.
      const toml = join(WORKDIR, "supabase/config.toml");
      writeFileSync(toml, `${readFileSync(toml, "utf8")}\n[edge_runtime.secrets]\nINTEGRACOES_STUB_URL = "http://sl-stub-${PROJETO}:57490"\n` +
          // Credenciais FICTÍCIAS: o cliente do Auvo exige as variáveis antes do login, que vai ao stub.
          'AUVO_API_KEY = "stub-auvo-api-key"\nAUVO_USER_TOKEN = "stub-auvo-user-token"\n');
    }
    copiarVolume(volumeRef, DB, imagem);
  });
  tempo(`supabase start -x ${excluir({ edge })}`, () => supabase(WORKDIR, "start", "-x", excluir({ edge })));
  if (novas.length) tempo(`${novas.length} migration(s) da branch`, () => supabase(WORKDIR, "migration", "up", "--local"));
  tempo("limites de memória/CPU por container", aplicarLimites);
  if (edge) tempo("stub das integrações na rede da pilha", () => sh(join(RAIZ, "scripts/sl/stub-container.sh"), [PROJETO]));

  const env = statusEnv();
  guardaAntiProducao(env);
  const cron = psql("show cron.launch_active_jobs").trim();
  if (cron !== "off") throw new Falha(`pg_cron ligado (${cron}): a referência deveria vir com cron.launch_active_jobs = off`);

  tempo(`massa ${massa}`, () => {
    psql(join(RAIZ, MASSAS[massa].arquivo), { opcao: MASSAS[massa].opcao, arquivo: true });
    if (massa === "caderno") {
      const gates = ["rodada", ...jornadas.split(",").filter(Boolean)].flatMap((j) => {
        const f = join(CADERNO, "jornadas", `${j}.gates`);
        if (!existsSync(f)) throw new Falha(`jornada desconhecida: ${j}`);
        return lerGates(readFileSync(f, "utf8"));
      });
      if (gates.length) psql(join(CADERNO, "abrir-gates.sql"), { opcao: MASSAS.caderno.opcao, vars: { gates: gates.join(",") }, arquivo: true });
    }
  });
  tempo("snapshot pós-massa", () => {
    pararBanco();
    copiarVolume(DB, snapshot(massa), imagem);
    religarBanco();
  });
  gravarEstado({ massa, jornadas, edge, arvore, novas, apiUrl: env.apiUrl, criadaEm: new Date().toISOString() });
  console.log(`\n✓ pilha ${PROJETO} de pé em ${((performance.now() - t0) / 1000).toFixed(0)} s — API ${env.apiUrl} · massa ${massa}${edge ? " · edge + stub" : ""}`);
  console.log("  reset: pnpm e2e:sl reset · suíte: pnpm e2e:sl rodar · derrubar: pnpm e2e:sl derrubar");
}

function reset() {
  const { massa } = lerEstado();
  if (!massa || !volumeExiste(snapshot(massa))) throw new Falha("sem snapshot: rode subir primeiro");
  if (!containersDoProjeto().includes(DB)) throw new Falha(`${DB} não existe: rode subir`);
  const t0 = performance.now();
  if (rodando(DB)) pararBanco();
  const imagem = lerFixadas()["supabase-postgres"];
  // O volume está montado no container parado: troca o CONTEÚDO, não o volume.
  docker("run", "--rm", "-v", `${snapshot(massa)}:/de:ro`, "-v", `${DB}:/para`, "--entrypoint", "sh", `public.ecr.aws/supabase/postgres:${imagem}`, "-c", "find /para -mindepth 1 -delete && cp -a /de/. /para/");
  religarBanco();
  console.log(`✓ reset para o snapshot pós-massa ${massa} em ${((performance.now() - t0) / 1000).toFixed(1)} s`);
}

function rodar(argv) {
  reset();
  const i = argv.indexOf("--");
  const args = i >= 0 ? argv.slice(i + 1) : [];
  // Mesmo script da suíte E2E padrão (trava anti-produção + seed-e2e + playwright), apontado para esta pilha.
  const r = spawnSync(join(RAIZ, "apps/web/e2e-infra/rodar-e2e-local.sh"), args, {
    stdio: "inherit",
    // Porta própria do dev server: a 5179 padrão costuma estar com a suíte de outro worker.
    env: { ...process.env, SUPABASE_WORKDIR: WORKDIR, E2E_PORTA: process.env.E2E_PORTA ?? "5195" },
  });
  process.exitCode = r.status ?? 1;
}

function auvoRetorno(argv) {
  const [titulo, chamado = "", status = "concluida"] = argv;
  if (!titulo) throw new Falha('uso: auvo-retorno "Título da tarefa" [chamado_id] [aberta|em_andamento|concluida]');
  if (lerEstado().massa !== "caderno") throw new Falha("o simulador do Auvo precisa da massa do caderno (subir --massa caderno)");
  process.stdout.write(psql(join(CADERNO, "simular-retorno-auvo.sql"), { opcao: MASSAS.caderno.opcao, vars: { titulo, chamado, status }, arquivo: true }));
}

function chamadas() {
  const nome = `sl-stub-${PROJETO}`;
  const porta = spawnSync("docker", ["port", nome, "57490/tcp"], { encoding: "utf8" }).stdout.split("\n")[0]?.split(":").pop();
  if (!porta) throw new Falha("stub não está de pé (subir --edge)");
  const r = spawnSync("curl", ["-fsS", `http://127.0.0.1:${porta}/__calls`], { encoding: "utf8" });
  process.stdout.write(`${r.stdout}\n`);
}

function status() {
  const e = lerEstado();
  console.log(`pilha ${PROJETO}: ${rodando(DB) ? "de pé" : "parada"} · massa ${e.massa ?? "-"} · edge ${e.edge ? "sim" : "não"} · criada ${e.criadaEm ?? "-"}`);
  const nomes = containersDoProjeto();
  if (nomes.length) process.stdout.write(sh("docker", ["stats", "--no-stream", "--format", "  {{.Name}}\t{{.MemUsage}}\t{{.CPUPerc}}", ...nomes]));
}

function derrubarTudo(argv) {
  sh(join(RAIZ, "scripts/sl/stub-container.sh"), [PROJETO, "derrubar"]);
  derrubar(PROJETO);
  if (argv.includes("--tudo")) for (const m of Object.keys(MASSAS)) spawnSync("docker", ["volume", "rm", "-f", snapshot(m)], { stdio: "ignore" });
  console.log(`✓ ${PROJETO} derrubada${argv.includes("--tudo") ? " (snapshots apagados)" : " (snapshots mantidos; --tudo apaga)"}`);
}

async function main() {
  const [cmd, ...argv] = process.argv.slice(2);
  const pesados = new Set(["subir", "reset", "rodar"]);
  if (pesados.has(cmd) && process.env.SL_NIVEL !== "c") {
    console.error(`✗ rode pelo runner: scripts/sl/run --nivel c -- node scripts/sl/e2e.mjs ${cmd} (ou pnpm e2e:sl ${cmd})`);
    process.exit(2);
  }
  try {
    if (cmd === "subir") await subir(argv);
    else if (cmd === "reset") reset();
    else if (cmd === "rodar") rodar(argv);
    else if (cmd === "auvo-retorno") auvoRetorno(argv);
    else if (cmd === "chamadas") chamadas();
    else if (cmd === "status") status();
    else if (cmd === "derrubar") derrubarTudo(argv);
    else {
      console.error("uso: e2e.mjs subir|reset|rodar|auvo-retorno|chamadas|status|derrubar (ver o cabeçalho)");
      process.exit(2);
    }
  } catch (e) {
    console.error(`✗ ${e instanceof Falha ? e.message : e.stack}`);
    process.exit(1);
  }
}

if (import.meta.url === `file://${process.argv[1]}`) main();
