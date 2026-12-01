// E00-S35 — utilitários git compartilhados pelos gates que comparam a branch com a `origin/main`
// (check-migrations-numeracao, check-story-id, gates-estaticos). Sem dependência externa.
import { execFileSync } from "node:child_process";

export function git(args, { cwd = process.cwd(), timeout = 20_000 } = {}) {
  return execFileSync("git", args, {
    cwd,
    encoding: "utf8",
    timeout,
    stdio: ["ignore", "pipe", "pipe"],
    maxBuffer: 64 * 1024 * 1024,
  }).trim();
}

/**
 * Atualiza a base (`origin/main` por padrão) sem mexer na working tree. Sem rede, segue com a
 * cópia local e avisa: a comparação continua válida contra o que a máquina já conhece.
 * Retorna uma string de aviso, ou null se buscou.
 */
export function buscarBase(base, { cwd } = {}) {
  const m = /^([^/]+)\/(.+)$/.exec(base);
  if (!m) return null; // base local (ex.: um sha); nada a buscar
  const [, remoto, ramo] = m;
  try {
    git(["fetch", "--quiet", "--no-tags", remoto, `+refs/heads/${ramo}:refs/remotes/${remoto}/${ramo}`], {
      cwd,
      timeout: 30_000,
    });
    return null;
  } catch (e) {
    return `não consegui atualizar ${base} (${String(e.message).split("\n")[0]}); comparando com a cópia local`;
  }
}

export function existeRef(ref, { cwd } = {}) {
  try {
    git(["rev-parse", "--verify", "--quiet", `${ref}^{commit}`], { cwd });
    return true;
  } catch {
    return false;
  }
}

export function mergeBase(base, { cwd } = {}) {
  return git(["merge-base", "HEAD", base], { cwd });
}

/** Nomes (só o basename) dos arquivos de um diretório numa ref, sem checkout. */
export function listarNaRef(ref, dir, { cwd } = {}) {
  const saida = git(["ls-tree", "--name-only", `${ref}:${dir}`], { cwd });
  return saida ? saida.split("\n").filter(Boolean) : [];
}

export function lerNaRef(ref, caminho, { cwd } = {}) {
  try {
    return git(["show", `${ref}:${caminho}`], { cwd });
  } catch {
    return "";
  }
}

/** Arquivos que a branch mudou desde a merge-base (commits já feitos; é o que o push envia). */
export function arquivosDaBranch(base, { cwd, filtro = "ACMRD" } = {}) {
  const mb = mergeBase(base, { cwd });
  const saida = git(["diff", "--name-only", "--no-renames", `--diff-filter=${filtro}`, mb, "HEAD"], { cwd });
  return saida ? saida.split("\n").filter(Boolean) : [];
}

/** Lê `--base <ref>` / `--sem-fetch` do argv. Padrão: origin/main e fetch ligado. */
export function opcoesBase(argv = process.argv.slice(2)) {
  const i = argv.indexOf("--base");
  return {
    base: i >= 0 ? argv[i + 1] : process.env.SL_BASE || "origin/main",
    semFetch: argv.includes("--sem-fetch") || process.env.SL_SEM_FETCH === "1",
  };
}
