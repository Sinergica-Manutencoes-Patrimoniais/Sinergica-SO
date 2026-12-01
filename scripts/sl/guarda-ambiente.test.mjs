// E00-S36 — contraprova da trava anti-produção: cada caminho para produção é recusado.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { resolve } from "node:path";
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
