export type ContextoMateriaisPortal = { userId: string; clienteId: string; osId: string };
export type ComandoItemPortal = {
  requestId: string;
  listaId: string;
  itemId: string;
  expectedRevision: number;
  situacao: "informada_disponivel" | "parcial" | "indisponivel" | null;
};
