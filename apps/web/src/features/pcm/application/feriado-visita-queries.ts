import { useQuery } from "@tanstack/react-query";

export const feriadoVisitaQueryKeys = {
  data: (userId: string, clienteId: string, contratoId: string | null, data: string | null) =>
    ["feriado-visita", userId, clienteId, contratoId, data] as const,
};

export function useFeriadoDaVisita(
  consultar: (
    usuario: string,
    clienteId: string,
    contratoId: string | null,
    data: string,
    signal: AbortSignal,
  ) => Promise<boolean>,
  userId: string,
  clienteId: string,
  contratoId: string | null,
  data: string | null,
) {
  return useQuery({
    queryKey: feriadoVisitaQueryKeys.data(userId, clienteId, contratoId, data),
    queryFn: ({ signal }) => {
      if (!data) throw new Error("Data de destino ausente.");
      return consultar(userId, clienteId, contratoId, data, signal);
    },
    enabled: data !== null,
    retry: false,
    gcTime: 0,
    staleTime: 0,
  });
}
