#!/usr/bin/env node
// E04-S14 — nenhuma data vinda do servidor é formatada com `new Date(x).toLocaleDateString(...)`.
// Coluna `date` chega como "AAAA-MM-DD"; `new Date("2026-12-01")` é meia-noite UTC e, em
// America/Sao_Paulo, vira 30/11 — a competência do dia 1º aparecia como o mês anterior.
// Use `formatarDataBr` / `formatarCompetenciaBr` / `formatarMesExtensoBr` (apps/web/src/lib/data-br.ts),
// que formatam data civil pelos componentes da string e timestamp pelo fuso local.
//
// Permitido (não é parse de string do servidor):
//   new Date().toLocaleDateString(...)                       → agora
//   new Date(ano, mes, dia).toLocaleDateString(...)          → construtor por componentes (local)
//   new Date(`${dia}T00:00:00`).toLocaleDateString(...)      → hora explícita, sem "Z" (local)
// Limite conhecido: o check é por linha; um helper que faz `const d = new Date(valor)` e formata
// adiante não é pego — a varredura de E04-S14 converteu os que existiam para `formatarDataBr`.
import { readdirSync, readFileSync, statSync } from "node:fs";
import { join, relative } from "node:path";

const RAIZ = ["apps/web/src", "apps/portal/src", "packages"];
const IGNORAR_DIR = new Set(["node_modules", "dist", "test-results"]);
const IGNORAR_ARQUIVO = /\.(test|d)\.tsx?$/;
// Exceções: os dois formatam timestamptz (não é data civil, o dia não recua) e carregam dívida
// Biome (a11y em AlterarDiaComVisitasV2; AliasesAtivo é minificado e o formatter o reescreveria
// inteiro). Converter para formatarDataBr quando forem mexidos por outro motivo.
//   AlterarDiaComVisitasV2.tsx → inicio_original / inicio_proposto (timestamptz)
//   AliasesAtivo.tsx           → criado_em (timestamptz)
const IGNORAR_CAMINHO =
  /(calendario-contratual\/AlterarDiaComVisitasV2|codigos-publicos\/AliasesAtivo)\.tsx$/;

function arquivos(dir) {
  let out = [];
  let entradas;
  try {
    entradas = readdirSync(dir);
  } catch {
    return out;
  }
  for (const nome of entradas) {
    if (IGNORAR_DIR.has(nome)) continue;
    const caminho = join(dir, nome);
    const info = statSync(caminho);
    if (info.isDirectory()) out = out.concat(arquivos(caminho));
    else if (/\.tsx?$/.test(nome) && !IGNORAR_ARQUIVO.test(nome)) out.push(caminho);
  }
  return out;
}

const PADRAO = /new Date\(([^()]*)\)\s*\.toLocaleDateString\(/g;
// E04-S14 (classe "hoje em UTC"): o dia/mês de AGORA tirado de `toISOString()` é o de UTC, que
// entre 21h e 0h em America/Sao_Paulo já é o dia seguinte. Use dataIsoLocal/competenciaLocalIso.
const HOJE_EM_UTC = /new Date\(\)\s*\.toISOString\(\)\s*\.(?:slice|substring)\(\s*0\s*,\s*(?:7|8|10)\s*\)/g;

function permitido(argumento) {
  const arg = argumento.trim();
  if (arg === "") return true; // agora
  if (arg.includes(",")) return true; // construtor por componentes
  // template/literal com hora explícita e sem "Z" nem offset: interpretado no fuso local
  if (/T\d{2}:\d{2}/.test(arg) && !/Z|[+-]\d{2}:?\d{2}["'`]/.test(arg)) return true;
  return false;
}

const violacoes = [];
for (const dir of RAIZ) {
  for (const caminho of arquivos(dir)) {
    if (IGNORAR_CAMINHO.test(caminho)) continue;
    const linhas = readFileSync(caminho, "utf8").split("\n");
    linhas.forEach((linha, i) => {
      PADRAO.lastIndex = 0;
      let m = PADRAO.exec(linha);
      while (m) {
        if (!permitido(m[1]))
          violacoes.push({ arquivo: relative(process.cwd(), caminho), linha: i + 1, trecho: m[0] });
        m = PADRAO.exec(linha);
      }
      for (const h of linha.matchAll(HOJE_EM_UTC))
        violacoes.push({ arquivo: relative(process.cwd(), caminho), linha: i + 1, trecho: h[0] });
    });
  }
}

if (violacoes.length === 0) {
  console.log("✓ check-data-civil: 0 new Date(<string>).toLocaleDateString — datas via lib/data-br.");
  process.exit(0);
}
console.error(
  `✗ check-data-civil: ${violacoes.length} ocorrência(s). Use formatarDataBr/formatarCompetenciaBr/dataIsoLocal/competenciaLocalIso (apps/web/src/lib/data-br.ts).\n`,
);
for (const v of violacoes) console.error(`  ${v.arquivo}:${v.linha}: ${v.trecho}`);
process.exit(1);
