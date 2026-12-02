// E00-S42 — contraprova das checagens de ambiente: cada caso que já escapou é pego.
import assert from "node:assert/strict";
import test from "node:test";
import { checarFlags, checarFuncoes, leiturasDoCodigo } from "./check-env-manifesto.mjs";
import { comparar } from "./comparar-secrets-manifesto.mjs";

const manifesto = (variaveis, leiturasDinamicas = {}) => ({ variaveis, leiturasDinamicas });
const arq = (pares) => new Map(Object.entries(pares));

test("leitura direta, indireta (literal SSO_…) e comentário ignorado", () => {
  const { nomes, dinamica } = leiturasDoCodigo(`
    // Deno.env.get("COMENTARIO_NAO_CONTA")
    const a = Deno.env.get("AUVO_API_KEY");
    const gate = { nome: "SSO_VARREDURA_OS_ENABLED" };
    const b = Deno.env.get(gate.nome);`);
  assert.deepEqual([...nomes].sort(), ["AUVO_API_KEY", "SSO_VARREDURA_OS_ENABLED"]);
  assert.equal(dinamica, true);
});

test("variável lida fora do manifesto é pega (flag de servidor nova sem registro)", () => {
  const p = checarFuncoes({
    arquivos: arq({ "supabase/functions/x/index.ts": 'Deno.env.get("SSO_NOVA_ENABLED")' }),
    manifesto: manifesto({}),
  });
  assert.match(p[0], /lê SSO_NOVA_ENABLED, que não está/);
});

test("entrada morta no manifesto e origem inválida são pegas", () => {
  const p = checarFuncoes({
    arquivos: arq({ "supabase/functions/x/index.ts": 'Deno.env.get("AUVO_API_KEY")' }),
    manifesto: manifesto({ AUVO_API_KEY: { origem: "segredo" }, SSO_VELHA_ENABLED: { origem: "talvez" } }),
  });
  assert.ok(p.some((x) => /SSO_VELHA_ENABLED não é lida/.test(x)));
  assert.ok(p.some((x) => /origem inválida "talvez"/.test(x)));
});

test("leitura com nome não literal só nos arquivos declarados", () => {
  const codigo = "const n = 'X'; Deno.env.get(n)";
  assert.match(checarFuncoes({ arquivos: arq({ "f/a.ts": codigo }), manifesto: manifesto({}) })[0], /nome não literal/);
  assert.deepEqual(checarFuncoes({ arquivos: arq({ "f/a.ts": codigo }), manifesto: manifesto({}, { "f/a.ts": "motivo" }) }), []);
});

test("flags: chave truncada no .env.example (o caso VITE_SSO_PROTOCOLO_REVISAO_), typo, duplicata e valor inválido no toml", () => {
  const registro = [{ nome: "VITE_SSO_PROTOCOLO_REVISAO_1731_ENABLED" }, { nome: "VITE_SSO_A_ENABLED" }];
  const p = checarFlags({
    registro,
    toml: '[build.environment]\n  VITE_SSO_A_ENABLED = "true"\n  VITE_SSO_A_ENABLED = "true"\n  VITE_SSO_B_ENABLD = "true"\n  VITE_SSO_PROTOCOLO_REVISAO_1731_ENABLED = "sim"\n',
    envExample: "VITE_SSO_PROTOCOLO_REVISAO_=false\n# VITE_SSO_A_ENABLED=false\n",
  });
  assert.ok(p.some((x) => /\.env\.example: VITE_SSO_PROTOCOLO_REVISAO_ não está no registro/.test(x)));
  assert.ok(p.some((x) => /VITE_SSO_A_ENABLED duplicada/.test(x)));
  assert.ok(p.some((x) => /VITE_SSO_B_ENABLD não está no registro/.test(x)));
  assert.ok(p.some((x) => /= "sim" \(esperado/.test(x)));
});

test("secrets em produção: obrigatório ausente é erro; opcional e exigidaQuando com flag desligada não; local em produção é erro", () => {
  const m = manifesto({
    ZE_SYSTEM_USER_ID: { origem: "config" },
    EVOLUTION_INTEGRATION: { origem: "config", opcional: true, padrao: "WHATSAPP-BAILEYS" },
    SSO_T24_CONTRATO: { origem: "config", exigidaQuando: "SSO_T24_DESPACHAR_ENABLED" },
    SSO_T24_DESPACHAR_ENABLED: { origem: "flag-servidor" },
    INTEGRACOES_STUB_URL: { origem: "local" },
  });
  const desligado = comparar(m, ["SUPABASE_URL", "INTEGRACOES_STUB_URL", "SEGREDO_ESQUECIDO"]);
  assert.deepEqual(desligado.erros.map((e) => e.split(" ")[0]), ["ZE_SYSTEM_USER_ID", "INTEGRACOES_STUB_URL"]);
  assert.ok(desligado.avisos.some((a) => /EVOLUTION_INTEGRATION ausente/.test(a)));
  assert.ok(desligado.avisos.some((a) => /SEGREDO_ESQUECIDO está em produção e nenhuma/.test(a)));
  assert.deepEqual(desligado.flagsAusentes, ["SSO_T24_DESPACHAR_ENABLED"]);
  const ligado = comparar(m, ["ZE_SYSTEM_USER_ID", "SSO_T24_DESPACHAR_ENABLED"]);
  assert.match(ligado.erros[0], /SSO_T24_CONTRATO .* SSO_T24_DESPACHAR_ENABLED está ligada/);
});
