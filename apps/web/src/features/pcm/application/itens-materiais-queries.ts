import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { supabase } from "../../../lib/supabase-client";
import {
  type ComandoItensMateriais,
  supabaseItensMateriaisAdapter,
} from "../infrastructure/supabase-itens-materiais-adapter";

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

async function confirmarSessao(usuario: string, signal?: AbortSignal) {
  const { data, error } = await supabase.auth.getUser();
  if (error || data.user?.id !== usuario || signal?.aborted) throw new Error("Sessão alterada.");
}

export function useItensMateriais(contexto: ContextoItensMateriais, revisaoLista: number) {
  return useQuery({
    queryKey: [...itensMateriaisQueryKeys.itens(contexto), revisaoLista],
    queryFn: async ({ signal }) => {
      await confirmarSessao(contexto.usuario, signal);
      const dados = await supabaseItensMateriaisAdapter.consultar(contexto.listaId, signal);
      await confirmarSessao(contexto.usuario, signal);
      return dados;
    },
    gcTime: 0,
    staleTime: 0,
  });
}

export function useOperarItensMateriais(contexto: ContextoItensMateriais) {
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
    mutationFn: async (comando: ComandoItensMateriais) => {
      if (comando.listaId !== contexto.listaId) throw new Error("Lista alterada.");
      await confirmarSessao(contexto.usuario);
      const recibo = await supabaseItensMateriaisAdapter.operar(comando);
      await confirmarSessao(contexto.usuario);
      return recibo;
    },
    onSuccess: atualizar,
  });
  return { operacao, atualizar };
}
