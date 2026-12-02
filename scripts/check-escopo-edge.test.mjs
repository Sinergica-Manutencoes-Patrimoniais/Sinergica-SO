import assert from "node:assert/strict";
import { test } from "node:test";
import { analisarFuncao, CLASSIFICADAS, fontesDaFuncao, GUARDADAS, SEM_USUARIO } from "./check-escopo-edge.mjs";

const AUTH = 'import { getSupabaseServiceKey, requireAuth } from "../_shared/auth.ts";\n';
const guardada = (corpo) => [`${AUTH}const { userId } = await requireAuth(req);\n${corpo}`];

test("BAIXO-1: pasta não classificada falha mesmo sem usuário ou sem chave de serviço", () => {
  assert.match(analisarFuncao("x-nova", ["const db = createClient(url, getSupabaseServiceKey());"])[0], /sem classificação/);
  assert.match(analisarFuncao("x-nova", ["await requireAuth(req); db.from('a')"])[0], /sem classificação/);
});

test("SEM_USUARIO passa sem usuário; se passar a autenticar usuário com service_role, falha", () => {
  const nome = Object.keys(SEM_USUARIO)[0];
  assert.deepEqual(analisarFuncao(nome, ["requireServiceRole(req); getSupabaseServiceKey();"]), []);
  assert.match(analisarFuncao(nome, [`${AUTH}await requireAuth(req); getSupabaseServiceKey();`])[0], /reclassifique/);
});

test("BAIXO-1: segue imports relativos (../_shared) e ignora só a definição em _shared/auth.ts", async () => {
  const arquivos = {
    "/f/nova/index.ts": 'import { entrada } from "../_shared/x/entrada.ts";\nentrada();',
    "/f/_shared/x/entrada.ts": 'import { borda } from "./borda.ts";\nimport { requireAuth } from "../auth.ts";',
    "/f/_shared/x/borda.ts": 'const s = ler("SUPABASE_SERVICE_ROLE_KEY"); await usuario.auth.getUser();',
    "/f/_shared/auth.ts": "export async function requireAuth() {} export function getSupabaseServiceKey() {}",
  };
  const fontes = await fontesDaFuncao("/f", "nova", async (c) => {
    if (!(c in arquivos)) throw new Error("ausente");
    return arquivos[c];
  });
  assert.equal(fontes.length, 4);
  assert.match(analisarFuncao("nova", fontes)[0], /sem exigirEscopoCliente nem classificação/);
  const soDefinicao = await fontesDaFuncao("/f", "outra", async (c) => (c === "/f/outra/index.ts" ? 'import { requireAuth } from "../_shared/auth.ts";' : arquivos[c]));
  assert.match(analisarFuncao("outra", soDefinicao)[0], /sem classificação/);
});

test("função nova com usuário + service_role, sem guarda e sem classificação: falha", () => {
  const erros = analisarFuncao("x-nova", [`${AUTH}await requireAuth(req); const db = createClient(u, getSupabaseServiceKey());`]);
  assert.equal(erros.length, 1);
  assert.match(erros[0], /sem exigirEscopoCliente nem classificação/);
});

test("função classificada passa", () => {
  const nome = Object.keys(CLASSIFICADAS)[0];
  assert.deepEqual(analisarFuncao(nome, [`${AUTH}await requireAuth(req); getSupabaseServiceKey();`]), []);
});

test("guardada correta passa; guarda depois do primeiro acesso falha", () => {
  const ok = guardada('const db = createClient(u, getSupabaseServiceKey());\nawait exigirEscopoCliente(db, userId, "os", input.osId);\ndb.schema("pcm").from("ordens_servico");');
  assert.deepEqual(analisarFuncao("pcm-auvo-open-task", ok), []);
  const tarde = guardada('const db = createClient(u, getSupabaseServiceKey());\ndb.schema("pcm").from("ordens_servico");\nawait exigirEscopoCliente(db, userId, "os", input.osId);');
  assert.match(analisarFuncao("pcm-auvo-open-task", tarde)[0], /vem antes da guarda/);
});

test("guardada com tipo errado ou id de outra origem falha", () => {
  const tipo = guardada('getSupabaseServiceKey();\nawait exigirEscopoCliente(db, userId, "cliente", input.osId);\n.from("ordens_servico")');
  assert.match(analisarFuncao("pcm-auvo-open-task", tipo)[0], /argumentos inesperados/);
  const corpo = guardada('getSupabaseServiceKey();\nawait exigirEscopoCliente(db, body.usuario, "os", input.osId);\n.from("ordens_servico")');
  assert.match(analisarFuncao("pcm-auvo-open-task", corpo)[0], /argumentos inesperados/);
});

test("guardada sem a chamada falha; chamada fora de GUARDADAS exige registro", () => {
  assert.match(analisarFuncao("pcm-auvo-open-task", [`${AUTH}await requireAuth(req); getSupabaseServiceKey();`])[0], /devia chamar/);
  assert.match(analisarFuncao("x-nova", guardada('getSupabaseServiceKey(); await exigirEscopoCliente(db, userId, "os", id);'))[0], /não está em GUARDADAS/);
});

test("listas não se sobrepõem", () => {
  for (const nome of Object.keys(GUARDADAS)) assert.equal(CLASSIFICADAS[nome] ?? SEM_USUARIO[nome], undefined, nome);
  for (const nome of Object.keys(CLASSIFICADAS)) assert.equal(SEM_USUARIO[nome], undefined, nome);
});
