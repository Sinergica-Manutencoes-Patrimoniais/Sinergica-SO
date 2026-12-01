// E01-S210 — o Portal não pede ao banco registro apagado (deleted_at). A RLS também esconde
// (migration 1917); este teste prova a segunda camada, na tela.
import { afterEach, expect, it, vi } from "vitest";

type Chamada = { tabela: string; metodo: string; args: unknown[] };
const chamadas = vi.hoisted(() => [] as Chamada[]);

function construtor(tabela: string) {
  // Um imóvel PMOC faz o adapter seguir para a leitura de pmoc_contracts.
  const resultado = { data: tabela === "pmoc_properties" ? [{ id: "p-1" }] : [], error: null };
  const alvo: Record<string, unknown> = {};
  const proxy: unknown = new Proxy(alvo, {
    get(_t, prop: string) {
      if (prop === "then") {
        return (ok: (v: unknown) => unknown) => Promise.resolve(resultado).then(ok);
      }
      if (prop === "single" || prop === "maybeSingle") {
        return () => Promise.resolve({ data: { id: "c-1", nome: "C", cnpj: null }, error: null });
      }
      return (...args: unknown[]) => {
        chamadas.push({ tabela, metodo: prop, args });
        return proxy;
      };
    },
  });
  return proxy;
}

const token = vi.hoisted(
  () => `x.${btoa(JSON.stringify({ cliente_id: "c-1" })).replace(/=+$/, "")}.y`,
);
vi.mock("../../../lib/supabase-client", () => {
  const schemaObj = {
    from: (t: string) => construtor(t),
    rpc: () => Promise.resolve({ data: [], error: null }),
  };
  return {
    supabase: {
      auth: {
        getSession: async () => ({
          data: { session: { access_token: token, user: { id: "u-1" } } },
        }),
      },
      schema: () => schemaObj,
      from: (t: string) => construtor(t),
      storage: { from: () => ({ createSignedUrl: async () => ({ data: null, error: null }) }) },
    },
  };
});
vi.mock("../../../config/flags-sso", () => ({ flagLigada: () => false }));

afterEach(() => {
  chamadas.length = 0;
});

const TABELAS_COM_SOFT_DELETE = [
  "ordens_servico",
  "chamados",
  "inspecoes",
  "laudos_spda",
  "pmoc_properties",
  "pmoc_contracts",
];

it.each(TABELAS_COM_SOFT_DELETE)("%s: o Portal filtra deleted_at is null", async (tabela) => {
  const { supabasePortalAdapter } = await import("./supabase-portal-adapter");
  await supabasePortalAdapter.carregar();
  const filtros = chamadas.filter((c) => c.tabela === tabela && c.metodo === "is");
  expect(filtros).toContainEqual({ tabela, metodo: "is", args: ["deleted_at", null] });
});
