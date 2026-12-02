import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";

export type ContextoItensMateriais = {
  usuario: string;
  cliente: string;
  ordemServico: string;
  listaId: string;
};

export const itensMateriaisQueryKeys = {
  raiz: ({ usuario, cliente, ordemServico }: ContextoItensMateriais) =>
    ["listas-materiais", usuario, cliente, ordemServico] as const,
  itens: (contexto: ContextoItensMateriais) =>
    [...itensMateriaisQueryKeys.raiz(contexto), "itens", contexto.listaId] as const,
  central: ({ usuario, cliente }: ContextoItensMateriais) =>
    ["listas-materiais-central", usuario, cliente] as const,
};

export function useItensMateriais<Consulta>(
  contexto: ContextoItensMateriais,
  revisaoLista: number,
  gateway: { consultar(usuario: string, listaId: string, signal: AbortSignal): Promise<Consulta> },
) {
  return useQuery({
    queryKey: [...itensMateriaisQueryKeys.itens(contexto), revisaoLista],
    queryFn: ({ signal }) => gateway.consultar(contexto.usuario, contexto.listaId, signal),
    gcTime: 0,
    staleTime: 0,
  });
}

export function useOperarItensMateriais<Comando extends { listaId: string }>(
  contexto: ContextoItensMateriais,
  gateway: { operar(usuario: string, comando: Comando): Promise<unknown> },
) {
  const client = useQueryClient();
  async function atualizar() {
    await Promise.all([
      client.invalidateQueries({
        queryKey: itensMateriaisQueryKeys.raiz(contexto),
        predicate: ({ queryKey }) => queryKey[4] !== "permissao",
      }),
      client.invalidateQueries({
        queryKey: itensMateriaisQueryKeys.central(contexto),
        predicate: ({ queryKey }) => queryKey[3] !== "permissao",
      }),
    ]);
  }
  const operacao = useMutation({
    mutationFn: async (comando: Comando) => {
      if (comando.listaId !== contexto.listaId) throw new Error("Lista alterada.");
      return gateway.operar(contexto.usuario, comando);
    },
    onSuccess: atualizar,
  });
  return { operacao, atualizar };
}
