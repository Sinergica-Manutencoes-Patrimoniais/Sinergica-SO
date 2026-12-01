import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { mensagemDeErro } from "./mensagem-erro.ts";

Deno.test("mensagemDeErro — E02-S44: erro do PostgREST mostra mensagem, código e detalhe (não [object Object])", () => {
  const erro = {
    message: 'insert or update on table "chamados" violates foreign key constraint "chamados_created_by_fkey"',
    code: "23503",
    details: 'Key (created_by)=(146304f0-117d-41a0-b2f6-7a6cc710a298) is not present in table "users".',
    hint: null,
  };
  assertEquals(
    mensagemDeErro(erro),
    'insert or update on table "chamados" violates foreign key constraint "chamados_created_by_fkey" (23503) — Key (created_by)=(146304f0-117d-41a0-b2f6-7a6cc710a298) is not present in table "users".',
  );
  assertEquals(String(erro), "[object Object]");
});

Deno.test("mensagemDeErro — Error, string e objeto sem message", () => {
  assertEquals(mensagemDeErro(new Error("ZE_SYSTEM_USER_ID ausente")), "ZE_SYSTEM_USER_ID ausente");
  assertEquals(mensagemDeErro("falhou"), "falhou");
  assertEquals(mensagemDeErro({ status: 502 }), '{"status":502}');
  assertEquals(mensagemDeErro(null), "null");
});
