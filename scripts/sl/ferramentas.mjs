#!/usr/bin/env node
// E00-S36 — ferramentas da validação local nas versões fixadas em `.tool-versions`.
//
// Por que: a CI fixa o Supabase CLI em 2.114.0 (2.115–2.119 têm o bug 25P01) e esta VM tinha o
// 3.4.0; deno e gitleaks nem estavam instalados, então `deno check` e secret scanning só rodavam
// na CI (classes 11, 13 e 18 do relatório shift-left). Aqui cada binário vai para
// ~/.cache/sl-tools/<nome>/<versão>/ (baixado do release oficial, com checksum SHA-256 conferido),
// sem sudo e sem mexer no PATH global. O runner `scripts/sl/run` põe esses diretórios na frente.
//
// Uso:
//   node scripts/sl/ferramentas.mjs              # verifica; sai 1 se faltar alguma fixada
//   node scripts/sl/ferramentas.mjs --instalar   # baixa as que faltam
//   node scripts/sl/ferramentas.mjs --path       # imprime os diretórios para o PATH (uso do runner)
//   node scripts/sl/ferramentas.mjs --bin deno   # caminho do binário fixado (vazio se não instalado)
//   node scripts/sl/ferramentas.mjs --exec gitleaks -- <args>  # roda o fixado; sem ele, avisa e sai 0
//                                                # (SL_EXIGIR_FERRAMENTAS=1 transforma o aviso em erro)
import { execFileSync, spawnSync } from "node:child_process";
import { createHash } from "node:crypto";
import { chmodSync, existsSync, mkdirSync, mkdtempSync, readFileSync, renameSync, rmSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { join, resolve } from "node:path";

const RAIZ = resolve(import.meta.dirname, "../..");
export const CACHE = process.env.SL_TOOLS_DIR || join(homedir(), ".cache", "sl-tools");

export function lerToolVersions(texto) {
  const versoes = {};
  for (const linha of texto.split("\n")) {
    const limpa = linha.replace(/#.*/, "").trim();
    if (!limpa) continue;
    const [nome, versao] = limpa.split(/\s+/);
    if (nome && versao) versoes[nome] = versao;
  }
  return versoes;
}

/** Onde baixar e como conferir cada ferramenta (só linux x86_64, que é a VM e a CI). */
export const RECEITAS = {
  supabase: (v) => ({
    binario: "supabase",
    url: `https://github.com/supabase/cli/releases/download/v${v}/supabase_${v}_linux_amd64.tar.gz`,
    checksums: `https://github.com/supabase/cli/releases/download/v${v}/checksums.txt`,
    arquivo: `supabase_${v}_linux_amd64.tar.gz`,
    versao: ["--version"],
  }),
  deno: (v) => ({
    binario: "deno",
    url: `https://github.com/denoland/deno/releases/download/v${v}/deno-x86_64-unknown-linux-gnu.zip`,
    checksums: `https://github.com/denoland/deno/releases/download/v${v}/deno-x86_64-unknown-linux-gnu.zip.sha256sum`,
    arquivo: "deno-x86_64-unknown-linux-gnu.zip",
    versao: ["--version"],
  }),
  gitleaks: (v) => ({
    binario: "gitleaks",
    url: `https://github.com/gitleaks/gitleaks/releases/download/v${v}/gitleaks_${v}_linux_x64.tar.gz`,
    checksums: `https://github.com/gitleaks/gitleaks/releases/download/v${v}/gitleaks_${v}_checksums.txt`,
    arquivo: `gitleaks_${v}_linux_x64.tar.gz`,
    versao: ["version"],
  }),
};

/** Procura o hash do arquivo num checksums.txt (`<sha>  <nome>`) ou num .sha256sum de 1 linha. */
export function hashEsperado(textoChecksums, arquivo) {
  for (const linha of textoChecksums.split("\n")) {
    const m = /^([0-9a-f]{64})\s+\*?(\S+)\s*$/i.exec(linha.trim());
    if (m && (m[2] === arquivo || m[2].endsWith(`/${arquivo}`))) return m[1].toLowerCase();
  }
  const unico = /^([0-9a-f]{64})\b/i.exec(textoChecksums.trim());
  return unico && textoChecksums.trim().split("\n").length === 1 ? unico[1].toLowerCase() : null;
}

export function dirDe(nome, versao) {
  return join(CACHE, nome, versao);
}

async function baixar(url) {
  const r = await fetch(url, { redirect: "follow" });
  if (!r.ok) throw new Error(`${url}: HTTP ${r.status}`);
  return Buffer.from(await r.arrayBuffer());
}

async function instalar(nome, versao) {
  const receita = RECEITAS[nome](versao);
  const destino = dirDe(nome, versao);
  const [pacote, checksums] = await Promise.all([baixar(receita.url), baixar(receita.checksums)]);
  const esperado = hashEsperado(checksums.toString("utf8"), receita.arquivo);
  const obtido = createHash("sha256").update(pacote).digest("hex");
  if (!esperado) throw new Error(`${nome} ${versao}: ${receita.arquivo} não está no arquivo de checksums`);
  if (esperado !== obtido) throw new Error(`${nome} ${versao}: checksum não confere (esperado ${esperado}, obtido ${obtido})`);

  // Temporário ao lado do destino: rename entre sistemas de arquivo (/tmp em tmpfs) falha com EXDEV.
  mkdirSync(join(CACHE, nome), { recursive: true });
  const tmp = mkdtempSync(join(CACHE, nome, ".baixando-"));
  try {
    const arquivo = join(tmp, receita.arquivo);
    writeFileSync(arquivo, pacote);
    if (receita.arquivo.endsWith(".zip")) execFileSync("unzip", ["-q", "-o", arquivo, receita.binario, "-d", tmp]);
    else execFileSync("tar", ["-xzf", arquivo, "-C", tmp, receita.binario]);
    mkdirSync(destino, { recursive: true });
    chmodSync(join(tmp, receita.binario), 0o755);
    renameSync(join(tmp, receita.binario), join(destino, receita.binario));
  } finally {
    rmSync(tmp, { recursive: true, force: true });
  }
}

/** Caminho do binário fixado, se instalado; null caso contrário. */
export function binarioFixado(nome, fixadas) {
  if (!RECEITAS[nome] || !fixadas[nome]) return null;
  const bin = join(dirDe(nome, fixadas[nome]), RECEITAS[nome](fixadas[nome]).binario);
  return existsSync(bin) ? bin : null;
}

export function lerFixadas() {
  return lerToolVersions(readFileSync(join(RAIZ, ".tool-versions"), "utf8"));
}

function versaoInstalada(nome, versao) {
  const receita = RECEITAS[nome](versao);
  const bin = join(dirDe(nome, versao), receita.binario);
  if (!existsSync(bin)) return null;
  try {
    return execFileSync(bin, receita.versao, { encoding: "utf8", stdio: ["ignore", "pipe", "pipe"] }).trim().split("\n")[0];
  } catch {
    return null;
  }
}

async function main() {
  const argv = process.argv.slice(2);
  const fixadas = lerFixadas();
  const gerenciadas = Object.keys(fixadas).filter((n) => RECEITAS[n]);

  const iBin = argv.indexOf("--bin");
  if (iBin >= 0) {
    const bin = binarioFixado(argv[iBin + 1], fixadas);
    if (bin) console.log(bin);
    return;
  }
  const iExec = argv.indexOf("--exec");
  if (iExec >= 0) {
    const nome = argv[iExec + 1];
    const resto = argv.slice(iExec + 2);
    const args = resto[0] === "--" ? resto.slice(1) : resto;
    const bin = binarioFixado(nome, fixadas);
    if (!bin) {
      const msg = `${nome} ${fixadas[nome] ?? "?"} (fixado em .tool-versions) não instalado — pulei. Instale: node scripts/sl/ferramentas.mjs --instalar`;
      if (process.env.SL_EXIGIR_FERRAMENTAS === "1") {
        console.error(`✗ ${msg}`);
        process.exit(1);
      }
      console.error(`⚠ ${msg}`);
      return;
    }
    process.exit(spawnSync(bin, args, { stdio: "inherit" }).status ?? 1);
  }

  if (argv.includes("--path")) {
    console.log(gerenciadas.map((n) => dirDe(n, fixadas[n])).join(":"));
    return;
  }

  let faltando = 0;
  for (const nome of gerenciadas) {
    const versao = fixadas[nome];
    let atual = versaoInstalada(nome, versao);
    if (!atual && argv.includes("--instalar")) {
      process.stdout.write(`  ↓ ${nome} ${versao}… `);
      await instalar(nome, versao);
      atual = versaoInstalada(nome, versao);
      console.log(atual ? "ok (checksum conferido)" : "falhou");
    }
    if (!atual || !atual.includes(versao)) {
      faltando += 1;
      console.log(`  ✗ ${nome} ${versao}: ${atual ? `binário responde "${atual}"` : "não instalado"}`);
    } else {
      console.log(`  ✓ ${nome} ${versao}  (${dirDe(nome, versao)})`);
    }
  }

  const nodeFixado = fixadas.nodejs;
  if (nodeFixado && process.versions.node.split(".")[0] !== nodeFixado.split(".")[0]) {
    // Aviso, não recusa: hooks e pnpm usam o node do sistema; a CI usa o 22. Diferença de major
    // já escondeu erro de engine (dependency-cruiser exige ^22||^24).
    console.log(`  ⚠ node ${process.versions.node} (fixado: ${nodeFixado}; a CI usa ${nodeFixado})`);
  }
  if (faltando) {
    console.log(`\n${faltando} ferramenta(s) fora da versão fixada. Rode: node scripts/sl/ferramentas.mjs --instalar`);
    process.exit(1);
  }
}

if (import.meta.url === `file://${process.argv[1]}`) {
  main().catch((e) => {
    console.error(`✗ ferramentas: ${e.message}`);
    process.exit(1);
  });
}
