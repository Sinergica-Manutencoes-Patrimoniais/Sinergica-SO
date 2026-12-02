import { useMutation, useQueryClient } from "@tanstack/react-query";
import type { ItemClassificado } from "../domain/inspecao-revisao-lote";

export type AlvoBacklogInspecao = {
  alvoTipo: "sistema" | "componente" | "grupo";
  alvoId: string;
};

export type PedidoBacklogInspecao = {
  requestId: string;
  clienteId: string;
  inspecaoId: string;
  itens: (ItemClassificado & AlvoBacklogInspecao)[];
};

export function useGerarBacklogInspecao(
  userId: string | undefined,
  gerar: (pedido: PedidoBacklogInspecao) => Promise<void>,
) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: gerar,
    onSuccess: (_dados, { clienteId }) => {
      void client.invalidateQueries({ queryKey: ["pendencias-tecnicas", userId, clienteId] });
      void client.invalidateQueries({ queryKey: ["backlog-composicoes", userId, clienteId] });
    },
  });
}
