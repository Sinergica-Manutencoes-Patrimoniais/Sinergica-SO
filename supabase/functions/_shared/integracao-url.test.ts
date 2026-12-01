// E00-S40 (ADR-1711) — a URL base nunca desvia produção e nunca deixa a pilha local sair para a internet.
import { assertEquals, assertThrows } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { hostLocal, IntegracaoExternaBloqueada, URL_REAL, urlBaseIntegracao } from "./integracao-url.ts";

const env = (vars: Record<string, string>) => (nome: string) => vars[nome];
const PROD = "https://abcdefghijklmnopqrst.supabase.co";
const LOCAL = "http://kong:8000";
const STUB = "http://host.docker.internal:57490/";

Deno.test("produção: sempre a URL real", () => {
  assertEquals(urlBaseIntegracao("auvo", env({ SUPABASE_URL: PROD })), URL_REAL.auvo);
});

Deno.test("produção com INTEGRACOES_STUB_URL definida: ignora e usa a real (stub nunca desvia produção)", () => {
  const erro = console.error;
  console.error = () => {};
  try {
    assertEquals(urlBaseIntegracao("mercadopago", env({ SUPABASE_URL: PROD, INTEGRACOES_STUB_URL: STUB })), URL_REAL.mercadopago);
  } finally {
    console.error = erro;
  }
});

Deno.test("local + stub local: <stub>/<integração><caminho real>, sem barra dupla", () => {
  assertEquals(urlBaseIntegracao("openrouter", env({ SUPABASE_URL: LOCAL, INTEGRACOES_STUB_URL: STUB })), "http://host.docker.internal:57490/openrouter/api/v1");
  assertEquals(urlBaseIntegracao("meta", env({ SUPABASE_URL: "http://127.0.0.1:54321", INTEGRACOES_STUB_URL: "http://127.0.0.1:1" })), "http://127.0.0.1:1/meta");
});

Deno.test("local sem stub: recusa antes do fetch (dado fictício não sai da máquina)", () => {
  assertThrows(() => urlBaseIntegracao("resend", env({ SUPABASE_URL: LOCAL })), IntegracaoExternaBloqueada);
});

Deno.test("local com stub REMOTO: recusa (nem stub nem real)", () => {
  const erro = console.error;
  console.error = () => {};
  try {
    assertThrows(
      () => urlBaseIntegracao("auvo", env({ SUPABASE_URL: LOCAL, INTEGRACOES_STUB_URL: "https://stub.exemplo.com" })),
      IntegracaoExternaBloqueada,
    );
  } finally {
    console.error = erro;
  }
});

Deno.test("local com INTEGRACOES_REAIS_LOCAL=1: real, por decisão explícita", () => {
  assertEquals(urlBaseIntegracao("meta", env({ SUPABASE_URL: LOCAL, INTEGRACOES_REAIS_LOCAL: "1" })), URL_REAL.meta);
});

Deno.test("sem SUPABASE_URL (teste unitário com fetch mockado): real, como antes", () => {
  assertEquals(urlBaseIntegracao("auvo", env({})), URL_REAL.auvo);
});

Deno.test("hostLocal: loopback e nome de uma parte só (container) sim; domínio, IP público e truques de URL não", () => {
  for (const u of ["http://127.0.0.1:1", "http://kong:8000", "http://sl-stub-integracoes:57490", "http://[::1]:1", "http://host.docker.internal:1"]) {
    assertEquals(hostLocal(u), true, u);
  }
  for (const u of ["https://api.auvo.com.br", "http://127.0.0.1@evil.com", "http://localhost.evil.com", "http://8.8.8.8", "nao-e-url", undefined]) {
    assertEquals(hostLocal(u), false, String(u));
  }
});
