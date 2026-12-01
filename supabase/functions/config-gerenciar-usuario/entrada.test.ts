import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { InputSchema } from "./entrada.ts";

const base = {
  email: "sindico@exemplo.invalid",
  senha: "senha1234",
  nome: "Síndico",
  modo: { tipo: "individual", permissoes: {} },
};
const CLIENTE = "00000000-0000-0000-0000-0000000000c1";

function caminhosDoErro(entrada: unknown): string[] {
  const r = InputSchema.safeParse(entrada);
  return r.success ? [] : r.error.issues.map((i) => i.path.join("."));
}

Deno.test("cliente-sindico sem clienteId é recusado em clienteId (o 422 da tela de Usuários)", () => {
  assertEquals(caminhosDoErro({ ...base, papel: "cliente-sindico" }), ["clienteId"]);
});

Deno.test("cliente-sindico com clienteId é aceito", () => {
  const r = InputSchema.safeParse({ ...base, papel: "cliente-sindico", clienteId: CLIENTE });
  assert(r.success);
  assertEquals(r.data.clienteId, CLIENTE);
});

Deno.test("papel interno com clienteId é recusado", () => {
  assertEquals(caminhosDoErro({ ...base, papel: "colaborador", clienteId: CLIENTE }), ["clienteId"]);
});

Deno.test("papel interno sem clienteId é aceito", () => {
  assert(InputSchema.safeParse({ ...base, papel: "colaborador" }).success);
});
