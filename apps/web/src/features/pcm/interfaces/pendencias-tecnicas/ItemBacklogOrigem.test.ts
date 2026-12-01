import { describe, expect, it, vi } from "vitest";

vi.mock("../../../../lib/supabase-client", () => ({ supabase: {} }));

import { linhasOrigemItem, rotuloItemBacklog } from "./ItemBacklogOrigem";

describe("ItemBacklogOrigem — E01-S193 S4b", () => {
  it("mesmo Item, mesmo rótulo", () => {
    expect(rotuloItemBacklog("abcdef12-0000-4000-8000-000000000000")).toBe("Item ABCDEF12");
  });
  it("mostra histórico e de onde o escopo voltou", () => {
    expect(
      linhasOrigemItem({
        composicaoId: "abcdef12-0000-4000-8000-000000000000",
        itemBacklogId: "abcdef12-0000-4000-8000-000000000000",
        liberadaEDevolvida: true,
        devolucoesRecebidas: [
          {
            chamadoId: "abcdef12-0000-4000-8000-000000000001",
            chamadoNumero: "CH-1",
            motivo: "Cliente adiou",
            devolvidaEm: "2026-12-01T00:00:00Z",
            sucessora: true,
          },
        ],
      }),
    ).toEqual([
      "Escopo liberado e devolvido ao Backlog — esta composição é histórica.",
      "Voltou do Chamado CH-1: Cliente adiou",
    ]);
  });
});
