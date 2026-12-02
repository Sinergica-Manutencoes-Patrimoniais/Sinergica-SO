import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

const api = vi.hoisted(() => ({ rpc: vi.fn(), getUser: vi.fn() }));
vi.mock("../../../lib/supabase-client", () => ({
  supabase: { schema: () => ({ rpc: api.rpc }), auth: { getUser: api.getUser } },
}));

import {
  consultarReciboDisponibilidadePortal,
  informarDisponibilidadePortal,
  listarMateriaisPortal,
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
afterEach(() => vi.unstubAllEnvs());

it("valida a correspondência entre as linhas públicas e a projeção por item", async () => {
  vi.stubEnv("VITE_SSO_PORTAL_MATERIAIS_POR_ITEM_ENABLED", "true");
  const linhas = [{ descricao: "Anel", quantidade: "11", unidade: "un" }];
  const item = {
    itemId: pedido.requestId,
    estado: "parcial",
    informacao: null,
    campo: null,
    adquirida: "10",
    saldo: "1",
    solicitado: true,
    solicitada: "11",
    podeDeclarar: false,
    podeSolicitar: false,
  };
  const lista = {
    id: pedido.listaId,
    ordem_servico_id: os,
    responsavel: "sinergica",
    estado: "parcial",
    revisao: 2,
    linhas,
    publicado_em: "2026-12-02",
    ultima_informacao_em: null,
    ultima_informacao_por: null,
    excecao_atual: false,
  };
  api.rpc
    .mockResolvedValueOnce({ data: [{ ...lista, itens: [item] }], error: null })
    .mockResolvedValueOnce({ data: [{ ...lista, itens: [item, item] }], error: null });
  await expect(listarMateriaisPortal(cliente, os, null, undefined, ator)).resolves.toEqual([
    { ...lista, itens: [item] },
  ]);
  expect(api.rpc).toHaveBeenCalledWith("sso_portal_listar_materiais_por_item", {
    p_ator_id: ator,
    p_cliente_id: cliente,
    p_os_id: os,
    p_apos: null,
  });
  await expect(listarMateriaisPortal(cliente, os, null, undefined, ator)).rejects.toThrow();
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
