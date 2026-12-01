// E04-S14 — classe "hoje em UTC" (mesma família do #156): `new Date().toISOString()` dá o dia em
// UTC. Entre 21h e 0h em America/Sao_Paulo (UTC-3) já é o dia seguinte; no último dia do mês, o
// mês seguinte. Instante de prova: 30/11/2026 22:30 em São Paulo = 01/12/2026 01:30 UTC.
import { afterAll, beforeAll, describe, expect, it, vi } from "vitest";
import { vigenciaVencida } from "../features/comercial/domain/contrato";
import { estaExpirada } from "../features/comercial/domain/proposta";
import { obterTendenciaTecnico } from "../features/pcm/application/apontamento-horas";
import type { ApontamentoHorasGateway } from "../features/pcm/application/apontamento-horas-gateway";
import { nomeArquivoExportacao } from "../features/pcm/domain/importacao-estrutura";
import { competenciaLocalIso, dataIsoLocal } from "./data-br";

const TZ_ORIGINAL = process.env.TZ;
const NOITE_DO_DIA_30 = new Date("2026-12-01T01:30:00Z");

beforeAll(() => {
  process.env.TZ = "America/Sao_Paulo";
  // Garante que o fuso está ativo: em UTC o instante já é dezembro.
  expect(NOITE_DO_DIA_30.toISOString().slice(0, 10)).toBe("2026-12-01");
  expect(NOITE_DO_DIA_30.getDate()).toBe(30);
});

afterAll(() => {
  process.env.TZ = TZ_ORIGINAL;
});

describe("hoje às 22h30 do último dia do mês, em America/Sao_Paulo", () => {
  it("dia civil é o 30/11, não 01/12", () => {
    expect(dataIsoLocal(NOITE_DO_DIA_30)).toBe("2026-11-30");
  });

  it("competência corrente é novembro (Impostos, Cockpit, Rentabilidade)", () => {
    expect(competenciaLocalIso(0, NOITE_DO_DIA_30)).toBe("2026-11-01");
  });

  it("janela de competências recua a partir de novembro (DRE, Fechamento), com virada de ano", () => {
    expect([0, -1, -11].map((m) => competenciaLocalIso(m, NOITE_DO_DIA_30))).toEqual([
      "2026-11-01",
      "2026-10-01",
      "2025-12-01",
    ]);
  });

  it("proposta válida até hoje ainda não expirou", () => {
    expect(estaExpirada("2026-11-30", NOITE_DO_DIA_30)).toBe(false);
    expect(estaExpirada("2026-11-29", NOITE_DO_DIA_30)).toBe(true);
  });

  it("contrato com vigência até hoje ainda não venceu", () => {
    expect(vigenciaVencida("2026-11-30", NOITE_DO_DIA_30)).toBe(false);
    expect(vigenciaVencida("2026-11-29", NOITE_DO_DIA_30)).toBe(true);
  });

  it("exportação da estrutura leva a data de hoje no nome", () => {
    expect(nomeArquivoExportacao({ sigla: "CFA", nome: "Cliente" } as never, NOITE_DO_DIA_30)).toBe(
      "estrutura-cfa-2026-11-30.xlsx",
    );
  });

  it("tendência do técnico consulta a janela até hoje, sem pular o primeiro dia", async () => {
    vi.useFakeTimers({ now: NOITE_DO_DIA_30, toFake: ["Date"] });
    try {
      const listarApontamentos = vi.fn().mockResolvedValue([]);
      await obterTendenciaTecnico(
        { listarApontamentos } as unknown as ApontamentoHorasGateway,
        "tecnico-ficticio",
        1,
      );
      expect(listarApontamentos).toHaveBeenCalledWith("2026-11-23", "2026-11-30");
    } finally {
      vi.useRealTimers();
    }
  });
});
