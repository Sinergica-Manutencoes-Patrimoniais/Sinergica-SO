// E00-S46 — prova ponta a ponta do escopo por Cliente (ADR-1713, P-12; caso ADM-01 do caderno).
// SÓ na pilha LOCAL do caderno (apps/web/e2e-infra/caderno), com a jornada `escopo-cliente` aberta:
//
//   apps/web/e2e-infra/caderno/subir-caderno-local.sh --jornadas escopo-cliente --app
//   cd apps/web && node e2e/e00-s46-escopo-cliente/jornada.mjs
//
// Contas e senha fictícias da massa do caderno (`caderno-local-somente`, domínio .invalid).
//
// Prova:
//  A. HTTP (a API que a tela usa, com o JWT de cada perfil):
//     Gestor (concessões no A e no C, nada no B) não lista o B, não lê Chamado/OS do B, não cria
//     Chamado no B (o CH-0020 do caderno) e não move Chamado do A para o B; cria no A.
//     Operador (só cadastro.ler no A) vê só o A. Administrador (superadmin, escopo global) vê o B.
//     Síndico A segue preso ao A.
//  B. Chromium: o Gestor não vê o B na lista de Clientes nem no seletor de "Novo Chamado";
//     contraprova: o Administrador vê o B nos dois.
import { execFileSync } from "node:child_process";
import { existsSync, mkdirSync, readFileSync } from "node:fs";
import { resolve } from "node:path";
import { chromium } from "@playwright/test";

const APP = process.env.CADERNO_APP ?? "http://127.0.0.1:5181";
const API = process.env.CADERNO_API ?? "http://127.0.0.1:57421";
const DB = process.env.CADERNO_DB_CONTAINER ?? "supabase_db_sso-caderno";
const EVID = process.env.S46_EVIDENCIAS ?? "e2e/e00-s46-escopo-cliente/evidencias";
for (const u of [APP, API]) {
  if (!/^http:\/\/(127\.0\.0\.1|localhost):\d+$/.test(u))
    throw new Error(`recusado: ${u} não é local`);
}
const SENHA = "caderno-local-somente";
const PERFIS = {
  admin: "caderno-admin@sinergica.invalid",
  gestor: "caderno-gestor-pcm@sinergica.invalid",
  operador: "caderno-operador-pcm@sinergica.invalid",
  sindicoA: "caderno-sindico-a@condominio-a.invalid",
};
const A = "cade0000-0000-4000-8000-00000000c00a";
const B = "cade0000-0000-4000-8000-00000000c00b";
const C = "cade0000-0000-4000-8000-00000000c00c";
const CHAMADO_B = "cade0000-0000-4000-8000-0000000c1b01";
const OS_B = "cade0000-0000-4000-8000-00000005b001";
const NOME_B = "Cliente B — Condomínio Fictício Boreal (Caderno)";

function sql(texto) {
  return execFileSync(
    "docker",
    ["exec", "-i", DB, "psql", "-U", "postgres", "-At", "-v", "ON_ERROR_STOP=1"],
    {
      input: texto,
    },
  )
    .toString()
    .trim();
}
const resultados = [];
function confere(cond, descricao, extra = "") {
  resultados.push({ ok: !!cond, descricao });
  console.log(`${cond ? "✓" : "✗"} ${descricao}${extra ? ` — ${extra}` : ""}`);
  if (!cond) process.exitCode = 1;
}

// Trava: só a pilha do caderno (usuários .invalid, Vault vazio) e com o escopo ligado.
const trava =
  sql(`select (select count(*) from auth.users where lower(email) !~ '\\.invalid$')::text || '|' ||
  (select count(*) from vault.secrets)::text || '|' ||
  (select habilitado::text from config.sso_escopo_cliente_config where id)`);
const [foraInvalid, segredos, gate] = trava.split("|");
if (foraInvalid !== "0" || segredos !== "0")
  throw new Error("trava anti-produção: banco não é a pilha do caderno");
if (gate !== "true")
  throw new Error("abra a jornada escopo-cliente (config.sso_escopo_cliente_config desligado)");

// Anon key da pilha do caderno: gerada em .caderno-local/app.env por subir-caderno-local.sh.
function lerAnon() {
  if (process.env.CADERNO_ANON) return process.env.CADERNO_ANON;
  const arq = resolve(import.meta.dirname, "../../../../.caderno-local/app.env");
  if (!existsSync(arq))
    throw new Error("defina CADERNO_ANON ou suba a pilha (gera .caderno-local/app.env)");
  const m = readFileSync(arq, "utf8").match(/^VITE_SUPABASE_ANON_KEY=(.+)$/m);
  if (!m) throw new Error(`VITE_SUPABASE_ANON_KEY ausente em ${arq}`);
  return m[1].trim();
}
const ANON = lerAnon();
async function anonKey() {
  return ANON;
}

async function token(email) {
  const r = await fetch(`${API}/auth/v1/token?grant_type=password`, {
    method: "POST",
    headers: { apikey: await anonKey(), "Content-Type": "application/json" },
    body: JSON.stringify({ email, password: SENHA }),
  });
  const j = await r.json();
  if (!j.access_token)
    throw new Error(`login falhou para ${email}: ${JSON.stringify(j).slice(0, 200)}`);
  return j.access_token;
}
async function rest(tk, caminho, { method = "GET", body, perfil = "pcm" } = {}) {
  const r = await fetch(`${API}/rest/v1/${caminho}`, {
    method,
    headers: {
      apikey: await anonKey(),
      Authorization: `Bearer ${tk}`,
      [method === "GET" ? "Accept-Profile" : "Content-Profile"]: perfil,
      ...(body ? { "Content-Type": "application/json", Prefer: "return=representation" } : {}),
    },
    body: body ? JSON.stringify(body) : undefined,
  });
  const texto = await r.text();
  let json = null;
  try {
    json = JSON.parse(texto);
  } catch {
    /* corpo vazio */
  }
  return { status: r.status, json };
}
const ids = (r) => (Array.isArray(r.json) ? r.json.map((x) => x.id) : []);

// ---------------------------------------------------------------------------------------------
// A. HTTP
// ---------------------------------------------------------------------------------------------
const tk = {};
for (const [p, email] of Object.entries(PERFIS)) tk[p] = await token(email);

let r = await rest(tk.gestor, `clientes?select=id&id=in.(${A},${B},${C})`);
confere(
  r.status === 200 && ids(r).includes(A) && ids(r).includes(C),
  "Gestor lista A e C (concessões)",
  JSON.stringify(ids(r)),
);
confere(!ids(r).includes(B), "ADM-01: Gestor NÃO lista o Cliente B");
r = await rest(tk.gestor, `chamados?select=id&id=eq.${CHAMADO_B}`);
confere(r.status === 200 && ids(r).length === 0, "Gestor não lê o Chamado do B");
r = await rest(tk.gestor, `ordens_servico?select=id&id=eq.${OS_B}`);
confere(r.status === 200 && ids(r).length === 0, "Gestor não lê a OS do B");
r = await rest(tk.gestor, "chamados", {
  method: "POST",
  body: {
    numero: `E2E-S46-B-${Date.now()}`,
    cliente_id: B,
    titulo: "[E2E S46] Chamado no Cliente B",
    origem: "manual",
  },
});
confere(
  r.status === 403 && r.json?.code === "42501",
  "CH-0020: Gestor NÃO cria Chamado no B (403/42501)",
  `${r.status} ${r.json?.code}`,
);
r = await rest(tk.gestor, "chamados", {
  method: "POST",
  body: {
    numero: `E2E-S46-A-${Date.now()}`,
    cliente_id: A,
    titulo: "[E2E S46] Chamado no Cliente A",
    origem: "manual",
  },
});
const chamadoA = r.json?.[0]?.id;
confere(r.status === 201 && chamadoA, "Gestor cria Chamado no A", String(r.status));
if (chamadoA) {
  r = await rest(tk.gestor, `chamados?id=eq.${chamadoA}`, {
    method: "PATCH",
    body: { cliente_id: B },
  });
  confere(r.status === 403, "Gestor NÃO move Chamado do A para o B", String(r.status));
}
r = await rest(tk.operador, `clientes?select=id&id=in.(${A},${B},${C})`);
confere(
  JSON.stringify(ids(r).sort()) === JSON.stringify([A]),
  "Operador (só cadastro.ler no A) lista só o A",
  JSON.stringify(ids(r)),
);
r = await rest(tk.admin, `clientes?select=id&id=in.(${A},${B},${C})`);
confere(ids(r).length === 3, "Administrador (superadmin, escopo global) lista A, B e C");
r = await rest(tk.admin, `chamados?select=id&id=eq.${CHAMADO_B}`);
confere(ids(r).length === 1, "Administrador lê o Chamado do B");
r = await rest(tk.sindicoA, `clientes?select=id&id=in.(${A},${B},${C})`);
confere(
  JSON.stringify(ids(r)) === JSON.stringify([A]),
  "Síndico A segue vendo só o próprio Cliente",
);

// ---------------------------------------------------------------------------------------------
// B. Chromium
// ---------------------------------------------------------------------------------------------
mkdirSync(EVID, { recursive: true });
const browser = await chromium.launch({ headless: true });
async function sessao(perfil) {
  const ctx = await browser.newContext({
    viewport: { width: 1440, height: 900 },
    locale: "pt-BR",
    timezoneId: "America/Sao_Paulo",
  });
  await ctx.route(
    (u) => !/^(127\.0\.0\.1|localhost)$/.test(u.hostname),
    (rt) => rt.abort(),
  );
  const page = await ctx.newPage();
  await page.goto(`${APP}/login`);
  await page.locator("#email").fill(PERFIS[perfil]);
  await page.locator("#password").fill(SENHA);
  await page.getByRole("button", { name: "Entrar" }).click();
  await page.waitForURL((u) => !u.pathname.startsWith("/login"), { timeout: 20000 });
  await page
    .getByText("Carregando sessão...")
    .waitFor({ state: "hidden", timeout: 20000 })
    .catch(() => {});
  return { ctx, page };
}
async function pcm(page, rotulo) {
  await page.getByRole("button", { name: "PCM · Operação" }).first().click();
  await page.getByRole("navigation").getByText(rotulo, { exact: true }).first().click();
}
async function clientesNaLista(page) {
  await pcm(page, "Clientes");
  await page
    .getByRole("row", { name: /^Cliente A —/ })
    .first()
    .waitFor({ timeout: 20000 });
  return page.getByRole("row", { name: /^Cliente B —/ }).count();
}
async function opcaoBNoNovoChamado(page) {
  await pcm(page, "Chamados");
  await page.getByRole("button", { name: "Novo Chamado" }).click();
  const d = page.getByRole("dialog", { name: "Novo Chamado" });
  const sel = d.getByRole("combobox", { name: "Cliente *" });
  await sel
    .locator("option", { hasText: /^Cliente A —/ })
    .waitFor({ state: "attached", timeout: 20000 });
  return sel.locator("option", { hasText: NOME_B }).count();
}

{
  const { ctx, page } = await sessao("gestor");
  confere(
    (await clientesNaLista(page)) === 0,
    "tela: Gestor não vê o Cliente B na lista de Clientes",
  );
  await page.screenshot({ path: `${EVID}/b1-gestor-clientes-sem-b.png` });
  confere(
    (await opcaoBNoNovoChamado(page)) === 0,
    "tela: Cliente B não é opção em Novo Chamado do Gestor",
  );
  await page.screenshot({ path: `${EVID}/b2-gestor-novo-chamado-sem-b.png` });
  await ctx.close();
}
{
  const { ctx, page } = await sessao("admin");
  confere(
    (await clientesNaLista(page)) === 1,
    "tela (contraprova): Administrador vê o Cliente B na lista",
  );
  await page.screenshot({ path: `${EVID}/b3-admin-clientes-com-b.png` });
  confere(
    (await opcaoBNoNovoChamado(page)) === 1,
    "tela (contraprova): Cliente B é opção em Novo Chamado do Administrador",
  );
  await page.screenshot({ path: `${EVID}/b4-admin-novo-chamado-com-b.png` });
  await ctx.close();
}
await browser.close();

const falhas = resultados.filter((x) => !x.ok).length;
console.log(`\n${resultados.length - falhas}/${resultados.length} verificações OK`);
