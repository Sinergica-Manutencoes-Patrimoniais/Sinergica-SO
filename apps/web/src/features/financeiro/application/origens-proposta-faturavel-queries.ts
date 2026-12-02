import { useInfiniteQuery } from "@tanstack/react-query";
export type TipoOrigemProposta = "integral" | "linhas" | "modo";
export type OrigemPropostaFaturavel = {
  id: string;
  os_id: string;
  os_numero: string;
  versao: number;
  publicada_em: string;
  valor_centavos: string | null;
  linhas: { id: string; descricao: string; quantidade: number }[];
};

export const origensPropostaFaturavelQueryKeys = {
  cliente: (usuario: string, cliente: string) =>
    ["origens-proposta-faturavel", usuario, cliente] as const,
};

export function useOrigensPropostaFaturavel(
  listar: (
    usuario: string,
    cliente: string,
    tipo: TipoOrigemProposta,
    busca: string,
    apos: string | null,
    signal: AbortSignal,
  ) => Promise<OrigemPropostaFaturavel[]>,
  usuario: string,
  cliente: string,
  tipo: TipoOrigemProposta,
  busca: string,
) {
  return useInfiniteQuery({
    queryKey: [...origensPropostaFaturavelQueryKeys.cliente(usuario, cliente), tipo, busca],
    initialPageParam: null as string | null,
    queryFn: ({ pageParam, signal }) => listar(usuario, cliente, tipo, busca, pageParam, signal),
    getNextPageParam: (pagina) => (pagina.length === 20 ? pagina.at(-1)?.id : undefined),
    gcTime: 0,
    retry: false,
  });
}
