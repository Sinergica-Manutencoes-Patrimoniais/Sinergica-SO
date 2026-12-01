import { useInfiniteQuery } from "@tanstack/react-query";

export type ClienteFaturavel = { id: string; nome: string };

const LIMITE_CLIENTES = 100;

export const faturaveisQueryKeys = {
  clientes: (usuario: string | undefined, papel: string | undefined) =>
    ["financeiro", "clientes-faturaveis", usuario, papel] as const,
};

export function useClientesFaturaveis(
  listar: (
    usuario: string,
    apos: string | null,
    limite: number,
    signal: AbortSignal,
  ) => Promise<ClienteFaturavel[]>,
  usuario: string | undefined,
  papel: string | undefined,
  habilitado: boolean,
) {
  return useInfiniteQuery({
    queryKey: faturaveisQueryKeys.clientes(usuario, papel),
    queryFn: ({ pageParam, signal }) => {
      if (!usuario) throw new Error("Sessão indisponível.");
      return listar(usuario, pageParam, LIMITE_CLIENTES, signal);
    },
    initialPageParam: null as string | null,
    getNextPageParam: (ultima) =>
      ultima.length === LIMITE_CLIENTES ? ultima.at(-1)?.id : undefined,
    enabled: Boolean(usuario) && habilitado,
    staleTime: 0,
    gcTime: 0,
    retry: false,
  });
}
