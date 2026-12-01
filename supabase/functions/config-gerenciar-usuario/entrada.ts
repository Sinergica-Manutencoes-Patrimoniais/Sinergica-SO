// Contrato de entrada da config-gerenciar-usuario, separado do index.ts para ser testável sem
// subir o servidor (E01-S211).
import { z } from "https://deno.land/x/zod@v3.23.8/mod.ts";

const PapelSchema = z.enum(["superadmin", "supervisor", "colaborador", "cliente-sindico"]);
const ModuloSchema = z.enum([
  "pcm",
  "atendimento",
  "comercial",
  "financeiro",
  "operacao",
  "marketing",
  "growth",
  "gestao",
  "area-cliente",
]);
const NivelSchema = z.enum(["leitura", "escrita"]);

const ModoSchema = z.discriminatedUnion("tipo", [
  z.object({
    tipo: z.literal("grupo"),
    grupoId: z.string().uuid(),
  }),
  z.object({
    tipo: z.literal("individual"),
    permissoes: z.record(ModuloSchema, NivelSchema).default({}),
  }),
]);

export const InputSchema = z
  .object({
    email: z.string().email(),
    senha: z.string().min(8),
    nome: z.string().min(1),
    papel: PapelSchema,
    modo: ModoSchema,
    clienteId: z.string().uuid().optional(),
  })
  .superRefine((input, ctx) => {
    if (input.papel === "cliente-sindico" && !input.clienteId) {
      ctx.addIssue({ code: z.ZodIssueCode.custom, path: ["clienteId"], message: "clienteId obrigatório" });
    }
    if (input.papel !== "cliente-sindico" && input.clienteId) {
      ctx.addIssue({ code: z.ZodIssueCode.custom, path: ["clienteId"], message: "clienteId só é válido para cliente-sindico" });
    }
  });
