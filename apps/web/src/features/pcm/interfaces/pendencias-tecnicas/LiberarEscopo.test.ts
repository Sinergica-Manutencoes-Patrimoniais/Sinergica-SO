import { describe, expect, it, vi } from "vitest";

vi.mock("../../../../lib/supabase-client", () => ({ supabase: {} }));
import { mensagemLiberacao } from "./LiberarEscopo";

describe("mensagemLiberacao — E01-S193 S2", () => {
  it("liberação parcial diz que o restante fica no Item de Backlog", () => {
    expect(mensagemLiberacao({ numero: "CH-9", parcial: true, parcelas: [1] })).toBe(
      "Chamado CH-9 criado em Demanda com 1 Pendência(s); o restante continua no Item de Backlog. Nenhuma OS foi criada.",
    );
  });
  it("liberação integral fala do Item inteiro", () => {
    expect(mensagemLiberacao({ numero: "CH-9", parcial: false, parcelas: [1, 2] })).toMatch(
      /Item inteiro\. Nenhuma OS/,
    );
  });
});
