import { assertEquals, assertRejects } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { HttpError } from "./auth.ts";
import { type ClienteEscopo, exigirEscopoCliente } from "./escopo-cliente.ts";

function falso(resposta: { data: unknown; error: { code?: string; message?: string } | null }) {
  const chamadas: Array<{ schema: string; funcao: string; args: Record<string, unknown> }> = [];
  const db: ClienteEscopo = {
    schema: (schema) => ({
      rpc: (funcao, args) => {
        chamadas.push({ schema, funcao, args });
        return Promise.resolve(resposta);
      },
    }),
  };
  return { db, chamadas };
}

Deno.test("gate desligado (banco devolve true): segue sem erro, como antes", async () => {
  const { db, chamadas } = falso({ data: true, error: null });
  await exigirEscopoCliente(db, "u1", "os", "os-1");
  assertEquals(chamadas, [{
    schema: "config",
    funcao: "sso_registro_no_escopo_do_usuario",
    args: { p_usuario_id: "u1", p_tipo: "os", p_id: "os-1" },
  }]);
});

Deno.test("fora do escopo ou inexistente (banco devolve false): o mesmo 404, sem oráculo", async () => {
  const { db } = falso({ data: false, error: null });
  const erro = await assertRejects(() => exigirEscopoCliente(db, "u1", "lancamento", "l-1"), HttpError);
  assertEquals((erro as HttpError).status, 404);
  assertEquals((erro as HttpError).message, "nao_encontrado_ou_sem_acesso");
});

Deno.test("resposta inesperada (não boolean true): nega", async () => {
  const { db } = falso({ data: null, error: null });
  const erro = await assertRejects(() => exigirEscopoCliente(db, "u1", "os", "os-1"), HttpError);
  assertEquals((erro as HttpError).status, 404);
});

Deno.test("função do banco ainda não publicada (PGRST202/42883): nada muda", async () => {
  for (const code of ["PGRST202", "42883"]) {
    const { db } = falso({ data: null, error: { code, message: "function not found" } });
    await exigirEscopoCliente(db, "u1", "os", "os-1");
  }
});

Deno.test("outro erro do banco: 503 (não segue sem verificar)", async () => {
  const { db } = falso({ data: null, error: { code: "57014", message: "timeout" } });
  const erro = await assertRejects(() => exigirEscopoCliente(db, "u1", "global", null), HttpError);
  assertEquals((erro as HttpError).status, 503);
});
