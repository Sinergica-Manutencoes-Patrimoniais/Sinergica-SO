// E00-S36 — contraprovas das travas do runner local e da proteção anti-produção.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { copyFileSync, existsSync, mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import test from "node:test";
import { comandoRemoto, PROJECT_REF_PRODUCAO, verificarAmbiente } from "./guarda-ambiente.mjs";

const jwt = (payload) => `x.${Buffer.from(JSON.stringify(payload)).toString("base64url")}.y`;
const SHIM = resolve(import.meta.dirname, "bin/supabase");

test("ambiente local limpo passa", () => {
  assert.deepEqual(
    verificarAmbiente({ VITE_SUPABASE_URL: "http://127.0.0.1:54321", SUPABASE_DB_URL: "postgresql://postgres:postgres@127.0.0.1:55322/postgres", HOME: "/home/x" }),
    [],
  );
});

test("credencial de projeto remoto é recusada", () => {
  assert.match(verificarAmbiente({ SUPABASE_ACCESS_TOKEN: "sbp_x" })[0], /SUPABASE_ACCESS_TOKEN/);
  assert.match(verificarAmbiente({ SUPABASE_DB_PASSWORD: "x" })[0], /SUPABASE_DB_PASSWORD/);
});

test("qualquer variável com o ref de produção é recusada, inclusive dentro de um JWT", () => {
  assert.ok(verificarAmbiente({ QUALQUER: `https://${PROJECT_REF_PRODUCAO}.supabase.co` }).some((p) => /QUALQUER .*PRODUÇÃO/.test(p)));
  assert.ok(verificarAmbiente({ VITE_SUPABASE_ANON_KEY: jwt({ ref: PROJECT_REF_PRODUCAO }) }).some((p) => /PRODUÇÃO/.test(p)));
});

test("URL de banco/API não local é recusada; o valor nunca aparece na mensagem", () => {
  const problemas = verificarAmbiente({ SUPABASE_DB_URL: "postgresql://u:segredo@db.outro.supabase.co:5432/postgres" });
  assert.match(problemas[0], /SUPABASE_DB_URL não é local/);
  assert.ok(!problemas.join(" ").includes("segredo"));
});

test("PGHOST remoto é recusado; local ou socket passa", () => {
  assert.match(verificarAmbiente({ PGHOST: "db.remoto.com" })[0], /PGHOST não é local/);
  assert.deepEqual(verificarAmbiente({ PGHOST: "127.0.0.1" }), []);
  assert.deepEqual(verificarAmbiente({ PGHOST: "/var/run/postgresql" }), []);
});

test("comandos remotos do CLI são recusados; os locais passam", () => {
  for (const args of [
    ["db", "push"],
    ["--workdir", "/x", "db", "push"],
    ["functions", "deploy", "pcm-api"],
    ["secrets", "set", "A=b"],
    ["migration", "repair", "--status", "applied", "1926"],
    ["db", "reset", "--linked"],
    ["db", "dump"],
    ["link", "--project-ref", "abc"],
    ["db", "lint", "--db-url", "postgresql://u:p@db.remoto.com:5432/postgres"],
  ]) {
    assert.ok(comandoRemoto(args), args.join(" "));
  }
  for (const args of [["start"], ["status", "-o", "env"], ["db", "reset"], ["test", "db"], ["db", "dump", "--local"], ["stop", "--no-backup"]]) {
    assert.equal(comandoRemoto(args), null, args.join(" "));
  }
});

test("o shim recusa `db push` sem TTY mesmo com SL_PERMITIR_REMOTO=1 e não executa nada", () => {
  const r = spawnSync(SHIM, ["db", "push"], {
    encoding: "utf8",
    env: { PATH: process.env.PATH, HOME: process.env.HOME, SL_PERMITIR_REMOTO: "1" },
    stdio: ["pipe", "pipe", "pipe"],
  });
  assert.equal(r.status, 1);
  assert.match(r.stderr, /recusado, nada foi executado/);
});

test("o shim recusa qualquer comando se o ambiente tiver o ref de produção", () => {
  const r = spawnSync(SHIM, ["--version"], {
    encoding: "utf8",
    env: { PATH: process.env.PATH, HOME: process.env.HOME, VITE_SUPABASE_URL: `https://${PROJECT_REF_PRODUCAO}.supabase.co` },
  });
  assert.equal(r.status, 1);
  assert.match(r.stderr, /PRODUÇÃO/);
});

function ambienteRunner(t) {
  const raiz = mkdtempSync(join(tmpdir(), "sl-run-"));
  t.after(() => rmSync(raiz, { recursive: true, force: true }));
  const sl = join(raiz, "scripts/sl");
  mkdirSync(sl, { recursive: true });
  for (const arquivo of ["run", "ferramentas.mjs", "guarda-ambiente.mjs"]) {
    copyFileSync(join(import.meta.dirname, arquivo), join(sl, arquivo));
  }
  // Isola o teste dos binários fixados e das travas dos outros workers.
  writeFileSync(join(raiz, ".tool-versions"), "");
  const run = join(sl, "run");
  const env = {
    PATH: process.env.PATH,
    HOME: raiz,
    SL_LOCKS_DIR: join(raiz, "locks"),
    SL_ESPERA_S: "0",
    SL_MEM_MIN_GB: "0",
    SL_SLOTS: "2",
  };
  return { run, env };
}

test("nível b aninhado no nível c reaproveita as travas do pai", (t) => {
  const { run, env } = ambienteRunner(t);
  // Como no pnpm, spawnSync passa o ambiente ao filho sem repassar os descritores extras.
  const comando = `
    const assert = require("node:assert/strict");
    const { spawnSync } = require("node:child_process");
    const { join } = require("node:path");
    const filho = spawnSync(process.argv[1], ["--nivel", "b", "--", "true"], { encoding: "utf8" });
    assert.equal(filho.status, 0, filho.stderr);
    for (const arquivo of ["sinergica-stack.lock", "vm-heavy.1.lock"]) {
      const concorrente = spawnSync("flock", ["-n", join(process.env.SL_LOCKS_DIR, arquivo), "true"]);
      assert.equal(concorrente.status, 1, arquivo);
    }
  `;
  const pai = spawnSync(run, ["--nivel", "c", "--", process.execPath, "-e", comando, run], {
    encoding: "utf8",
    env,
    timeout: 15_000,
  });
  assert.ifError(pai.error);
  assert.equal(pai.status, 0, pai.stderr);
  assert.equal(existsSync(join(env.SL_LOCKS_DIR, "vm-heavy.2.lock")), false);

  const proximo = spawnSync(run, ["--nivel", "b", "--", "true"], { encoding: "utf8", env, timeout: 15_000 });
  assert.ifError(proximo.error);
  assert.equal(proximo.status, 0, proximo.stderr);
});

test("processo em background não mantém as travas após o runner sair", (t) => {
  const { run, env } = ambienteRunner(t);
  const resultado = spawnSync(run, [
    "--nivel", "c", "--", "bash", "-c", "sleep 30 </dev/null >/dev/null 2>&1 & printf '%s' \"$!\"",
  ], { encoding: "utf8", env, timeout: 15_000 });
  assert.ifError(resultado.error);
  assert.equal(resultado.status, 0, resultado.stderr);
  const pid = Number(resultado.stdout);
  assert.ok(Number.isSafeInteger(pid) && pid > 0, resultado.stdout);
  t.after(() => process.kill(pid, "SIGTERM"));
  process.kill(pid, 0);
  for (const arquivo of ["sinergica-stack.lock", "vm-heavy.1.lock"]) {
    const concorrente = spawnSync("flock", ["-n", join(env.SL_LOCKS_DIR, arquivo), "true"]);
    assert.equal(concorrente.status, 0, arquivo);
  }
});
