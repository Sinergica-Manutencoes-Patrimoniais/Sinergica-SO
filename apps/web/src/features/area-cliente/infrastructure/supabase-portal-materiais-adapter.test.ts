import { beforeEach, describe, expect, it, vi } from "vitest";

const api = vi.hoisted(() => ({ rpc: vi.fn(), getUser: vi.fn() }));
vi.mock("../../../lib/supabase-client", () => ({
  supabase: { schema: () => ({ rpc: api.rpc }), auth: { getUser: api.getUser } },
}));

import {
  consultarReciboDisponibilidadePortal,
  informarDisponibilidadePortal,
} from "./supabase-portal-materiais-adapter";

const ator = "18310000-0000-4000-8000-000000000001";
const cliente = "18310000-0000-4000-8000-000000000002";
const os = "18310000-0000-4000-8000-000000000011";
const pedido = {
  requestId: "18310000-0000-4000-8000-000000000031",
  listaId: "18310000-0000-4000-8000-000000000021",
  expectedRevision: 3,
  situacao: "informada_disponivel",
} as const;
const recibo = { requestId: pedido.requestId, aggregateId: pedido.listaId, revision: 4 };

beforeEach(() => {
  api.rpc.mockReset();
  api.getUser.mockResolvedValue({ data: { user: { id: ator } }, error: null });
});

describe("recibo de declaração de materiais no Portal", () => {
  it("confirma declaração geral preservando o estado real da lista adotada", async () => {
    api.rpc.mockResolvedValue({
      data: { ...recibo, state: "parcial", situacaoDeclarada: pedido.situacao },
      error: null,
    });
    await expect(
      informarDisponibilidadePortal(pedido, ator, { clienteId: cliente, osId: os }),
    ).resolves.toBeUndefined();
    await expect(
      consultarReciboDisponibilidadePortal(pedido, ator, cliente, os),
    ).resolves.toBeUndefined();
  });

  it("aceita recibo legado e recusa uma declaração divergente", async () => {
    api.rpc.mockResolvedValueOnce({ data: { ...recibo, state: pedido.situacao }, error: null });
    await expect(informarDisponibilidadePortal(pedido)).resolves.toBeUndefined();
    api.rpc.mockResolvedValueOnce({
      data: { ...recibo, state: pedido.situacao, situacaoDeclarada: "indisponivel" },
      error: null,
    });
    await expect(informarDisponibilidadePortal(pedido)).rejects.toThrow("Resposta inválida.");
  });
});
