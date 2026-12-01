// E00-S27 — prova ponta a ponta da revogação imediata (ADR-1707). SÓ em stack LOCAL descartável.
//
// Atores sintéticos com senha aleatória gerada aqui (nunca digitada em tela: a sessão é injetada
// no localStorage). Nada toca produção, Auvo ou Atendimento.
//
// Uso (a partir de apps/web, com o app de dev servido apontando para a stack local):
//   S27_API=http://127.0.0.1:61321 S27_ANON=<anon> S27_SERVICE=<service_role> \
//   S27_DB_CONTAINER=supabase_db_<projeto> S27_APP=http://127.0.0.1:5199 \
//   node e2e/e00-s27-revogacao/jornada.mjs
//
// Prova:
//  A. HTTP (a "função"): colaborador com 2 sessões lê a API; superadmin revoga com motivo; o MESMO
//     access token (ainda válido) recebe 401 sessao_revogada nas duas sessões; refresh falha;
//     GoTrue /user (base do requireAuth das Edge Functions) recusa. Contraprova: superadmin segue lendo.
//  B. Chromium: página aberta do colaborador cai para o login com o motivo na próxima ação;
//     página aberta do superadmin (contraprova) continua dentro.
import { execFileSync } from "node:child_process";
import { randomBytes, randomUUID } from "node:crypto";
import { mkdirSync } from "node:fs";
import { chromium } from "@playwright/test";

const API = mustEnv("S27_API");
const ANON = mustEnv("S27_ANON");
const SERVICE = mustEnv("S27_SERVICE");
const DB = mustEnv("S27_DB_CONTAINER");
const APP = process.env.S27_APP ?? "";
const EVID = process.env.S27_EVIDENCIAS ?? "e2e/e00-s27-revogacao/evidencias";
if (!/^http:\/\/(127\.0\.0\.1|localhost):/.test(API))
  throw new Error("S27_API precisa ser stack local");

function mustEnv(nome) {
  const v = process.env[nome];
  if (!v) throw new Error(`Defina ${nome}`);
  return v;
}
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
async function http(caminho, { method = "GET", token, headers = {}, body } = {}) {
  const r = await fetch(API + caminho, {
    method,
    headers: {
      apikey: ANON,
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
      ...(body ? { "Content-Type": "application/json" } : {}),
      ...headers,
    },
    body: body ? JSON.stringify(body) : undefined,
  });
  const texto = await r.text();
  let json = null;
  try {
    json = JSON.parse(texto);
  } catch {
    /* corpo não-JSON */
  }
  return { status: r.status, json };
}
const resultados = [];
function confere(cond, descricao, extra = "") {
  resultados.push({ ok: !!cond, descricao });
  console.log(`${cond ? "✓" : "✗"} ${descricao}${extra ? ` — ${extra}` : ""}`);
  if (!cond) process.exitCode = 1;
}

async function criarAtor(email, papel, nome) {
  const senha = `${randomBytes(24).toString("hex")}aA1!`;
  const r = await fetch(`${API}/auth/v1/admin/users`, {
    method: "POST",
    headers: {
      apikey: SERVICE,
      Authorization: `Bearer ${SERVICE}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({ email, password: senha, email_confirm: true }),
  });
  const u = await r.json();
  if (!u.id) throw new Error(`Ator não criado: ${JSON.stringify(u)}`);
  sql(`select config.provisionar_usuario('${u.id}','${papel}','${nome}');`);
  return { id: u.id, email, senha };
}
async function entrar(ator) {
  const r = await http("/auth/v1/token?grant_type=password", {
    method: "POST",
    body: { email: ator.email, password: ator.senha },
  });
  if (r.status !== 200) throw new Error(`Login sintético falhou: ${r.status}`);
  return r.json;
}
const lerUsuarios = (token) =>
  http("/rest/v1/usuarios?select=user_id&limit=1", {
    token,
    headers: { "Accept-Profile": "config" },
  });

const sufixo = randomUUID().slice(0, 8);
const admin = await criarAtor(
  `s27-admin-${sufixo}@example.test`,
  "superadmin",
  "[TESTE] Admin S27",
);
const colab = await criarAtor(
  `s27-colab-${sufixo}@example.test`,
  "colaborador",
  "[TESTE] Colaborador S27",
);
const colab2 = await criarAtor(
  `s27-colab2-${sufixo}@example.test`,
  "colaborador",
  "[TESTE] Colaborador S27 Chromium",
);
sql(
  `insert into config.usuario_modulos(user_id, modulo, nivel) values ('${colab2.id}','pcm','leitura');`,
);

async function revogar(adminToken, alvo, motivo) {
  return http("/rest/v1/rpc/sso_revogar_usuario", {
    method: "POST",
    token: adminToken,
    headers: { "Content-Profile": "config" },
    body: { p_request_id: randomUUID(), p_usuario_id: alvo.id, p_motivo: motivo },
  });
}

// ── A. HTTP ────────────────────────────────────────────────────────────────────────────────
const sAdmin = await entrar(admin);
const dispositivo1 = await entrar(colab);
const dispositivo2 = await entrar(colab);

confere(
  (await lerUsuarios(dispositivo1.access_token)).status === 200,
  "A1 ativo: dispositivo 1 lê a API",
);
confere(
  (await lerUsuarios(dispositivo2.access_token)).status === 200,
  "A2 ativo: dispositivo 2 lê a API",
);

const semMotivo = await revogar(sAdmin.access_token, colab, "  ");
confere(semMotivo.status >= 400, "A3 revogar sem motivo é recusado", String(semMotivo.status));
const cru = await http(`/rest/v1/usuarios?user_id=eq.${colab.id}`, {
  method: "PATCH",
  token: sAdmin.access_token,
  headers: { "Content-Profile": "config" },
  body: { ativo: false },
});
confere(
  cru.status === 403 && cru.json?.message === "use_sso_revogar_usuario",
  "A4 UPDATE cru de ativo pela API é recusado",
  `${cru.status} ${cru.json?.message}`,
);

const rev = await revogar(sAdmin.access_token, colab, "Desligamento (E2E S27)");
confere(rev.status === 200, "A5 superadmin revoga com motivo", String(rev.status));

for (const [n, d] of [
  [1, dispositivo1],
  [2, dispositivo2],
]) {
  const r = await lerUsuarios(d.access_token);
  confere(
    r.status === 401 && r.json?.code === "sessao_revogada",
    `A6.${n} mesmo access token (ainda válido) → 401 sessao_revogada`,
    `${r.status} ${r.json?.code}`,
  );
  const refresh = await http("/auth/v1/token?grant_type=refresh_token", {
    method: "POST",
    body: { refresh_token: d.refresh_token },
  });
  confere(
    refresh.status >= 400,
    `A7.${n} refresh token do dispositivo ${n} não renova mais`,
    String(refresh.status),
  );
  const user = await http("/auth/v1/user", { token: d.access_token });
  confere(
    user.status >= 400,
    `A8.${n} GoTrue /user (requireAuth das Edge Functions) recusa`,
    `${user.status} ${user.json?.error_code ?? user.json?.code ?? ""}`,
  );
}
const rpcSensivel = await http("/rest/v1/rpc/sso_revogar_usuario", {
  method: "POST",
  token: dispositivo1.access_token,
  headers: { "Content-Profile": "config" },
  body: { p_request_id: randomUUID(), p_usuario_id: admin.id, p_motivo: "tentativa" },
});
confere(
  rpcSensivel.status === 401,
  "A9 RPC também é negada ao revogado",
  String(rpcSensivel.status),
);
confere(
  (await lerUsuarios(sAdmin.access_token)).status === 200,
  "A10 contraprova: superadmin segue lendo",
);
const anon = await http("/rest/v1/rpc/sso_verificar_sessao", {
  method: "POST",
  token: ANON,
  body: {},
});
confere(
  anon.status === 200 || anon.status === 204,
  "A12 contraprova: request anônimo passa pelo gate (portal público, webhooks)",
  String(anon.status),
);
const audit = sql(
  `select string_agg(action, ',' order by action) from audit.events where entity_id='${colab.id}' and action like 'usuario.%';`,
);
confere(
  audit.includes("usuario.revogado") && audit.includes("usuario.sessoes_encerradas"),
  "A11 auditoria: revogado + sessoes_encerradas",
  audit,
);

// ── B. Chromium ────────────────────────────────────────────────────────────────────────────
if (APP) {
  mkdirSync(EVID, { recursive: true });
  const chave = `sb-${new URL(API).hostname.split(".")[0]}-auth-token`;
  const browser = await chromium.launch();
  async function abrir(ator) {
    const sessao = await entrar(ator);
    const ctx = await browser.newContext({ viewport: { width: 1280, height: 800 } });
    await ctx.addInitScript(
      ([k, v]) => {
        if (!sessionStorage.getItem("s27-injetado")) {
          localStorage.setItem(k, v);
          sessionStorage.setItem("s27-injetado", "1");
        }
      },
      [chave, JSON.stringify(sessao)],
    );
    const page = await ctx.newPage();
    await page.goto(APP);
    return { page, sessao };
  }
  const telaLogin = (page) => page.getByLabel(/senha/i).first();

  const vitima = await abrir(colab2);
  const controle = await abrir(admin);
  await vitima.page.waitForLoadState("networkidle");
  await controle.page.waitForLoadState("networkidle");
  confere(
    !(await telaLogin(vitima.page).isVisible()),
    "B1 colaborador com sessão aberta está dentro do app",
  );
  await vitima.page.screenshot({ path: `${EVID}/b1-colaborador-dentro.png` });

  const revB = await revogar(controle.sessao.access_token, colab2, "Desligamento (Chromium S27)");
  confere(revB.status === 200, "B2 superadmin revoga o colaborador da página aberta");

  // Próxima ação do colaborador, sem recarregar a página: abrir o módulo no menu lateral.
  const modulo = vitima.page.locator("nav button[title]").first();
  console.log(`   próxima ação: clicar em "${(await modulo.innerText()).trim()}"`);
  await modulo.click();
  await telaLogin(vitima.page)
    .waitFor({ timeout: 20000 })
    .catch(() => undefined);
  const caiu = await telaLogin(vitima.page).isVisible();
  const motivo = await vitima.page
    .getByText(/acesso foi revogado/i)
    .isVisible()
    .catch(() => false);
  await vitima.page.screenshot({ path: `${EVID}/b2-colaborador-caiu.png` });
  confere(caiu, "B3 sessão aberta do colaborador cai para o login na próxima ação");
  confere(motivo, "B4 tela de login explica que o acesso foi revogado");
  const restou = await vitima.page.evaluate((k) => localStorage.getItem(k), chave);
  confere(!restou, "B5 sessão local apagada do navegador");

  await controle.page.reload();
  await controle.page.waitForLoadState("networkidle");
  confere(
    !(await telaLogin(controle.page).isVisible()),
    "B6 contraprova: superadmin continua dentro",
  );
  await controle.page.screenshot({ path: `${EVID}/b6-superadmin-segue.png` });
  await browser.close();
}

console.log(`\n${resultados.filter((r) => r.ok).length}/${resultados.length} conferências verdes`);
