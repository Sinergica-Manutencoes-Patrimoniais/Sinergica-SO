#!/usr/bin/env node
// E00-S43 — policy RLS que trava leitura em transação read-only (classe 6 do relatório shift-left).
//
// Todo GET do PostgREST roda em transação READ ONLY, e a policy (USING/WITH CHECK) roda dentro da
// consulta. Se uma função chamada pela policy, direta ou indiretamente, faz `SELECT … FOR SHARE` /
// `FOR UPDATE` / `FOR NO KEY UPDATE` / `FOR KEY SHARE`, toda leitura da tabela quebra com 25006
// ("cannot execute SELECT FOR SHARE in a read-only transaction"). Foi o "Dashboard indisponível" de
// 12/11 (076cbdba: policy de 1809 → config.sso_estrutura_cliente_gate_ativo() com `for share nowait`).
//
// O estado é CUMULATIVO: aplica as migrations em ordem (create/replace/drop de função e de policy,
// alter policy) e avalia só o que está vivo no fim. Chamadas são seguidas transitivamente pelos
// corpos das funções. `--base <ref>` não existe de propósito: o que importa é o estado final.
//
// Uso: node scripts/check-policy-readonly.mjs [diretório de migrations]
import { readdirSync, readFileSync } from "node:fs";
import { join, resolve } from "node:path";

const RAIZ = resolve(import.meta.dirname, "..");
const TRAVA = /\bfor\s+(share|update|no\s+key\s+update|key\s+share)\b/i;

export function semComentarios(sql) {
  return sql.replace(/\/\*[\s\S]*?\*\//g, " ").replace(/--[^\n]*/g, " ");
}

const nomeLimpo = (n) => n.replace(/"/g, "").toLowerCase();
const qualificar = (n) => (n.includes(".") ? n : `public.${n}`);

/** Aplica uma migration ao estado { funcoes: Map<nome, corpo>, policies: Map<tabela|nome, {expr, arquivo}> }. */
export function aplicarMigration(estado, sqlBruto, arquivo = "?") {
  const sql = semComentarios(sqlBruto);
  // Eventos em ordem de posição no arquivo (drop antes de recriar, por exemplo).
  const eventos = [];

  for (const m of sql.matchAll(/\bcreate\s+(?:or\s+replace\s+)?function\s+([\w."]+)\s*\(/gi)) {
    const resto = sql.slice(m.index);
    const tag = /\bas\s+(\$[\w]*\$)/i.exec(resto);
    let corpo = "";
    if (tag) {
      const inicio = tag.index + tag[0].length;
      const fim = resto.indexOf(tag[1], inicio);
      corpo = resto.slice(inicio, fim < 0 ? undefined : fim);
    }
    eventos.push({ pos: m.index, tipo: "fn", nome: qualificar(nomeLimpo(m[1])), corpo });
  }
  for (const m of sql.matchAll(/\bdrop\s+function\s+(?:if\s+exists\s+)?([\w."]+)/gi)) {
    eventos.push({ pos: m.index, tipo: "drop-fn", nome: qualificar(nomeLimpo(m[1])) });
  }
  for (const m of sql.matchAll(/\bcreate\s+policy\s+("[^"]+"|[\w]+)\s+on\s+([\w."]+)([\s\S]*?);/gi)) {
    eventos.push({ pos: m.index, tipo: "policy", chave: `${qualificar(nomeLimpo(m[2]))}|${nomeLimpo(m[1])}`, expr: m[3] });
  }
  for (const m of sql.matchAll(/\balter\s+policy\s+("[^"]+"|[\w]+)\s+on\s+([\w."]+)([\s\S]*?);/gi)) {
    eventos.push({ pos: m.index, tipo: "alter-policy", chave: `${qualificar(nomeLimpo(m[2]))}|${nomeLimpo(m[1])}`, expr: m[3] });
  }
  for (const m of sql.matchAll(/\bdrop\s+policy\s+(?:if\s+exists\s+)?("[^"]+"|[\w]+)\s+on\s+([\w."]+)/gi)) {
    eventos.push({ pos: m.index, tipo: "drop-policy", chave: `${qualificar(nomeLimpo(m[2]))}|${nomeLimpo(m[1])}` });
  }

  // Corpo de função pode conter "create policy" em EXECUTE dinâmico; o que está dentro de um corpo
  // já capturado não conta como evento de nível de arquivo.
  const corpos = eventos.filter((e) => e.tipo === "fn" && e.corpo).map((e) => [sql.indexOf(e.corpo, e.pos), e.corpo.length]);
  const dentroDeCorpo = (pos) => corpos.some(([ini, tam]) => ini >= 0 && pos > ini && pos < ini + tam);

  for (const e of eventos.sort((a, b) => a.pos - b.pos)) {
    if (e.tipo !== "fn" && dentroDeCorpo(e.pos)) continue;
    if (e.tipo === "fn") estado.funcoes.set(e.nome, { corpo: e.corpo, arquivo });
    else if (e.tipo === "drop-fn") estado.funcoes.delete(e.nome);
    else if (e.tipo === "policy") estado.policies.set(e.chave, { expr: e.expr, arquivo });
    else if (e.tipo === "alter-policy") {
      const atual = estado.policies.get(e.chave);
      if (atual) estado.policies.set(e.chave, { expr: `${atual.expr} ${e.expr}`, arquivo });
    } else if (e.tipo === "drop-policy") estado.policies.delete(e.chave);
  }
  return estado;
}

/** Funções conhecidas chamadas num trecho de SQL (qualificadas ou pelo nome simples). */
export function chamadas(sql, funcoes, porNome) {
  const achadas = new Set();
  for (const m of sql.matchAll(/(?:\b([a-z_][\w]*)\s*\.\s*)?\b([a-z_][\w]*)\s*\(/gi)) {
    const nome = m[2].toLowerCase();
    if (m[1]) {
      const q = `${m[1].toLowerCase()}.${nome}`;
      if (funcoes.has(q)) achadas.add(q);
    } else {
      for (const q of porNome.get(nome) ?? []) achadas.add(q);
    }
  }
  return achadas;
}

/**
 * Só policy de SELECT ou ALL (sem `FOR <comando>` = ALL) roda num GET. INSERT/UPDATE/DELETE rodam em
 * transação de escrita, onde trava de linha é permitida (ex.: upload mediado de comprovante, 0366).
 */
export function avaliadaEmLeitura(expr) {
  const cabecalho = expr.split(/\b(using|with\s+check)\b/i)[0];
  const m = /\bfor\s+(all|select|insert|update|delete)\b/i.exec(cabecalho);
  return !m || /^(all|select)$/i.test(m[1]);
}

/** @returns {Array<{ policy: string, arquivoPolicy: string, cadeia: string[], arquivoFuncao: string }>} */
export function analisar(estado) {
  const porNome = new Map();
  for (const q of estado.funcoes.keys()) {
    const simples = q.split(".").pop();
    if (!porNome.has(simples)) porNome.set(simples, []);
    porNome.get(simples).push(q);
  }
  const achados = [];
  for (const [chave, { expr, arquivo }] of estado.policies) {
    if (!avaliadaEmLeitura(expr)) continue;
    // Busca em largura pela árvore de chamadas, guardando o caminho até a função que trava.
    const fila = [...chamadas(expr, estado.funcoes, porNome)].map((f) => [f]);
    const visitadas = new Set();
    while (fila.length) {
      const cadeia = fila.shift();
      const f = cadeia.at(-1);
      if (visitadas.has(f)) continue;
      visitadas.add(f);
      const { corpo, arquivo: arquivoFuncao } = estado.funcoes.get(f);
      if (TRAVA.test(corpo)) {
        achados.push({ policy: chave.replace("|", " → policy "), arquivoPolicy: arquivo, cadeia, arquivoFuncao });
        continue;
      }
      for (const g of chamadas(corpo, estado.funcoes, porNome)) if (!visitadas.has(g)) fila.push([...cadeia, g]);
    }
  }
  return achados;
}

function main() {
  const dir = resolve(process.argv[2] ?? join(RAIZ, "supabase/migrations"));
  const estado = { funcoes: new Map(), policies: new Map() };
  const arquivos = readdirSync(dir).filter((n) => n.endsWith(".sql")).sort();
  for (const a of arquivos) aplicarMigration(estado, readFileSync(join(dir, a), "utf8"), a);
  const achados = analisar(estado);
  if (achados.length) {
    console.error(`✗ check-policy-readonly: ${achados.length} policy(s) chamam função com trava de linha (25006 em todo GET):`);
    for (const a of achados) {
      console.error(`  • ${a.policy} (${a.arquivoPolicy}) → ${a.cadeia.join(" → ")} (${a.arquivoFuncao}) faz SELECT … FOR SHARE/UPDATE`);
    }
    console.error("  Leitura em policy não trava linha: tire o FOR SHARE/UPDATE da função (ou use outra função na policy).");
    process.exit(1);
  }
  console.log(`✓ check-policy-readonly: ${estado.policies.size} policies vivas, ${estado.funcoes.size} funções; nenhuma policy chega a FOR SHARE/UPDATE.`);
}

if (import.meta.url === `file://${process.argv[1]}`) main();
