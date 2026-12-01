import { describe, expect, it, vi } from "vitest";

vi.mock("../../../../lib/supabase-client", () => ({ supabase: {} }));

import { mensagemDevolucaoBacklog, mensagemErroDevolucaoBacklog } from "./DevolverDemandaBacklog";

describe("DevolverDemandaBacklog — E01-S193 S4b", () => {
  it("diz para onde o escopo voltou", () => {
    expect(mensagemDevolucaoBacklog({ sucessora: false, pendencias: [1] })).toMatch(
      /1 Pendência\(s\) de volta ao Item de Backlog original/,
    );
    expect(mensagemDevolucaoBacklog({ sucessora: true, pendencias: [1, 2] })).toMatch(
      /2 Pendência\(s\) de volta ao mesmo Item de Backlog/,
    );
  });
  it("traduz os erros nomeados do servidor", () => {
    expect(mensagemErroDevolucaoBacklog("chamado_com_os_ativa")).toMatch(/OS não cancelada/);
    expect(mensagemErroDevolucaoBacklog("chamado_fora_de_demanda")).toMatch(/Demanda/);
    expect(mensagemErroDevolucaoBacklog("ciclo_backlog_existente")).toMatch(/ciclo/);
    expect(mensagemErroDevolucaoBacklog("revisao_obsoleta")).toMatch(/recarregue/);
    expect(mensagemErroDevolucaoBacklog("pendencia_alterada")).toMatch(/alterada/);
    expect(mensagemErroDevolucaoBacklog("42501")).toMatch(/cancelar Chamado/);
    expect(mensagemErroDevolucaoBacklog("devolucao_backlog_bloqueada")).toMatch(/não ativado/);
    expect(mensagemErroDevolucaoBacklog("qualquer")).toMatch(/Resultado não confirmado/);
  });
});
