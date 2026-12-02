// @vitest-environment jsdom
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { act, renderHook } from "@testing-library/react";
import type { ReactNode } from "react";
import { expect, it, vi } from "vitest";
import { esperarAte } from "../../../test-utils/esperar";
import {
  ativosClienteQueryKeys,
  useCriarComponente,
  useCriarSistema,
  usePreviaIdentificador,
} from "./ativos-cliente-queries";
import type { EquipamentosGateway } from "./equipamentos-gateway";
import type { IdentificadorAtivoGateway } from "./identificador-ativo-gateway";
import type { SistemasGateway } from "./sistemas-gateway";

vi.mock("./equipamentos", async (original) => ({
  ...(await original<typeof import("./equipamentos")>()),
  criarEquipamento: vi.fn().mockResolvedValue({ id: "componente-1" }),
}));
vi.mock("./sistemas", async (original) => ({
  ...(await original<typeof import("./sistemas")>()),
  criarSistema: vi.fn().mockResolvedValue({ id: "sistema-1" }),
}));

const ENTRADA = {
  clienteId: "cliente-ficticio",
  areaId: "area-1",
  localId: "local-1",
  categoriaId: "categoria-1",
  nomeAtivo: "Bomba de recalque",
};

function preparar() {
  const queryClient = new QueryClient({
    // Mesmo staleTime do queryClient do app (app/query-client.ts).
    defaultOptions: { queries: { retry: false, staleTime: 30_000 } },
  });
  const chave = ativosClienteQueryKeys.previaIdentificador(ENTRADA, []);
  // Prévia do 1º cadastro: siglas faltando e NN 01.
  queryClient.setQueryData(chave, { prefixo: null, nn: "01", faltantes: [{ id: "area-1" }] });
  const wrapper = ({ children }: { children: ReactNode }) => (
    <QueryClientProvider client={queryClient}>{children}</QueryClientProvider>
  );
  return { queryClient, chave, wrapper };
}

it("E00-S32: gravar um componente invalida a prévia do identificador do mesmo contexto", async () => {
  const { queryClient, chave, wrapper } = preparar();
  const { result } = renderHook(() => useCriarComponente({} as EquipamentosGateway), { wrapper });

  expect(queryClient.getQueryState(chave)?.isInvalidated).toBe(false);
  await act(() => result.current.mutateAsync({ clientId: ENTRADA.clienteId } as never));
  expect(queryClient.getQueryState(chave)?.isInvalidated).toBe(true);
});

it("E00-S32: gravar um sistema também invalida as prévias", async () => {
  const { queryClient, chave, wrapper } = preparar();
  const { result } = renderHook(() => useCriarSistema({} as SistemasGateway), { wrapper });

  await act(() => result.current.mutateAsync({ clienteId: ENTRADA.clienteId } as never));
  expect(queryClient.getQueryState(chave)?.isInvalidated).toBe(true);
});

it("E00-S32: ao montar, a prévia consulta o servidor mesmo com cache recente do mesmo contexto", async () => {
  const { wrapper } = preparar();
  const obterNiveis = vi.fn().mockRejectedValue(new Error("consultou o servidor"));
  const gateway = { obterNiveis } as unknown as IdentificadorAtivoGateway;

  renderHook(() => usePreviaIdentificador(gateway, ENTRADA), { wrapper });
  await esperarAte(() => obterNiveis.mock.calls.length > 0);
  expect(obterNiveis).toHaveBeenCalledTimes(1);
});
