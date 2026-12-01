import { describe, expect, it, vi } from "vitest";

vi.mock("../../../../lib/supabase-client", () => ({ supabase: {} }));

import { mensagemDevolucaoDemanda, mensagemErroDevolucaoDemanda } from "./DevolverOsDemanda";

describe("DevolverOsDemanda — E01-S193 S4a", () => {
  it("diz se o Chamado voltou para Demanda", () => {
    expect(mensagemDevolucaoDemanda({ chamadoVoltouDemanda: true })).toMatch(/voltou para Demanda/);
    expect(mensagemDevolucaoDemanda({ chamadoVoltouDemanda: false })).toMatch(/outras OS ativas/);
  });
  it("traduz os erros nomeados do servidor", () => {
    expect(mensagemErroDevolucaoDemanda("efeito_remoto_exige_reconciliacao")).toMatch(/Auvo/);
    expect(mensagemErroDevolucaoDemanda("os_fora_de_planejamento")).toMatch(/Planejamento/);
    expect(mensagemErroDevolucaoDemanda("devolucao_demanda_bloqueada")).toMatch(/não ativado/);
    expect(mensagemErroDevolucaoDemanda("qualquer")).toMatch(/Resultado não confirmado/);
  });
});
