#!/usr/bin/env node
// E00-S36 — trava anti-produção de TODO runner local (estende a do E2E, E00-S31/SEC-006).
//
// Dois usos:
//   node scripts/sl/guarda-ambiente.mjs                      # confere o ambiente do processo
//   node scripts/sl/guarda-ambiente.mjs --supabase <args…>   # idem + o comando do Supabase CLI
//                                                            # (chamado pelo shim scripts/sl/bin/supabase)
// Sai 1, com o motivo, se:
//   1. existir SUPABASE_ACCESS_TOKEN ou SUPABASE_DB_PASSWORD (credencial de projeto remoto);
//   2. qualquer variável mencionar o project ref de produção (URL, chave anon decodificada, DB URL);
//   3. SUPABASE_URL / VITE_SUPABASE_URL / SUPABASE_DB_URL / DATABASE_URL apontarem para host não local;
//   4. o comando do CLI for remoto (db push, functions deploy, secrets set, --linked, …) sem
//      SL_PERMITIR_REMOTO=1 E terminal interativo — agente/hook nunca tem TTY, então nunca passa.
// Nunca imprime o valor de uma variável, só o nome.
import { existsSync, readFileSync } from "node:fs";
import { join, resolve } from "node:path";

export const PROJECT_REF_PRODUCAO = "nudannsrfvjggoergvyn";
const HOSTS_LOCAIS = new Set(["127.0.0.1", "localhost", "::1", "[::1]", "host.docker.internal"]);
const CREDENCIAIS_REMOTAS = ["SUPABASE_ACCESS_TOKEN", "SUPABASE_DB_PASSWORD"];
const URLS = ["SUPABASE_URL", "VITE_SUPABASE_URL", "SUPABASE_DB_URL", "DATABASE_URL"];

function refDeJwt(valor) {
  const partes = String(valor).split(".");
  if (partes.length !== 3) return null;
  try {
    const payload = JSON.parse(Buffer.from(partes[1], "base64url").toString("utf8"));
    return typeof payload?.ref === "string" ? payload.ref : null;
  } catch {
    return null;
  }
}

function hostDe(url) {
  try {
    return new URL(url).hostname.toLowerCase();
  } catch {
    // postgres://user:pass@host:port/db sem esquema conhecido pelo WHATWG: tenta à mão
    const m = /@([^:/?]+)/.exec(url);
    return m ? m[1].toLowerCase() : null;
  }
}

/** @returns {string[]} problemas (vazio = ambiente seguro) */
export function verificarAmbiente(env) {
  const problemas = [];
  for (const k of CREDENCIAIS_REMOTAS) {
    if (env[k]) problemas.push(`${k} está definido (credencial de projeto remoto) — rode sem ela.`);
  }
  for (const [k, v] of Object.entries(env)) {
    if (!v) continue;
    if (v.toLowerCase().includes(PROJECT_REF_PRODUCAO) || refDeJwt(v) === PROJECT_REF_PRODUCAO) {
      problemas.push(`${k} aponta para o projeto de PRODUÇÃO (${PROJECT_REF_PRODUCAO}).`);
    }
  }
  for (const k of URLS) {
    if (!env[k]) continue;
    const host = hostDe(env[k]);
    if (!host || !HOSTS_LOCAIS.has(host)) problemas.push(`${k} não é local (host ${host ?? "inválido"}).`);
  }
  if (env.PGHOST && !HOSTS_LOCAIS.has(env.PGHOST.toLowerCase()) && !env.PGHOST.startsWith("/")) {
    problemas.push(`PGHOST não é local (${env.PGHOST}).`);
  }
  return [...new Set(problemas)];
}

// Subcomandos do Supabase CLI que falam com projeto remoto (ou o vinculam).
const REMOTOS = [
  ["db", "push"],
  ["db", "pull"],
  ["db", "remote"],
  ["functions", "deploy"],
  ["functions", "delete"],
  ["functions", "download"],
  ["secrets"],
  ["migration", "repair"],
  ["migration", "fetch"],
  ["link"],
  ["projects"],
  ["branches"],
  ["postgres-config"],
  ["sso"],
  ["ssl-enforcement"],
  ["network-restrictions"],
  ["network-bans"],
  ["config", "push"],
  ["backups"],
  ["orgs"],
  ["snippets"],
  ["login"],
];

const FLAGS_COM_VALOR = new Set(["--workdir", "--profile", "-o", "--output", "--network-id", "--dns-resolver", "--project-ref", "--db-url"]);

// Subcomandos cujo PADRÃO é o projeto vinculado: só passam com `--local` explícito.
const PADRAO_REMOTO = [["db", "dump"], ["inspect"], ["migration", "list"], ["gen"], ["storage"]];

/** @returns {string | null} motivo da recusa, ou null se o comando é local */
export function comandoRemoto(args) {
  const posicionais = [];
  for (let i = 0; i < args.length; i++) {
    if (FLAGS_COM_VALOR.has(args[i])) i += 1; // `--workdir X db push`: X não é subcomando
    else if (!args[i].startsWith("-")) posicionais.push(args[i]);
  }
  const comeca = (prefixo) => prefixo.every((p, i) => posicionais[i] === p);
  for (const prefixo of REMOTOS) {
    if (comeca(prefixo)) return `\`supabase ${prefixo.join(" ")}\` fala com projeto remoto`;
  }
  for (const prefixo of PADRAO_REMOTO) {
    if (comeca(prefixo) && !args.includes("--local")) {
      return `\`supabase ${prefixo.join(" ")}\` usa o projeto vinculado por padrão — passe \`--local\``;
    }
  }
  if (args.some((a) => a === "--linked" || a.startsWith("--linked="))) return "`--linked` usa o projeto vinculado (remoto)";
  if (args.some((a) => a === "--project-ref" || a.startsWith("--project-ref="))) return "`--project-ref` aponta para projeto remoto";
  const i = args.findIndex((a) => a === "--db-url" || a.startsWith("--db-url="));
  if (i >= 0) {
    const url = args[i].includes("=") ? args[i].slice(args[i].indexOf("=") + 1) : args[i + 1];
    const host = url ? hostDe(url) : null;
    if (!host || !HOSTS_LOCAIS.has(host)) return "`--db-url` não é local";
  }
  return null;
}

function main() {
  const argv = process.argv.slice(2);
  const problemas = verificarAmbiente(process.env);
  const i = argv.indexOf("--supabase");
  if (i >= 0) {
    const motivo = comandoRemoto(argv.slice(i + 1));
    const raiz = resolve(import.meta.dirname, "../..");
    const vinculado = existsSync(join(raiz, "supabase/.temp/project-ref"))
      ? readFileSync(join(raiz, "supabase/.temp/project-ref"), "utf8").trim()
      : null;
    if (motivo) {
      const liberado = process.env.SL_PERMITIR_REMOTO === "1" && process.stdin.isTTY && process.stdout.isTTY;
      if (!liberado) {
        problemas.push(
          `${motivo}${vinculado ? ` (projeto vinculado: ${vinculado})` : ""}. Só um humano libera, num terminal: SL_PERMITIR_REMOTO=1.`,
        );
      }
    }
  }
  if (problemas.length) {
    console.error("✗ guarda-ambiente (E00-S36): recusado, nada foi executado.");
    for (const p of problemas) console.error(`  • ${p}`);
    process.exit(1);
  }
}

if (import.meta.url === `file://${process.argv[1]}`) main();
