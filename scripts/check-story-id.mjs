#!/usr/bin/env node
// E00-S35 — ID de story novo na branch que outra branch já registrou na `origin/main`
// (classe 3 do relatório shift-left; precedente: 80748b9c, story renumerada depois do merge).
//
// O fluxo manda pegar "maior ID usado + 1" do épico. Duas sessões em paralelo leem o mesmo
// número. Aqui um ID conta como "usado" numa ref se aparece como linha do ROADMAP
// (`| E0N-S0N |`), pasta `specs/E0N-S0N-*` ou migration `NNNN_E0N-S0N_*`. Colisão = ID que a
// branch introduziu E que a main também introduziu, ambos depois da merge-base.
//
// Uso: node scripts/check-story-id.mjs [--base origin/main] [--sem-fetch]
import { buscarBase, existeRef, lerNaRef, listarNaRef, mergeBase, opcoesBase } from "./_git-base.mjs";

const ID = /E\d{2}-S\d{2,3}/;
const ROADMAPS = ["docs/epics/ROADMAP.md"];

/** IDs registrados num conjunto de fontes já lidas de uma ref. */
export function idsUsados({ roadmaps = [], specs = [], migrations = [] }) {
  const ids = new Set();
  for (const texto of roadmaps) {
    for (const m of texto.matchAll(/^\|\s*(E\d{2}-S\d{2,3})\s*\|/gm)) ids.add(m[1]);
  }
  for (const nome of specs) {
    const m = new RegExp(`^(${ID.source})-`).exec(nome);
    if (m) ids.add(m[1]);
  }
  for (const nome of migrations) {
    const m = new RegExp(`^\\d+_(${ID.source})_`).exec(nome);
    if (m) ids.add(m[1]);
  }
  return ids;
}

/** IDs que aparecem em mais de uma linha do ROADMAP (merge que juntou duas stories homônimas). */
export function linhasDuplicadas(texto) {
  const contagem = new Map();
  for (const m of texto.matchAll(/^\|\s*(E\d{2}-S\d{2,3})\s*\|/gm)) contagem.set(m[1], (contagem.get(m[1]) ?? 0) + 1);
  return [...contagem].filter(([, n]) => n > 1).map(([id]) => id).sort();
}

/**
 * @param {{ base: Set<string>, head: Set<string>, main: Set<string> }} conjuntos
 *   IDs usados na merge-base, na HEAD da branch e na main.
 */
export function analisarStoryIds({ base, head, main }) {
  const daBranch = [...head].filter((id) => !base.has(id));
  const daMain = new Set([...main].filter((id) => !base.has(id)));
  const colisoes = daBranch.filter((id) => daMain.has(id)).sort();
  const erros = colisoes.map((id) => {
    const epico = id.slice(0, 3);
    const maior = Math.max(
      ...[...main, ...head].filter((x) => x.startsWith(`${epico}-`)).map((x) => Number(x.slice(5))),
    );
    const proximo = `${epico}-S${String(maior + 1).padStart(2, "0")}`;
    return (
      `${id}: a branch registrou esta story e a main também (outra branch pegou o mesmo "próximo ID"). ` +
      `Renumere a sua para ${proximo} (ROADMAP, specs/, migrations, commits futuros) — ` +
      "ou, se for a MESMA story, mescle a origin/main na branch."
    );
  });
  return { erros, novosNaBranch: daBranch.sort() };
}

function lerRef(ref) {
  const roadmaps = ROADMAPS.map((p) => lerNaRef(ref, p));
  const seguro = (dir) => {
    try {
      return listarNaRef(ref, dir);
    } catch {
      return [];
    }
  };
  return idsUsados({ roadmaps, specs: seguro("specs"), migrations: seguro("supabase/migrations") });
}

function main() {
  const { base, semFetch } = opcoesBase();
  const aviso = semFetch ? null : buscarBase(base);
  if (aviso) console.warn(`⚠ check-story-id: ${aviso}`);
  if (!existeRef(base)) {
    console.error(`✗ check-story-id: ref ${base} não existe — rode \`git fetch origin main\`.`);
    process.exit(1);
  }
  const mb = mergeBase(base);
  const { erros, novosNaBranch } = analisarStoryIds({
    base: lerRef(mb),
    head: lerRef("HEAD"),
    main: lerRef(base),
  });
  for (const p of ROADMAPS) {
    // Duplicata que a main já tem (legado) não é desta branch; só acusa a que a branch criou.
    const jaNaMain = new Set(linhasDuplicadas(lerNaRef(base, p)));
    for (const id of linhasDuplicadas(lerNaRef("HEAD", p)).filter((x) => !jaNaMain.has(x))) {
      erros.push(`${id}: aparece em mais de uma linha de ${p} — duas stories com o mesmo ID.`);
    }
  }
  if (erros.length) {
    console.error(`✗ ID de story contra ${base}:`);
    for (const e of erros) console.error(`  • ${e}`);
    process.exit(1);
  }
  const lista = novosNaBranch.length ? novosNaBranch.join(", ") : "nenhum";
  console.log(`✓ ID de story OK contra ${base} (novos na branch: ${lista}).`);
}

if (import.meta.url === `file://${process.argv[1]}`) main();
