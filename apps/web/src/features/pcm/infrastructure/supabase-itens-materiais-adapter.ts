import { z } from "zod";
import { supabase } from "../../../lib/supabase-client";

export const estadoMaterial = z.enum([
  "levantada",
  "aguardando_aquisicao",
  "informada_disponivel",
  "parcial",
  "indisponivel",
  "dispensada",
  "concluida",
]);
const id = z.string().guid();
const revisao = z.number().int().positive();
export const situacaoInformada = z.enum(["informada_disponivel", "parcial", "indisponivel"]);
export const motivoExcecao = z.enum(["faltante", "parcial", "errado", "novo_levantamento"]);
const decimal = z.string().regex(/^\d{1,12}([,.]\d{1,6})?$/);
const texto = z.string().trim().min(1).max(4000);
const ids = z.array(id).min(1).max(1000);
const alvos = z.object({ itens: ids });
const nota = alvos.extend({ observacao: texto.optional() });

const linha = z.object({
  descricao: z
    .string()
    .max(4000)
    .refine((v) => v.trim().length > 0),
  quantidade: z.string().min(1).max(200).nullable(),
  unidade: z.string().min(1).max(200).nullable(),
  trechosOriginais: z.array(z.string()).min(1).max(1000),
  itemId: id.optional(),
  origens: z.array(id).max(1000).optional(),
});
const comando = z.object({ requestId: id, listaId: id, expectedRevision: revisao }).and(
  z.discriminatedUnion("operacao", [
    z.object({ operacao: z.literal("adotar"), dados: z.object({}).strict() }),
    z.object({
      operacao: z.literal("editar"),
      dados: z
        .object({ linhas: z.array(linha.strict()).min(1).max(1000), motivo: texto.optional() })
        .strict(),
    }),
    z.object({
      operacao: z.literal("disponibilidade"),
      dados: alvos.extend({ situacao: situacaoInformada }).strict(),
    }),
    z.object({ operacao: z.literal("conferencia"), dados: nota.strict() }),
    z.object({
      operacao: z.literal("excecao"),
      dados: alvos.extend({ motivo: motivoExcecao, descricao: texto }).strict(),
    }),
    z.object({
      operacao: z.literal("aquisicao"),
      dados: nota.extend({ adquirida: decimal.optional() }).strict(),
    }),
    z.object({ operacao: z.literal("dispensa"), dados: alvos.extend({ motivo: texto }).strict() }),
    z.object({ operacao: z.literal("conclusao"), dados: nota.strict() }),
  ]),
);

const consulta = z.object({
  adotada: z.boolean(),
  habilitada: z.boolean(),
  revisao,
  itens: z.array(
    linha.extend({
      itemId: id,
      estado: estadoMaterial,
      informacao: situacaoInformada.nullable(),
      campo: z.enum(["recebido", "faltante", "parcial", "errado"]).nullable(),
      aquisicao: z.boolean(),
      requerida: decimal.nullable(),
      adquirida: decimal.nullable(),
      saldo: decimal.nullable(),
      solicitada: decimal.nullable().optional(),
    }),
  ),
});
const recibo = z.object({
  aggregateId: id,
  revision: revisao,
  state: estadoMaterial,
  requestId: id,
});

export const tipoEventoMaterial = z.enum([
  "disponibilidade",
  "excecao",
  "aquisicao",
  "dispensa",
  "conclusao",
  "conferencia",
]);
export const dadosEventoPorItem = z
  .object({
    fonte: z.enum(["cliente", "sinergica", "campo", "pcm"]),
    origem: z.literal("portal").optional(),
    itens: z
      .array(
        z.object({
          itemId: id,
          revisaoLinhas: revisao,
          posicao: z.number().int().nonnegative(),
          descricao: z.string(),
        }),
      )
      .min(1),
    situacao: situacaoInformada.optional(),
    motivo: z.string().optional(),
    descricao: z.string().optional(),
    adquirida: decimal.optional(),
    observacao: z.string().optional(),
  })
  .strict();
export const dadosEventoGeralPortal = z
  .object({
    fonte: z.literal("portal"),
    situacao: situacaoInformada,
  })
  .strict();

export type ComandoItensMateriais = z.infer<typeof comando>;
export type ItemMaterial = z.infer<typeof consulta>["itens"][number];
export const validarComandoItens = (entrada: unknown) => comando.parse(entrada);

export async function publicarMateriaisNoPortal(
  contexto: { usuario: string; cliente: string; ordemServico: string },
  pedido: {
    requestId: string;
    listaId: string;
    expectedRevision: number;
    porItem?: boolean;
    linhas: { descricao: string; quantidade: string | null; unidade: string | null }[];
  },
) {
  const { data, error } = await supabase
    .schema("pcm")
    .rpc(
      pedido.porItem
        ? "sso_portal_publicar_itens_materiais"
        : "sso_portal_publicar_materiais_mediada",
      {
        p_ator_id: contexto.usuario,
        p_cliente_id: contexto.cliente,
        p_os_id: contexto.ordemServico,
        p_request_id: pedido.requestId,
        p_lista_id: pedido.listaId,
        p_expected_revision: pedido.expectedRevision,
        p_linhas: pedido.linhas,
      },
    );
  if (error) throw error;
  const revisaoPublicada = pedido.expectedRevision + (pedido.porItem ? 1 : 0);
  if (
    !data ||
    data.aggregateId !== pedido.listaId ||
    data.requestId !== pedido.requestId ||
    data.revision !== revisaoPublicada
  )
    throw new Error("Resposta inválida.");
}

async function confirmarSessao(usuario: string, signal?: AbortSignal) {
  const { data, error } = await supabase.auth.getUser();
  if (error || data.user?.id !== usuario || signal?.aborted) throw new Error("Sessão alterada.");
}

export const supabaseItensMateriaisAdapter = {
  async consultar(usuario: string, listaId: string, signal: AbortSignal) {
    await confirmarSessao(usuario, signal);
    const { data, error } = await supabase
      .schema("pcm")
      .rpc("sso_consultar_itens_materiais", { p_lista_id: id.parse(listaId) })
      .abortSignal(signal);
    if (error) throw error;
    await confirmarSessao(usuario, signal);
    return consulta.parse(data);
  },

  async operar(usuario: string, entrada: ComandoItensMateriais) {
    await confirmarSessao(usuario);
    const c = validarComandoItens(entrada);
    const { data, error } = await supabase.schema("pcm").rpc("sso_operar_itens_materiais", {
      p_request_id: c.requestId,
      p_lista_id: c.listaId,
      p_expected_revision: c.expectedRevision,
      p_operacao: c.operacao,
      p_dados: c.dados,
    });
    if (error) throw error;
    await confirmarSessao(usuario);
    const resultado = recibo.parse(data);
    if (
      resultado.aggregateId !== c.listaId ||
      resultado.requestId !== c.requestId ||
      resultado.revision !== c.expectedRevision + 1
    )
      throw new Error("Recibo de materiais divergente.");
    return resultado;
  },
};
