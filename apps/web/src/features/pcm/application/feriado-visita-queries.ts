import { useQuery } from "@tanstack/react-query";
import { temFeriadoDeclarado } from "../infrastructure/supabase-feriado-visita-adapter";

export const feriadoVisitaQueryKeys = {
  data: (userId: string, clienteId: string, contratoId: string | null, data: string | null) =>
    ["feriado-visita", userId, clienteId, contratoId, data] as const,
};

export function useFeriadoDaVisita(
  userId: string,
  clienteId: string,
  contratoId: string | null,
  data: string | null,
) {
  return useQuery({
    queryKey: feriadoVisitaQueryKeys.data(userId, clienteId, contratoId, data),
    queryFn: ({ signal }) => {
      if (!data) throw new Error("Data de destino ausente.");
      return temFeriadoDeclarado(userId, clienteId, contratoId, data, signal);
    },
    enabled: data !== null,
    retry: false,
    gcTime: 0,
    staleTime: 0,
  });
}
