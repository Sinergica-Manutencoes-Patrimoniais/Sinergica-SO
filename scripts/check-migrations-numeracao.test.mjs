// E00-S35 — contraprova do check-migrations-numeracao: cada cenário que já escapou para a main
// (duplicado, ≤ max, buraco) falha aqui; o caminho certo passa.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdirSync, mkdtempSync, realpathSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import test from "node:test";
import { analisarNumeracao } from "./check-migrations-numeracao.mjs";

// Dentro de um hook git (pre-push), o git exporta GIT_DIR/GIT_INDEX_FILE etc. Herdados, eles
// fariam o `git init/commit/checkout` do repositório temporário cair no repositório REAL.
// Por isso todo processo filho roda sem nenhuma variável GIT_*, e cada repo temporário confere
// que o toplevel é ele mesmo antes de escrever qualquer coisa.
const ENV_SEM_GIT = Object.fromEntries(Object.entries(process.env).filter(([k]) => !k.startsWith("GIT_")));
function exigirRepoIsolado(dir) {
  const r = spawnSync("git", ["rev-parse", "--show-toplevel"], { cwd: dir, encoding: "utf8", env: ENV_SEM_GIT });
  assert.equal(realpathSync(r.stdout.trim()), realpathSync(dir), "repo temporário não está isolado; abortando");
}

const SCRIPT = resolve(import.meta.dirname, "check-migrations-numeracao.mjs");
const MAIN = ["1923_E01-S193_a.sql", "1924_E00-S27_b.sql", "1926_E01-S193_c.sql"];

test("branch sem migration nova passa", () => {
  assert.deepEqual(analisarNumeracao({ main: MAIN, novas: [] }).erros, []);
});

test("próximo número livre (max+1) e contíguo passa", () => {
  const r = analisarNumeracao({ main: MAIN, novas: ["1927_E00-S34_x.sql", "1928_E00-S34_y.sql"] });
  assert.deepEqual(r.erros, []);
  assert.equal(r.maxMain, 1926);
});

test("número já usado na main é duplicado", () => {
  const { erros, sugestao } = analisarNumeracao({ main: MAIN, novas: ["1926_E00-S34_x.sql"] });
  assert.equal(erros.length, 1);
  assert.match(erros[0], /já usado na main por 1926_E01-S193_c\.sql/);
  assert.deepEqual(sugestao, [["1926_E00-S34_x.sql", "1927_E00-S34_x.sql"]]);
});

test("número livre mas ≤ max da main (buraco antigo da main) é fora de ordem", () => {
  const { erros } = analisarNumeracao({ main: MAIN, novas: ["1925_E00-S34_x.sql"] });
  assert.equal(erros.length, 1);
  assert.match(erros[0], /≤ maior número da main \(1926\)/);
});

test("buraco na própria branch (pula o max+1) falha", () => {
  const { erros } = analisarNumeracao({ main: MAIN, novas: ["1928_E00-S34_x.sql"] });
  assert.match(erros[0], /buraco .* esperado 1927, encontrado 1928/);
});

test("buraco entre duas migrations da branch falha", () => {
  const { erros } = analisarNumeracao({ main: MAIN, novas: ["1927_E00-S34_x.sql", "1929_E00-S34_y.sql"] });
  assert.match(erros[0], /esperado 1928, encontrado 1929/);
});

test("número repetido dentro da branch falha", () => {
  const { erros } = analisarNumeracao({ main: MAIN, novas: ["1927_E00-S34_x.sql", "1927_E00-S35_y.sql"] });
  assert.ok(erros.some((e) => /repetido na própria branch/.test(e)));
});

test("arquivo idêntico ao da main (main mesclada) não conta como novo", () => {
  assert.deepEqual(analisarNumeracao({ main: MAIN, novas: ["1926_E01-S193_c.sql"] }).erros, []);
});

// ── ponta a ponta num repositório git temporário: a main anda enquanto a branch está aberta ──
function repo() {
  const dir = mkdtempSync(join(tmpdir(), "mig-num-"));
  const g = (...args) => {
    const r = spawnSync("git", args, { cwd: dir, encoding: "utf8", env: ENV_SEM_GIT });
    assert.equal(r.status, 0, r.stderr);
  };
  const add = (nome) => {
    mkdirSync(join(dir, "supabase/migrations"), { recursive: true });
    writeFileSync(join(dir, "supabase/migrations", nome), "select 1;\n");
    g("add", ".");
    g("commit", "-qm", nome);
  };
  g("init", "-q", "-b", "main");
  exigirRepoIsolado(dir);
  g("config", "user.email", "t@t");
  g("config", "user.name", "t");
  g("config", "commit.gpgsign", "false");
  return { dir, g, add, rodar: () => spawnSync("node", [SCRIPT, "--base", "main", "--sem-fetch"], { cwd: dir, encoding: "utf8", env: ENV_SEM_GIT }) };
}

test("ponta a ponta: duas branches pegam o mesmo 'próximo' número; a segunda é barrada", () => {
  const { dir, g, add, rodar } = repo();
  try {
    add("0001_E00-S01_base.sql");
    g("checkout", "-qb", "feat/a");
    add("0002_E00-S02_minha.sql");
    assert.equal(rodar().status, 0, "antes de a main andar, 0002 é o próximo livre");

    g("checkout", "-q", "main");
    add("0002_E00-S03_outra.sql"); // outra branch mesclou primeiro
    g("checkout", "-q", "feat/a");
    const r = rodar();
    assert.equal(r.status, 1);
    assert.match(r.stderr, /0002_E00-S02_minha\.sql: número 2 já usado na main/);
    assert.match(r.stderr, /git mv supabase\/migrations\/0002_E00-S02_minha\.sql supabase\/migrations\/0003_E00-S02_minha\.sql/);

    g("mv", "supabase/migrations/0002_E00-S02_minha.sql", "supabase/migrations/0003_E00-S02_minha.sql");
    g("commit", "-qm", "renumera");
    assert.equal(rodar().status, 0, "renumerada para max+1, passa");
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});
