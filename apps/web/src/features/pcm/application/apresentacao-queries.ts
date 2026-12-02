import { useQuery } from "@tanstack/react-query";
type ConsultarNomes = (ids: string[], signal: AbortSignal) => Promise<Map<string, string>>;
type ConsultarNomesEscopo = (
  escopo: string,
  ids: string[],
  signal: AbortSignal,
) => Promise<Map<string, string>>;

function idsUnicos(ids: string[]) {
  return [...new Set(ids)].sort();
}

export function useNumerosOs(
  usuario: string,
  cliente: string,
  ids: string[],
  consultar: ConsultarNomesEscopo,
) {
  const chaves = idsUnicos(ids);
  return useQuery({
    queryKey: ["apresentacao", usuario, cliente, "os", chaves],
    queryFn: ({ signal }) => consultar(cliente, chaves, signal),
    enabled: chaves.length > 0,
    retry: false,
    gcTime: 0,
  });
}

export function useNomesTecnicos(
  usuario: string,
  cliente: string,
  ids: string[],
  consultar: ConsultarNomes,
) {
  const chaves = idsUnicos(ids);
  return useQuery({
    queryKey: ["apresentacao", usuario, cliente, "tecnicos", chaves],
    queryFn: ({ signal }) => consultar(chaves, signal),
    enabled: chaves.length > 0,
    retry: false,
    gcTime: 0,
  });
}

export function useNomesAtores(
  usuario: string,
  cliente: string,
  ids: string[],
  consultar: ConsultarNomes,
) {
  const chaves = idsUnicos(ids);
  return useQuery({
    queryKey: ["apresentacao", usuario, cliente, "atores", chaves],
    queryFn: ({ signal }) => consultar(chaves, signal),
    enabled: chaves.length > 0,
    retry: false,
    gcTime: 0,
  });
}

export function useNomesRotinas(
  usuario: string,
  cliente: string,
  plano: string,
  ids: string[],
  consultar: ConsultarNomesEscopo,
) {
  const chaves = idsUnicos(ids);
  return useQuery({
    queryKey: ["apresentacao", usuario, cliente, "rotinas", plano, chaves],
    queryFn: ({ signal }) => consultar(plano, chaves, signal),
    enabled: chaves.length > 0,
    retry: false,
    gcTime: 0,
  });
}
