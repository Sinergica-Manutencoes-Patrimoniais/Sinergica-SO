import { portalInformarMaterialSchema, portalListaMateriaisSchema } from "@sinergica/shared";
import { z } from "zod";
import { flagLigada } from "../../../config/flags-sso";
import { supabase } from "../../../lib/supabase-client";
import { itemMaterialPortalSchema } from "./supabase-portal-itens-materiais-adapter";

const lista = portalListaMateriaisSchema;
const listaComItens = lista
  .extend({
    itens: z.array(itemMaterialPortalSchema).min(1).max(100).nullable().optional(),
  })
  .refine(
    ({ linhas, itens }) =>
      !itens ||
      (itens.length === linhas.length &&
        new Set(itens.map((item) => item.itemId)).size === itens.length),
  );
export type ListaPortal = z.infer<typeof listaComItens>;
const pedidoSchema = portalInformarMaterialSchema;
export type PedidoDisponibilidade = z.infer<typeof pedidoSchema>;
export const validarPedidoDisponibilidade = (input: unknown) => pedidoSchema.parse(input);

const reciboDisponibilidade = z.object({
  requestId: z.string(),
  aggregateId: z.string(),
  revision: z.number().int(),
  state: lista.shape.estado,
  situacaoDeclarada: pedidoSchema.shape.situacao.optional(),
});

function conferirReciboDisponibilidade(data: unknown, p: PedidoDisponibilidade) {
  const recibo = reciboDisponibilidade.parse(data);
  if (
    recibo.requestId !== p.requestId ||
    recibo.aggregateId !== p.listaId ||
    recibo.revision !== p.expectedRevision + 1 ||
    (recibo.situacaoDeclarada ?? recibo.state) !== p.situacao
  )
    throw new Error("Resposta inválida.");
}

export async function conferirSessaoMateriais(userId: string, signal?: AbortSignal) {
  const { data, error } = await supabase.auth.getUser();
  if (error || data.user?.id !== userId || signal?.aborted) throw new Error("Sessão alterada.");
}

export async function listarMateriaisPortal(
  clienteId: string,
  osId: string,
  apos: string | null,
  signal?: AbortSignal,
  userId?: string,
) {
  const mediada = flagLigada("VITE_SSO_MATERIAIS_ATUAIS_PORTAL_MEDIADOS_ENABLED");
  const porItem = flagLigada("VITE_SSO_PORTAL_MATERIAIS_POR_ITEM_ENABLED");
  if ((mediada || porItem) && !userId) throw new Error("Sessão necessária.");
  if (userId) await conferirSessaoMateriais(userId, signal);
  const parametros = { p_cliente_id: clienteId, p_os_id: osId, p_apos: apos };
  let consulta = porItem
    ? supabase.schema("pcm").rpc("sso_portal_listar_materiais_por_item", {
        ...parametros,
        p_ator_id: userId,
      })
    : mediada
      ? supabase
          .schema("pcm")
          .rpc("sso_portal_listar_materiais_mediada", { ...parametros, p_ator_id: userId })
      : supabase.schema("pcm").rpc("sso_portal_listar_materiais", parametros);
  if (signal) consulta = consulta.abortSignal(signal);
  const { data, error } = await consulta;
  if (error) throw error;
  const resultado = z
    .array(porItem ? listaComItens : lista)
    .max(20)
    .parse(data);
  let anterior = apos?.toLowerCase() ?? null;
  for (const item of resultado) {
    if (
      item.ordem_servico_id.toLowerCase() !== osId.toLowerCase() ||
      (anterior !== null && item.id.toLowerCase() <= anterior)
    ) {
      throw new Error("Resposta inválida.");
    }
    anterior = item.id.toLowerCase();
  }
  if (userId) await conferirSessaoMateriais(userId, signal);
  return resultado;
}
export async function informarDisponibilidadePortal(
  input: PedidoDisponibilidade,
  userId?: string,
  contexto?: { clienteId: string; osId: string },
) {
  const p = validarPedidoDisponibilidade(input);
  const mediada = flagLigada("VITE_SSO_DISPONIBILIDADE_MATERIAIS_PORTAL_MEDIADA_ENABLED");
  if (mediada && (!userId || !contexto)) throw new Error("Sessão e contexto necessários.");
  if (userId) await conferirSessaoMateriais(userId);
  const parametros = {
    p_request_id: p.requestId,
    p_lista_id: p.listaId,
    p_expected_revision: p.expectedRevision,
    p_situacao: p.situacao,
  };
  const { data, error } = await (mediada
    ? supabase.schema("pcm").rpc("sso_portal_informar_material_mediado", {
        ...parametros,
        p_ator_id: userId,
        p_cliente_id: contexto?.clienteId,
        p_os_id: contexto?.osId,
      })
    : supabase.schema("pcm").rpc("sso_portal_informar_material", parametros));
  if (error) throw error;
  conferirReciboDisponibilidade(data, p);
  if (userId) await conferirSessaoMateriais(userId);
}

export async function consultarReciboDisponibilidadePortal(
  input: PedidoDisponibilidade,
  userId: string,
  clienteId: string,
  osId: string,
) {
  const p = validarPedidoDisponibilidade(input);
  await conferirSessaoMateriais(userId);
  const { data, error } = await supabase
    .schema("pcm")
    .rpc("sso_portal_recibo_disponibilidade_material", {
      p_ator_id: userId,
      p_cliente_id: clienteId,
      p_os_id: osId,
      p_request_id: p.requestId,
      p_lista_id: p.listaId,
      p_expected_revision: p.expectedRevision,
      p_situacao: p.situacao,
    });
  if (error) throw error;
  conferirReciboDisponibilidade(data, p);
  await conferirSessaoMateriais(userId);
}
