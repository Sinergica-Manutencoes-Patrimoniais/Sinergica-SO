// E00-S47 (ADR-1720) — claimsVigentes() contra o PostgREST + gate REAIS de um Supabase LOCAL.
// Só roda com SSO_TESTE_CLAIMS_LOCAL=1 e as variáveis da pilha local (nunca produção):
//   SUPABASE_URL=http://127.0.0.1:<porta> SUPABASE_ANON_KEY=<anon> SSO_SERVICE_KEY=<service_role>
//   SSO_DB_CONTAINER=supabase_db_<project_id>
// Prova: token emitido com o papel antigo → a Edge enxerga o papel/módulos ATUAIS; depois do
// logout, o mesmo token vira 401 (HttpError) em vez de autorizar. Rollback parcial (gate da 1924 de
// volta com as Edges novas no ar) → 503, nunca os claims antigos.
import { assertEquals, assertRejects } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { claimsVigentes, HttpError } from "./auth.ts";

const ativo = Deno.env.get("SSO_TESTE_CLAIMS_LOCAL") === "1";

Deno.test({
  name: "claimsVigentes: papel e módulos atuais com token antigo; 401 depois do logout",
  ignore: !ativo,
  sanitizeResources: false,
  sanitizeOps: false,
  fn: async () => {
    const api = Deno.env.get("SUPABASE_URL") ?? "";
    const anon = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
    const service = Deno.env.get("SSO_SERVICE_KEY") ?? "";
    const db = Deno.env.get("SSO_DB_CONTAINER") ?? "";
    if (!/^http:\/\/(127\.0\.0\.1|localhost):\d+$/.test(api)) throw new Error("só pilha local");
    const sql = async (comando: string) => {
      const proc = new Deno.Command("docker", {
        args: ["exec", "-i", db, "psql", "-U", "postgres", "-v", "ON_ERROR_STOP=1"],
        stdin: "piped",
        stdout: "piped",
        stderr: "piped",
      }).spawn();
      const w = proc.stdin.getWriter();
      await w.write(new TextEncoder().encode(comando));
      await w.close();
      const r = await proc.output();
      if (!r.success) throw new Error(new TextDecoder().decode(r.stderr));
    };
    // Corpo do gate em cada migration (para simular o rollback parcial e voltar).
    const corpoGate = async (arquivo: string) => {
      const texto = await Deno.readTextFile(new URL(`../../migrations/${arquivo}`, import.meta.url));
      const m = /create or replace function public\.sso_verificar_sessao\(\)[\s\S]*?\n\$\$;\n/.exec(texto);
      if (!m) throw new Error(`gate não encontrado em ${arquivo}`);
      return `${m[0]} notify pgrst, 'reload schema';`;
    };
    const email = `s47-edge-${crypto.randomUUID().slice(0, 8)}@example.test`;
    const senha = `${crypto.randomUUID()}aA1!`;
    const criado = await fetch(`${api}/auth/v1/admin/users`, {
      method: "POST",
      headers: { apikey: service, Authorization: `Bearer ${service}`, "Content-Type": "application/json" },
      body: JSON.stringify({ email, password: senha, email_confirm: true }),
    });
    const id = ((await criado.json()) as { id: string }).id;
    await sql(`select config.provisionar_usuario('${id}','colaborador','[TESTE] Edge S47');
               insert into config.usuario_modulos(user_id,modulo,nivel) values ('${id}','pcm','leitura');`);
    const login = await fetch(`${api}/auth/v1/token?grant_type=password`, {
      method: "POST",
      headers: { apikey: anon, "Content-Type": "application/json" },
      body: JSON.stringify({ email, password: senha }),
    });
    const { access_token: token } = (await login.json()) as { access_token: string };
    const pedido = () => new Request("http://edge.local", { headers: { Authorization: `Bearer ${token}` } });

    assertEquals((await claimsVigentes(pedido())).user_modulos, { pcm: "leitura" });

    // Rebaixa: tira o PCM e promove a supervisor. O token NÃO é renovado.
    await sql(`delete from config.usuario_modulos where user_id='${id}';
               update config.usuarios set papel='supervisor' where user_id='${id}';`);
    const vigentes = await claimsVigentes(pedido());
    assertEquals(vigentes.user_role, "supervisor");
    assertEquals(vigentes.user_modulos, {});

    // Rollback parcial: gate da 1924 de volta com as Edges novas no ar. A RPC falha fechada e a
    // Edge responde 503 — nunca os claims antigos com nome de vigentes.
    await sql(await corpoGate("1924_E00-S27_encerra_sessao_e_gate_por_request.sql"));
    try {
      const semGate = await assertRejects(() => claimsVigentes(pedido()), HttpError);
      assertEquals(semGate.status, 503);
    } finally {
      await sql(await corpoGate("1947_E00-S47_gate_sessao_viva_e_claims_atuais.sql"));
    }
    assertEquals((await claimsVigentes(pedido())).user_role, "supervisor", "gate novo de volta: responde de novo");

    // Logout (GoTrue apaga a sessão): o mesmo token vira 401, não autoriza.
    await fetch(`${api}/auth/v1/logout`, {
      method: "POST",
      headers: { apikey: anon, Authorization: `Bearer ${token}` },
    });
    const erro = await assertRejects(() => claimsVigentes(pedido()), HttpError);
    assertEquals(erro.status, 401);
  },
});

Deno.test({
  name: "Edges de preventivas: mesmo JWT, escrita retirada → 403 antes de qualquer efeito (Edge Runtime local)",
  ignore: !ativo,
  sanitizeResources: false,
  sanitizeOps: false,
  fn: async () => {
    const api = Deno.env.get("SUPABASE_URL") ?? "";
    const anon = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
    const service = Deno.env.get("SSO_SERVICE_KEY") ?? "";
    const db = Deno.env.get("SSO_DB_CONTAINER") ?? "";
    if (!/^http:\/\/(127\.0\.0\.1|localhost):\d+$/.test(api)) throw new Error("só pilha local");
    const sql = async (comando: string) => {
      const r = await new Deno.Command("docker", {
        args: ["exec", db, "psql", "-U", "postgres", "-v", "ON_ERROR_STOP=1", "-c", comando],
        stdout: "piped",
        stderr: "piped",
      }).output();
      if (!r.success) throw new Error(new TextDecoder().decode(r.stderr));
    };
    const email = `s47-prev-${crypto.randomUUID().slice(0, 8)}@example.test`;
    const senha = `${crypto.randomUUID()}aA1!`;
    const criado = await fetch(`${api}/auth/v1/admin/users`, {
      method: "POST",
      headers: { apikey: service, Authorization: `Bearer ${service}`, "Content-Type": "application/json" },
      body: JSON.stringify({ email, password: senha, email_confirm: true }),
    });
    const id = ((await criado.json()) as { id: string }).id;
    await sql(`select config.provisionar_usuario('${id}','colaborador','[TESTE] Preventivas S47');
               insert into config.usuario_modulos(user_id,modulo,nivel) values ('${id}','pcm','escrita');`);
    const login = await fetch(`${api}/auth/v1/token?grant_type=password`, {
      method: "POST",
      headers: { apikey: anon, "Content-Type": "application/json" },
      body: JSON.stringify({ email, password: senha }),
    });
    const { access_token: token } = (await login.json()) as { access_token: string };
    // Corpo vazio de propósito: com permissão, para na validação (422) — nada é escrito nem
    // enviado ao Auvo; sem permissão, tem de parar ANTES, na autorização (403).
    const chamar = async (fn: string) => {
      const r = await fetch(`${api}/functions/v1/${fn}`, {
        method: "POST",
        headers: { apikey: anon, Authorization: `Bearer ${token}`, "Content-Type": "application/json" },
        body: "{}",
      });
      await r.body?.cancel();
      return r.status;
    };
    assertEquals(await chamar("pcm-preventivas-enviar-backlog"), 422);
    assertEquals(await chamar("pcm-preventivas-confirmar"), 422);
    await sql(`update config.usuario_modulos set nivel='leitura' where user_id='${id}';`);
    for (const fn of ["pcm-preventivas-enviar-backlog", "pcm-preventivas-confirmar", "pcm-preventivas-validar-auvo"]) {
      assertEquals(await chamar(fn), 403, `${fn}: o MESMO token, sem escrita, é recusado`);
    }
  },
});
