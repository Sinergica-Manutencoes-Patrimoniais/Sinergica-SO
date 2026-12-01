// @vitest-environment jsdom
// E04-S14: lançamento com competência no dia 1º (recorrências e provisões nascem nele) aparecia
// como o mês anterior — `new Date("2026-12-01")` é meia-noite UTC, 30/11 21h em Brasília.
import { render, screen } from "@testing-library/react";
import { beforeAll, beforeEach, expect, it, vi } from "vitest";
import { LancamentosPage } from "./LancamentosPage";

const mocks = vi.hoisted(() => ({ listar: vi.fn() }));
vi.mock("../../../app/auth-context", () => ({ useAuth: () => ({ user: { id: "A" } }) }));
vi.mock("../../../app/permissoes-context", () => ({
  usePermissoes: () => ({ carregando: false, podeAcessar: () => true }),
}));
vi.mock("../infrastructure/supabase-financeiro-adapter", () => ({
  supabaseFinanceiroAdapter: {
    listarLancamentos: mocks.listar,
    baixarComprovante: vi.fn(),
    listarCategorias: async () => [],
    listarContas: async () => [],
    listarClientesOpcoes: async () => [],
  },
}));

function lancamento(id: string, dataCompetencia: string, descricao: string) {
  return {
    id,
    tipo: "saida",
    status: "previsto",
    valorCentavos: 100,
    dataCompetencia,
    dataVencimento: null,
    dataPagamento: null,
    categoriaId: "categoria",
    contaId: null,
    clienteId: null,
    fornecedorId: null,
    osId: null,
    origem: "manual",
    extratoTransacaoId: null,
    descricao,
    comprovantePath: null,
  };
}

beforeAll(() => {
  process.env.TZ = "America/Sao_Paulo";
  // Sem o fuso de Brasília ativo o teste não reproduziria o defeito: confere antes de confiar.
  expect(new Date("2026-12-01").getMonth()).toBe(10);
});

beforeEach(() => mocks.listar.mockReset());

it("competência no dia 1º e no último dia do mês mostram o próprio mês", async () => {
  mocks.listar.mockResolvedValue([
    lancamento("18400000-0000-4000-8000-000000000001", "2026-12-01", "Provisão de dezembro"),
    lancamento("18400000-0000-4000-8000-000000000002", "2026-11-30", "Despesa de fim de novembro"),
    lancamento("18400000-0000-4000-8000-000000000003", "2027-01-01", "Recorrência de janeiro"),
  ]);
  render(<LancamentosPage />);
  const linha = async (descricao: string) =>
    (await screen.findByText(descricao)).closest("tr")?.textContent ?? "";

  expect(await linha("Provisão de dezembro")).toContain("12/2026");
  expect(await linha("Provisão de dezembro")).not.toContain("11/2026");
  expect(await linha("Despesa de fim de novembro")).toContain("11/2026");
  expect(await linha("Recorrência de janeiro")).toContain("01/2027");
  expect(await linha("Recorrência de janeiro")).not.toContain("12/2026");
});
