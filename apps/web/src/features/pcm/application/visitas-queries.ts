import { keepPreviousData, useInfiniteQuery } from "@tanstack/react-query";
import type { FuncionarioSelecionavel } from "./visitas-gateway";

export const visitasQueryKeys = {
  listas: (userId: string, clienteId: string) => ["visitas", userId, clienteId, "lista"] as const,
  equipeInicial: (userId: string, clienteId: string, busca: string) =>
    ["visitas", userId, clienteId, "equipe-inicial", busca] as const,
};

export function useEquipeInicialVisita(
  userId: string,
  clienteId: string,
  busca: string,
  selecionar: (
    clienteId: string,
    busca: string,
    limite: number,
    apos: string | null,
    signal: AbortSignal,
  ) => Promise<FuncionarioSelecionavel[]>,
) {
  const limite = 30;
  return useInfiniteQuery({
    queryKey: visitasQueryKeys.equipeInicial(userId, clienteId, busca),
    queryFn: ({ pageParam, signal }) => selecionar(clienteId, busca, limite, pageParam, signal),
    initialPageParam: null as string | null,
    getNextPageParam: (pagina) => (pagina.length === limite ? pagina.at(-1)?.id : undefined),
    placeholderData: keepPreviousData,
  });
}
