// @vitest-environment jsdom
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { fireEvent, render, screen } from "@testing-library/react";
import { expect, it, vi } from "vitest";

vi.mock("../../../../lib/supabase-client", () => ({
  supabase: {
    auth: { getUser: async () => ({ error: null, data: { user: { id: "gestor" } } }) },
  },
}));
vi.mock("../../infrastructure/supabase-plano-manutencao-adapter", () => ({
  supabasePlanoManutencaoAdapter: {
    aprovarPlano: async () => {
      throw { code: "23514", message: "fuso_explicito_ausente" };
    },
  },
}));

import { AcoesRevisaoPlano } from "./AcoesRevisaoPlano";

it("orienta o Gestor a declarar o fuso quando o servidor recusa a aprovação", async () => {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
  const plano = {
    id: "16500000-0000-4000-8000-000000000011",
    clienteId: "16500000-0000-4000-8000-000000000001",
    nome: "Preventivo",
    estado: "em_revisao" as const,
    revisao: 3,
  };
  render(
    <QueryClientProvider client={client}>
      <AcoesRevisaoPlano
        userId="gestor"
        clienteId={plano.clienteId}
        plano={plano}
        bloqueado={false}
      />
    </QueryClientProvider>,
  );
  fireEvent.click(screen.getByRole("button", { name: "Aprovar Preventivo" }));
  fireEvent.change(screen.getByLabelText("Início da vigência"), {
    target: { value: "2026-12-07" },
  });
  fireEvent.click(screen.getByRole("button", { name: "Confirmar aprovação" }));
  expect(await screen.findByRole("alert")).toHaveTextContent("Preencha o Fuso declarado do Plano");
  expect(
    screen.queryByRole("button", { name: "Tentar operação de Preventivo novamente" }),
  ).toBeNull();
});
