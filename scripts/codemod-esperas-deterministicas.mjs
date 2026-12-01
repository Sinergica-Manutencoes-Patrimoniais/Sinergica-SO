#!/usr/bin/env node
// E00-S39 — troca esperas de RELÓGIO por esperas de ESTADO em testes de componente.
//
//   X.findByY(args)     → esperarElemento(() => X.queryByY(args))
//   X.findAllByY(args)  → esperarElemento(() => { const r = X.queryAllByY(args); return r.length ? r : null; })
//   waitFor(cb[, opts]) → esperarSemErro(cb)
// e ajusta os imports (helpers de apps/web/src/test-utils/esperar.ts; `waitFor` sai se não sobrar uso).
// Motivo: findBy*/waitFor desistem após 1 s de relógio e falham só porque a VM está carregada
// (README, "Teste sob carga"). Opções de prazo (`{ timeout }`) são descartadas de propósito.
//
// Uso: node scripts/codemod-esperas-deterministicas.mjs <arquivo.test.tsx>…
import { readFileSync, writeFileSync } from "node:fs";
import { dirname, relative, resolve } from "node:path";

const RAIZ = resolve(import.meta.dirname, "..");
const HELPER = resolve(RAIZ, "apps/web/src/test-utils/esperar.ts");

/** Índice do parêntese que fecha o que abre em `i`, pulando strings, template e regex literais. */
export function fechaParenteses(s, i) {
  let prof = 0;
  for (let k = i; k < s.length; k++) {
    const c = s[k];
    if (c === '"' || c === "'" || c === "`") {
      for (k++; k < s.length && s[k] !== c; k++) if (s[k] === "\\") k++;
      continue;
    }
    if (c === "/" && /[(,:=!&|?{}\[;\s]/.test(s[k - 1] ?? "") && s[k + 1] !== "/" && s[k + 1] !== "*") {
      // regex literal: anda até a barra não escapada fora de classe
      let classe = false;
      for (k++; k < s.length; k++) {
        if (s[k] === "\\") k++;
        else if (s[k] === "[") classe = true;
        else if (s[k] === "]") classe = false;
        else if (s[k] === "/" && !classe) break;
      }
      continue;
    }
    if (c === "(") prof++;
    else if (c === ")" && --prof === 0) return k;
  }
  return -1;
}

/** Início da expressão-objeto antes de `.findBy…` (identificador, ou chamada como `within(x)`). */
function inicioDoObjeto(s, fim) {
  let k = fim;
  if (s[k - 1] === ")") {
    let prof = 0;
    for (k = k - 1; k >= 0; k--) {
      if (s[k] === ")") prof++;
      else if (s[k] === "(" && --prof === 0) break;
    }
  }
  while (k > 0 && /[\w$.]/.test(s[k - 1])) k--;
  return k;
}

/** Divide os argumentos no primeiro nível (para descartar o 3º argumento de opções). */
function argumentos(texto) {
  const partes = [];
  let prof = 0;
  let atual = "";
  for (let k = 0; k < texto.length; k++) {
    const c = texto[k];
    if (c === '"' || c === "'" || c === "`") {
      const j = (() => {
        let m = k + 1;
        for (; m < texto.length && texto[m] !== c; m++) if (texto[m] === "\\") m++;
        return m;
      })();
      atual += texto.slice(k, j + 1);
      k = j;
      continue;
    }
    if ("([{".includes(c)) prof++;
    if (")]}".includes(c)) prof--;
    if (c === "," && prof === 0) {
      partes.push(atual);
      atual = "";
    } else atual += c;
  }
  if (atual.trim()) partes.push(atual);
  return partes.map((p) => p.trim()).filter(Boolean);
}

export function transformar(codigo, caminhoArquivo = "x.test.tsx") {
  let s = codigo;
  let trocas = 0;
  // findBy / findAllBy, do fim para o começo (índices estáveis)
  const ocorrencias = [...s.matchAll(/\.find(All)?By([A-Z]\w*)\(/g)].reverse();
  for (const m of ocorrencias) {
    const abre = m.index + m[0].length - 1;
    const fecha = fechaParenteses(s, abre);
    if (fecha < 0) continue;
    const ini = inicioDoObjeto(s, m.index);
    const objeto = s.slice(ini, m.index);
    const args = argumentos(s.slice(abre + 1, fecha)).slice(0, 2).join(", ");
    const consulta = `${objeto}.query${m[1] ? "All" : ""}By${m[2]}(${args})`;
    const novo = m[1]
      ? `esperarElemento(() => { const r = ${consulta}; return r.length ? r : null; })`
      : `esperarElemento(() => ${consulta})`;
    s = s.slice(0, ini) + novo + s.slice(fecha + 1);
    trocas++;
  }
  // waitFor(cb, opts?) → esperarSemErro(cb)
  for (const m of [...s.matchAll(/(?<![\w.])waitFor\(/g)].reverse()) {
    const abre = m.index + m[0].length - 1;
    const fecha = fechaParenteses(s, abre);
    if (fecha < 0) continue;
    const [cb] = argumentos(s.slice(abre + 1, fecha));
    s = `${s.slice(0, m.index)}esperarSemErro(${cb})${s.slice(fecha + 1)}`;
    trocas++;
  }
  if (!trocas) return { codigo, trocas };

  // imports: tira waitFor do @testing-library/react se não sobrou uso; acrescenta os helpers
  s = s.replace(/import\s*\{([^}]*)\}\s*from\s*"@testing-library\/react";/, (todo, nomes) => {
    const lista = nomes.split(",").map((n) => n.trim()).filter(Boolean);
    const restantes = lista.filter((n) => n !== "waitFor" || /(?<![\w.])waitFor\(/.test(s.replace(todo, "")));
    return restantes.length ? `import { ${restantes.join(", ")} } from "@testing-library/react";` : "";
  });
  const usados = ["esperarElemento", "esperarSemErro"].filter((n) => s.includes(`${n}(`));
  let rel = relative(dirname(resolve(caminhoArquivo)), HELPER).replace(/\.ts$/, "");
  if (!rel.startsWith(".")) rel = `./${rel}`;
  const existente = new RegExp(`import\\s*\\{([^}]*)\\}\\s*from\\s*"${rel.replace(/[.*+?^${}()|[\]\\/]/g, "\\$&")}";`);
  if (existente.test(s)) {
    s = s.replace(existente, (_, nomes) => {
      const todos = new Set([...nomes.split(",").map((n) => n.trim()).filter(Boolean), ...usados]);
      return `import { ${[...todos].sort().join(", ")} } from "${rel}";`;
    });
  } else {
    const ultimoImport = [...s.matchAll(/^import[\s\S]*?;\n/gm)].at(-1);
    const linha = `import { ${usados.sort().join(", ")} } from "${rel}";\n`;
    const pos = ultimoImport ? ultimoImport.index + ultimoImport[0].length : 0;
    s = s.slice(0, pos) + linha + s.slice(pos);
  }
  return { codigo: s, trocas };
}

if (import.meta.url === `file://${process.argv[1]}`) {
  for (const arquivo of process.argv.slice(2)) {
    const { codigo, trocas } = transformar(readFileSync(arquivo, "utf8"), arquivo);
    if (trocas) writeFileSync(arquivo, codigo);
    console.log(`${String(trocas).padStart(4)}  ${arquivo}`);
  }
}
