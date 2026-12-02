import assert from "node:assert/strict";
import { test } from "node:test";
import { analisarFuncao, CLASSIFICADAS, GUARDADAS } from "./check-escopo-edge.mjs";

const AUTH = 'import { getSupabaseServiceKey, requireAuth } from "../_shared/auth.ts";\n';
const guardada = (corpo) => [`${AUTH}const { userId } = await requireAuth(req);\n${corpo}`];

test("função sem usuário ou sem chave de serviço: fora do check", () => {
  assert.deepEqual(analisarFuncao("x-nova", ["const db = createClient(url, getSupabaseServiceKey());"]), []);
  assert.deepEqual(analisarFuncao("x-nova", ["await requireAuth(req); db.from('a')"]), []);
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
  for (const nome of Object.keys(GUARDADAS)) assert.equal(CLASSIFICADAS[nome], undefined, nome);
});
