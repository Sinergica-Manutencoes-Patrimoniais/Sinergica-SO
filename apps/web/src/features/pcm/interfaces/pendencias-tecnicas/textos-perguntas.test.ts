import { describe, expect, it, vi } from "vitest";

vi.mock("../../../../lib/supabase-client", () => ({ supabase: {} }));

import { rotuloPergunta } from "./textos-perguntas";

describe("rotuloPergunta — E01-S193 (chave p1 no caderno)", () => {
  it("mostra o texto do questionário quando existe", () => {
    expect(rotuloPergunta("p1", "Disjuntor geral com aquecimento")).toBe(
      "Disjuntor geral com aquecimento",
    );
  });
  it("cai na chave quando o texto é ambíguo, vazio ou ausente", () => {
    expect(rotuloPergunta("p1", null)).toBe("Pergunta p1");
    expect(rotuloPergunta("p1", "  ")).toBe("Pergunta p1");
    expect(rotuloPergunta("p1", undefined)).toBe("Pergunta p1");
  });
});
