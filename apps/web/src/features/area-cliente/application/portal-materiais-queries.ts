import { useMutation, useQueryClient } from "@tanstack/react-query";
import { useRef, useState } from "react";
import { z } from "zod";
import type {
  ComandoItemPortal,
  ContextoMateriaisPortal,
} from "../domain/comando-item-material-portal";

const comandoItemPortalSchema: z.ZodType<ComandoItemPortal> = z
  .object({
    requestId: z.string().guid(),
    listaId: z.string().guid(),
    itemId: z.string().guid(),
    expectedRevision: z.number().int().positive(),
    situacao: z.enum(["informada_disponivel", "parcial", "indisponivel"]).nullable(),
  })
  .strict();

export const portalMateriaisQueryKeys = {
  listas: ({ userId, clienteId, osId }: ContextoMateriaisPortal) =>
    ["portal-materiais", userId, clienteId, osId] as const,
};

export function useOperarItemMaterialPortal(
  contexto: ContextoMateriaisPortal,
  listaId: string,
  operar: (contexto: ContextoMateriaisPortal, comando: ComandoItemPortal) => Promise<void>,
) {
  const cache = useQueryClient();
  const queryKey = portalMateriaisQueryKeys.listas(contexto);
  const chave = JSON.stringify(["sso-portal-material-item", ...queryKey.slice(1), listaId]);
  const trava = useRef(false);
  const [mensagem, setMensagem] = useState("");
  const [pendente, setPendente] = useState<ComandoItemPortal | "invalido" | null>(() => {
    try {
      const salvo = sessionStorage.getItem(chave);
      if (salvo === null) return null;
      const comando = comandoItemPortalSchema.parse(JSON.parse(salvo));
      return comando.listaId === listaId ? comando : "invalido";
    } catch {
      return "invalido";
    }
  });

  function limparTentativa(comando: ComandoItemPortal) {
    if (sessionStorage.getItem(chave) !== JSON.stringify(comando)) {
      throw new Error("Tentativa alterada.");
    }
    sessionStorage.removeItem(chave);
    setPendente(null);
  }

  const operacao = useMutation({
    mutationFn: (comando: ComandoItemPortal) =>
      operar(contexto, comandoItemPortalSchema.parse(comando)),
    onSuccess: async (_, comando) => {
      try {
        limparTentativa(comando);
        setMensagem(
          comando.situacao === null ? "Solicitação registrada." : "Disponibilidade informada.",
        );
      } catch {
        setMensagem("Registro confirmado. Consulte suporte para conferir a tentativa local.");
      }
      await cache.invalidateQueries({ queryKey });
    },
    onError: async (erro, comando) => {
      const codigo = erro && typeof erro === "object" && "code" in erro ? erro.code : "";
      if (typeof codigo !== "string" || !/^(22|23|42501$|55000$|40001$)/.test(codigo)) {
        setMensagem("Resultado não confirmado. Repita a mesma tentativa.");
        return;
      }
      try {
        limparTentativa(comando);
        setMensagem("A lista ou o acesso mudou. Confira os materiais antes de tentar novamente.");
      } catch {
        setMensagem("Tentativa local alterada. Consulte suporte.");
      }
      await cache.invalidateQueries({ queryKey });
    },
    onSettled: () => {
      trava.current = false;
    },
  });

  function enviar(comando: ComandoItemPortal) {
    if (trava.current || pendente === "invalido" || comando.listaId !== listaId) return;
    try {
      const existente = sessionStorage.getItem(chave);
      if (existente !== null && existente !== JSON.stringify(comando)) {
        throw new Error("Tentativa divergente.");
      }
      if (existente === null) {
        if (pendente) throw new Error("Tentativa ausente.");
        sessionStorage.setItem(chave, JSON.stringify(comando));
      }
    } catch {
      setMensagem("Não foi possível preservar a tentativa. Consulte suporte.");
      return;
    }
    trava.current = true;
    setMensagem("");
    setPendente(comando);
    operacao.mutate(comando);
  }

  return { enviar, pendente, mensagem, aguardando: operacao.isPending };
}
