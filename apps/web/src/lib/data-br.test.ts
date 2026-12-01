import { beforeAll, describe, expect, it } from "vitest";
import { formatarCompetenciaBr, formatarDataBr, formatarMesExtensoBr } from "./data-br";

describe("formatarDataBr", () => {
  it("mantém o dia de uma coluna date, sem recuar por fuso (DEF-31/DEF-44)", () => {
    expect(formatarDataBr("2026-11-25")).toBe("25/11/2026");
  });

  it("mantém o dia em virada de ano", () => {
    expect(formatarDataBr("2027-01-01")).toBe("01/01/2027");
  });

  it("formata timestamp com hora pelo fuso local", () => {
    const esperado = new Intl.DateTimeFormat("pt-BR", {
      day: "2-digit",
      month: "2-digit",
      year: "numeric",
    }).format(new Date("2026-11-25T12:00:00Z"));
    expect(formatarDataBr("2026-11-25T12:00:00Z")).toBe(esperado);
  });

  it("vazio vira travessão", () => {
    expect(formatarDataBr(null)).toBe("—");
    expect(formatarDataBr("")).toBe("—");
  });

  it("valor inválido é devolvido como veio", () => {
    expect(formatarDataBr("sem data")).toBe("sem data");
  });
});

describe("datas civis em America/Sao_Paulo (E04-S14)", () => {
  beforeAll(() => {
    process.env.TZ = "America/Sao_Paulo";
    // Garante que o fuso está ativo: é ele que fazia `new Date("2026-12-01")` cair em novembro.
    expect(new Date("2026-12-01").getMonth()).toBe(10);
  });

  it("competência do dia 1º é o próprio mês", () => {
    expect(formatarCompetenciaBr("2026-12-01")).toBe("12/2026");
    expect(formatarCompetenciaBr("2027-01-01")).toBe("01/2027");
  });

  it("competência do último dia do mês é o próprio mês", () => {
    expect(formatarCompetenciaBr("2026-11-30")).toBe("11/2026");
    expect(formatarCompetenciaBr("2026-12-31")).toBe("12/2026");
  });

  it("competência aceita AAAA-MM e devolve inválido como veio", () => {
    expect(formatarCompetenciaBr("2026-12")).toBe("12/2026");
    expect(formatarCompetenciaBr(null)).toBe("—");
    expect(formatarCompetenciaBr("dez/26")).toBe("dez/26");
  });

  it("mês por extenso não recua no dia 1º", () => {
    expect(formatarMesExtensoBr("2026-12-01")).toBe("dezembro de 2026");
    expect(formatarMesExtensoBr("2027-01-01")).toBe("janeiro de 2027");
    expect(formatarMesExtensoBr("2026-11-30")).toBe("novembro de 2026");
  });

  it("data do dia 1º e do último dia mantém o dia gravado", () => {
    expect(formatarDataBr("2026-12-01")).toBe("01/12/2026");
    expect(formatarDataBr("2026-11-30")).toBe("30/11/2026");
    expect(formatarDataBr("2026-12-31")).toBe("31/12/2026");
  });
});
