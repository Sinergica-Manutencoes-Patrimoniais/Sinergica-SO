import { z } from "zod";
import { supabase } from "../../../lib/supabase-client";

const id = z.string().guid();
const revisao = z.number().int().positive();
const decimal = z.string().regex(/^\d{1,12}(\.\d{1,6})?$/);
const situacao = z.enum(["informada_disponivel", "parcial", "indisponivel"]);

export const itemMaterialPortalSchema = z
  .object({
    itemId: id,
    estado: z.enum([
      "levantada",
      "aguardando_aquisicao",
      "informada_disponivel",
      "parcial",
      "indisponivel",
      "dispensada",
      "concluida",
    ]),
    informacao: situacao.nullable(),
    campo: z.enum(["recebido", "faltante", "parcial", "errado"]).nullable(),
    adquirida: decimal.nullable(),
    saldo: decimal.nullable(),
    solicitado: z.boolean(),
    solicitada: decimal.nullable(),
    podeDeclarar: z.boolean(),
    podeSolicitar: z.boolean(),
  })
  .strict();

export type ItemMaterialPortal = z.infer<typeof itemMaterialPortalSchema>;
export type ContextoMateriaisPortal = { userId: string; clienteId: string; osId: string };
export const comandoItemPortalSchema = z
  .object({
    requestId: id,
    listaId: id,
    itemId: id,
    expectedRevision: revisao,
    situacao: situacao.nullable(),
  })
  .strict();

export type ComandoItemPortal = z.infer<typeof comandoItemPortalSchema>;
const recibo = z
  .object({
    requestId: id,
    aggregateId: id,
    itemId: id,
    revision: revisao,
    operacao: z.enum(["declarar", "solicitar"]),
  })
  .strict();

async function conferirUsuario(userId: string) {
  const { data, error } = await supabase.auth.getUser();
  if (error || data.user?.id !== userId) throw new Error("Sessão alterada.");
}

export async function operarItemMaterialPortal(
  { userId, clienteId, osId }: ContextoMateriaisPortal,
  entrada: ComandoItemPortal,
) {
  const c = comandoItemPortalSchema.parse(entrada);
  await conferirUsuario(userId);
  const { data, error } = await supabase.schema("pcm").rpc("sso_portal_operar_item_material", {
    p_ator_id: userId,
    p_cliente_id: clienteId,
    p_os_id: osId,
    p_request_id: c.requestId,
    p_lista_id: c.listaId,
    p_expected_revision: c.expectedRevision,
    p_item_id: c.itemId,
    p_situacao: c.situacao,
  });
  if (error) throw error;
  await conferirUsuario(userId);
  const r = recibo.parse(data);
  if (
    r.aggregateId !== c.listaId ||
    r.itemId !== c.itemId ||
    r.requestId !== c.requestId ||
    r.revision !== c.expectedRevision + 1 ||
    r.operacao !== (c.situacao === null ? "solicitar" : "declarar")
  ) {
    throw new Error("Recibo de materiais divergente.");
  }
}
