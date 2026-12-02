import { useInfiniteQuery } from "@tanstack/react-query";
import {
  type TipoOrigemProposta,
  listarOrigensPropostaFaturavel,
} from "../infrastructure/supabase-origens-proposta-faturavel";

export const origensPropostaFaturavelQueryKeys = {
  cliente: (usuario: string, cliente: string) =>
    ["origens-proposta-faturavel", usuario, cliente] as const,
};

export function useOrigensPropostaFaturavel(
  usuario: string,
  cliente: string,
  tipo: TipoOrigemProposta,
  busca: string,
) {
  return useInfiniteQuery({
    queryKey: [...origensPropostaFaturavelQueryKeys.cliente(usuario, cliente), tipo, busca],
    initialPageParam: null as string | null,
    queryFn: ({ pageParam, signal }) =>
      listarOrigensPropostaFaturavel(usuario, cliente, tipo, busca, pageParam, signal),
    getNextPageParam: (pagina) => (pagina.length === 20 ? pagina.at(-1)?.id : undefined),
    gcTime: 0,
    retry: false,
  });
}
