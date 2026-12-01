// E00-S35 — contraprova do check-story-id: duas branches pegam o mesmo "maior ID usado + 1".
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdirSync, mkdtempSync, realpathSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import test from "node:test";
import { analisarStoryIds, idsUsados, linhasDuplicadas } from "./check-story-id.mjs";

// Dentro de um hook git (pre-push), o git exporta GIT_DIR/GIT_INDEX_FILE etc. Herdados, eles
// fariam o `git init/commit/checkout` do repositório temporário cair no repositório REAL.
// Por isso todo processo filho roda sem nenhuma variável GIT_*, e cada repo temporário confere
// que o toplevel é ele mesmo antes de escrever qualquer coisa.
const ENV_SEM_GIT = Object.fromEntries(Object.entries(process.env).filter(([k]) => !k.startsWith("GIT_")));
function exigirRepoIsolado(dir) {
  const r = spawnSync("git", ["rev-parse", "--show-toplevel"], { cwd: dir, encoding: "utf8", env: ENV_SEM_GIT });
  assert.equal(realpathSync(r.stdout.trim()), realpathSync(dir), "repo temporário não está isolado; abortando");
}

const SCRIPT = resolve(import.meta.dirname, "check-story-id.mjs");
const ROADMAP = (...ids) =>
  `## E00\n| ID | Título |\n|----|----|\n${ids.map((id) => `| ${id} | algo |`).join("\n")}\n`;

test("idsUsados lê linha do ROADMAP, pasta de spec e migration", () => {
  const ids = idsUsados({
    roadmaps: [ROADMAP("E00-S33")],
    specs: ["E01-S193-pendencias", "_templates", "0001-legado"],
    migrations: ["1926_E01-S212_x.sql", "0001_init.sql"],
  });
  assert.deepEqual([...ids].sort(), ["E00-S33", "E01-S193", "E01-S212"]);
});

test("ID novo só na branch passa", () => {
  const base = new Set(["E00-S33"]);
  const r = analisarStoryIds({ base, head: new Set([...base, "E00-S34"]), main: base });
  assert.deepEqual(r.erros, []);
  assert.deepEqual(r.novosNaBranch, ["E00-S34"]);
});

test("ID novo na branch e na main (desde a merge-base) colide e sugere o próximo", () => {
  const base = new Set(["E00-S33"]);
  const r = analisarStoryIds({
    base,
    head: new Set([...base, "E00-S34"]),
    main: new Set([...base, "E00-S34", "E00-S35"]),
  });
  assert.equal(r.erros.length, 1);
  assert.match(r.erros[0], /^E00-S34: .* Renumere a sua para E00-S36/);
});

test("ID que já existia na merge-base (story antiga tocada pelas duas) não colide", () => {
  const base = new Set(["E01-S193"]);
  assert.deepEqual(analisarStoryIds({ base, head: base, main: base }).erros, []);
});

test("linhasDuplicadas acha a mesma story em duas linhas", () => {
  assert.deepEqual(linhasDuplicadas(ROADMAP("E00-S34", "E00-S33", "E00-S34")), ["E00-S34"]);
  assert.deepEqual(linhasDuplicadas(ROADMAP("E00-S34", "E00-S33")), []);
});

test("ponta a ponta: a main registra o mesmo ID depois da merge-base; a branch é barrada", () => {
  const dir = mkdtempSync(join(tmpdir(), "story-id-"));
  const g = (...args) => {
    const r = spawnSync("git", args, { cwd: dir, encoding: "utf8", env: ENV_SEM_GIT });
    assert.equal(r.status, 0, r.stderr);
  };
  const escrever = (texto, msg) => {
    mkdirSync(join(dir, "docs/epics"), { recursive: true });
    writeFileSync(join(dir, "docs/epics/ROADMAP.md"), texto);
    g("add", ".");
    g("commit", "-qm", msg);
  };
  const rodar = () => spawnSync("node", [SCRIPT, "--base", "main", "--sem-fetch"], { cwd: dir, encoding: "utf8", env: ENV_SEM_GIT });
  try {
    g("init", "-q", "-b", "main");
    exigirRepoIsolado(dir);
    g("config", "user.email", "t@t");
    g("config", "user.name", "t");
    g("config", "commit.gpgsign", "false");
    escrever(ROADMAP("E00-S33"), "base");
    g("checkout", "-qb", "feat/a");
    escrever(ROADMAP("E00-S34", "E00-S33"), "minha story");
    assert.equal(rodar().status, 0);

    g("checkout", "-q", "main");
    escrever(ROADMAP("E00-S34", "E00-S33"), "outra story com o mesmo ID");
    g("checkout", "-q", "feat/a");
    const r = rodar();
    assert.equal(r.status, 1);
    assert.match(r.stderr, /E00-S34: .*Renumere a sua para E00-S35/);
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});
