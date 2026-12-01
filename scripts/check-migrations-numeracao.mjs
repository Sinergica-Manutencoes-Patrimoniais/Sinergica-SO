#!/usr/bin/env node
// E00-S35 — numeração de migration da branch contra a `origin/main` (classe 3 do relatório
// shift-left: 10 commits "renumera" em 3 semanas, colisão só aparecia depois do merge).
//
// O lint-migrations.mjs já pega prefixo duplicado DENTRO da árvore local. Ele não vê a `main`
// andando enquanto a branch está aberta. Aqui, para cada migration que a branch ACRESCENTA
// (desde a merge-base):
//   1. número já usado na main por outro arquivo  → duplicado (some em schema_migrations);
//   2. número ≤ maior número da main               → fora de ordem (o `db push`/Integration recusa
//                                                    ou aplica fora de ordem);
//   3. buraco na própria branch                   → a primeira nova deve ser max(main)+1 e as
//                                                    seguintes, contíguas.
// Sai com a renumeração sugerida. Faz `git fetch` da base antes (use --sem-fetch para pular).
//
// Uso: node scripts/check-migrations-numeracao.mjs [--base origin/main] [--sem-fetch]
import { basename } from "node:path";
import { arquivosDaBranch, buscarBase, existeRef, listarNaRef, opcoesBase } from "./_git-base.mjs";

const DIR = "supabase/migrations";

export function numeroDe(nome) {
  const m = /^(\d+)_/.exec(basename(nome));
  return m ? Number(m[1]) : null;
}

/**
 * @param {{ main: string[], novas: string[] }} entrada  basenames das migrations da main e das
 *   que a branch acrescenta.
 * @returns {{ erros: string[], maxMain: number, sugestao: Array<[string, string]> }}
 */
export function analisarNumeracao({ main, novas }) {
  const naMain = new Map(); // número → nomes
  for (const nome of main) {
    const n = numeroDe(nome);
    if (n === null) continue;
    if (!naMain.has(n)) naMain.set(n, []);
    naMain.get(n).push(nome);
  }
  const maxMain = naMain.size ? Math.max(...naMain.keys()) : 0;
  const nomesMain = new Set(main);

  // Arquivo idêntico já na main (cherry-pick, ou main mesclada depois da merge-base) não é novo.
  const proprias = novas
    .filter((nome) => !nomesMain.has(nome) && numeroDe(nome) !== null)
    .sort((a, b) => numeroDe(a) - numeroDe(b) || a.localeCompare(b));

  const erros = [];
  const vistos = new Map();
  for (const nome of proprias) {
    const n = numeroDe(nome);
    if (naMain.has(n)) {
      erros.push(`${nome}: número ${n} já usado na main por ${naMain.get(n).join(", ")} (duplicado)`);
    } else if (n <= maxMain) {
      erros.push(`${nome}: número ${n} ≤ maior número da main (${maxMain}) — seria aplicada fora de ordem`);
    }
    if (vistos.has(n)) erros.push(`${nome}: número ${n} repetido na própria branch (também em ${vistos.get(n)})`);
    else vistos.set(n, nome);
  }

  // Buraco: só faz sentido avaliar se nada acima já mandou renumerar tudo.
  if (erros.length === 0 && proprias.length) {
    let esperado = maxMain + 1;
    for (const nome of proprias) {
      const n = numeroDe(nome);
      if (n !== esperado) {
        erros.push(`${nome}: buraco na numeração da branch — esperado ${esperado}, encontrado ${n}`);
        break;
      }
      esperado = n + 1;
    }
  }

  const sugestao = [];
  if (erros.length) {
    let proximo = maxMain + 1;
    for (const nome of proprias) {
      const novo = nome.replace(/^\d+/, String(proximo).padStart(4, "0"));
      if (novo !== nome) sugestao.push([nome, novo]);
      proximo += 1;
    }
  }
  return { erros, maxMain, sugestao };
}

function main() {
  const { base, semFetch } = opcoesBase();
  const aviso = semFetch ? null : buscarBase(base);
  if (aviso) console.warn(`⚠ check-migrations-numeracao: ${aviso}`);
  if (!existeRef(base)) {
    console.error(`✗ check-migrations-numeracao: ref ${base} não existe — rode \`git fetch origin main\`.`);
    process.exit(1);
  }

  const main = listarNaRef(base, DIR).filter((n) => n.endsWith(".sql"));
  const novas = arquivosDaBranch(base, { filtro: "A" })
    .filter((f) => f.startsWith(`${DIR}/`) && f.endsWith(".sql"))
    .map((f) => basename(f));

  const { erros, maxMain, sugestao } = analisarNumeracao({ main, novas });
  if (erros.length) {
    console.error(`✗ Numeração de migration contra ${base} (maior número lá: ${maxMain}):`);
    for (const e of erros) console.error(`  • ${e}`);
    if (sugestao.length) {
      console.error("  Renumeração sugerida (git mv; atualize referências ao nome do arquivo):");
      for (const [de, para] of sugestao) console.error(`    git mv ${DIR}/${de} ${DIR}/${para}`);
    }
    process.exit(1);
  }
  console.log(
    `✓ Numeração de migration OK contra ${base}: ${novas.length} nova(s) na branch, maior da main = ${maxMain}.`,
  );
}

if (import.meta.url === `file://${process.argv[1]}`) main();
