// @vitest-environment jsdom
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { act, cleanup, fireEvent, render, screen, waitFor } from "@testing-library/react";
import { afterEach, expect, it, vi } from "vitest";
import { RelatorioPlanejamentoPage } from "./RelatorioPlanejamentoPage";

vi.mock("../../../app/auth-context", () => ({ useAuth: () => ({ user: { id: "usuario" } }) }));
vi.mock("../infrastructure/supabase-relatorio-visitas-adapter", () => ({
  supabaseRelatorioVisitasAdapter: { listar: async () => [] },
}));

function abrirRelatorio() {
  const client = new QueryClient();
  return render(
    <QueryClientProvider client={client}>
      <RelatorioPlanejamentoPage />
    </QueryClientProvider>,
  );
}
const listarSemana = vi.hoisted(() => vi.fn(async () => []));
vi.mock("../infrastructure/supabase-agenda-tecnico-adapter", () => ({
  supabaseAgendaTecnicoAdapter: { listarSemana },
}));
vi.mock("../infrastructure/supabase-hub-os-adapter", () => ({
  supabaseHubOsAdapter: { listarOrdensServico: async () => [] },
}));
vi.mock("../application/agenda-tecnico", () => ({ listarOpcoesAgenda: async () => [[], []] }));

afterEach(() => {
  cleanup();
  vi.useRealTimers();
});

it("consulta a data local vigente a cada abertura do relatório", async () => {
  vi.setSystemTime(new Date(2026, 10, 26, 23, 30));
  const primeiro = abrirRelatorio();
  await act(async () => {});
  expect(screen.getByLabelText("Data")).toHaveValue("2026-11-26");
  await waitFor(() => expect(listarSemana).toHaveBeenLastCalledWith("2026-11-26", "2026-11-26"));
  expect(screen.getByRole("button", { name: "Planejamento", pressed: true })).toBeVisible();
  fireEvent.click(screen.getByRole("button", { name: "Execução", pressed: false }));
  expect(screen.getByRole("button", { name: "Execução", pressed: true })).toBeVisible();
  primeiro.unmount();

  vi.setSystemTime(new Date(2026, 10, 27, 0, 1));
  abrirRelatorio();
  await act(async () => {});
  expect(screen.getByLabelText("Data")).toHaveValue("2026-11-27");
  await waitFor(() => expect(listarSemana).toHaveBeenLastCalledWith("2026-11-27", "2026-11-27"));
});
