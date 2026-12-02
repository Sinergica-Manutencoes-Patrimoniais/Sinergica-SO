// @vitest-environment jsdom
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { fireEvent, render, screen } from "@testing-library/react";
import type { ReactNode } from "react";
import { expect, it, vi } from "vitest";
import { esperarAte } from "../../../test-utils/esperar";
import type { OperacaoGateway } from "../application/operacao-gateway";
import type { OrdemServicoOperacional } from "../domain/ordens-servico";
import { TooltipOrdemBacklog } from "./TooltipOrdemBacklog";

// O Radix só abre o tooltip com ponteiro real; aqui o conteúdo calculado vira texto visível.
vi.mock("@sinergica/ui", () => ({
  Tooltip: ({ content, children }: { content: string | null; children: ReactNode }) => (
    <div>
      {children}
      <output>{content}</output>
    </div>
  ),
}));

const ordem = {
  id: "os-ficticia",
  numero: "OS-1",
  titulo: "Item fictício",
  descricao: null,
  observacao: null,
  clienteNome: "Cliente de teste",
  categoria: "hidraulica",
  status: "backlog",
  prioridade: "alta",
  tecnicoNome: null,
  detalhes: null,
} as unknown as OrdemServicoOperacional;

function renderizar(gateway?: OperacaoGateway) {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
  render(
    <QueryClientProvider client={client}>
      <TooltipOrdemBacklog ordem={ordem} gateway={gateway}>
        <span>linha</span>
      </TooltipOrdemBacklog>
    </QueryClientProvider>,
  );
}

it("busca o detalhe ao passar o ponteiro e mostra Descrição e Observação no tooltip", async () => {
  const obterDetalhe = vi.fn().mockResolvedValue({
    descricao: "Vazamento no barrilete",
    observacao: "Aguardando autorização do síndico",
    detalhes: null,
    localDescricao: null,
    solicitante: null,
    origem: "manual",
    fotoUrls: [],
  });
  renderizar({ obterDetalhe } as unknown as OperacaoGateway);

  expect(obterDetalhe).not.toHaveBeenCalled();
  fireEvent.pointerOver(screen.getByText("linha"));
  await esperarAte(() =>
    Boolean(screen.queryByText(/Observação: Aguardando autorização do síndico/)),
  );
  expect(screen.getByRole("status").textContent).toContain("Vazamento no barrilete");
  expect(obterDetalhe).toHaveBeenCalledTimes(1);
  expect(obterDetalhe.mock.calls[0]?.[0]).toBe("os-ficticia");
});

it("sem gateway (fila já completa) não busca detalhe", () => {
  renderizar(undefined);
  fireEvent.pointerOver(screen.getByText("linha"));
  expect(screen.getByRole("status").textContent).not.toContain("Observação");
});
