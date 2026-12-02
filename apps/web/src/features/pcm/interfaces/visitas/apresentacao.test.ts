import { describe, expect, it } from "vitest";
import { rotuloVisita } from "./apresentacao";

describe("rótulo da Visita", () => {
  it("converte o horário UTC para o fuso registrado na Visita", () => {
    expect(
      rotuloVisita({
        inicioEm: "2026-12-07T11:00:00+00:00",
        fuso: "America/Sao_Paulo",
        estado: "planejada",
      }),
    ).toBe("07/12/2026, 08:00 (America/Sao_Paulo) — Planejada");
  });
});
