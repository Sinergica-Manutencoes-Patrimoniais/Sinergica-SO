import { useMutation, useQueryClient } from "@tanstack/react-query";
import { useRef, useState } from "react";
import { z } from "zod";
import { supabase } from "../../../../lib/supabase-client";

// E01-S193 (fatia S4b, T6, ADR-1710): o Chamado em Demanda devolve o escopo ao Backlog. As
// Pendências voltam ao Item de Backlog original (ou a uma sucessora dele, mostrada como o mesmo
// Item) e o Chamado é cancelado com motivo `devolvido_backlog` (`pcm.sso_devolver_demanda_backlog`,
// migration 1927). Com OS não cancelada no Chamado, o servidor recusa.

const pedidoSchema = z
  .object({
    requestId: z.string().guid(),
    clienteId: z.string().guid(),
    chamadoId: z.string().guid(),
    motivo: z.string().min(1).max(2000),
  })
  .strict();
type Pedido = z.infer<typeof pedidoSchema>;
const respostaSchema = z
  .object({
    requestId: z.string().guid(),
    chamadoId: z.string().guid(),
    chamadoStatus: z.literal("cancelado"),
    composicaoLiberadaId: z.string().guid(),
    composicaoDestinoId: z.string().guid(),
    itemBacklogId: z.string().guid(),
    sucessora: z.boolean(),
    pendencias: z
      .array(z.object({ pendenciaId: z.string().guid(), revisao: z.number().int() }).strict())
      .min(1)
      .max(100),
    osCriada: z.literal(false),
    envioAuvo: z.literal(false),
  })
  .strict();

/** Frase final para o PCM (pura, testável). */
export function mensagemDevolucaoBacklog(r: { sucessora: boolean; pendencias: unknown[] }): string {
  const qtd = `${r.pendencias.length} Pendência(s)`;
  return r.sucessora
    ? `${qtd} de volta ao mesmo Item de Backlog (o Item anterior já tinha sido liberado). O Chamado foi cancelado com o motivo informado.`
    : `${qtd} de volta ao Item de Backlog original. O Chamado foi cancelado com o motivo informado.`;
}

/** Mensagem para os erros nomeados do servidor (pura, testável). */
export function mensagemErroDevolucaoBacklog(texto: string): string {
  if (texto.includes("chamado_com_os_ativa"))
    return "O Chamado tem OS não cancelada: devolva a OS a Demanda antes.";
  if (texto.includes("chamado_fora_de_demanda"))
    return "Só um Chamado em Demanda volta ao Backlog.";
  if (texto.includes("chamado_sem_origem_backlog") || texto.includes("escopo_sem_origem_backlog"))
    return "Este Chamado não nasceu de um Item de Backlog (ou ganhou escopo fora dele).";
  if (texto.includes("escopo_ja_atendido")) return "Parte do escopo já foi atendida.";
  if (texto.includes("ciclo_backlog_existente"))
    return "O escopo está num ciclo de devolução próprio: trate por lá.";
  if (texto.includes("pendencia_indisponivel"))
    return "Uma Pendência mudou (resolvida ou alterada): confira antes de devolver.";
  if (texto.includes("sem_acesso") || texto.includes("42501"))
    return "Você não tem a capacidade de gerir o escopo deste Cliente.";
  if (texto.includes("devolucao_backlog_bloqueada"))
    return "Devolver ao Backlog: recurso disponível, ainda não ativado.";
  return "Resultado não confirmado. Repita a mesma tentativa ou procure suporte.";
}

export function DevolverDemandaBacklog({
  userId,
  clienteId,
  chamadoId,
}: {
  userId: string;
  clienteId: string;
  chamadoId: string;
}) {
  const cache = useQueryClient();
  const chave = `devolver-demanda-backlog:${JSON.stringify([userId, clienteId, chamadoId])}`;
  const trava = useRef(false);
  const [motivo, setMotivo] = useState("");
  const [confirmado, setConfirmado] = useState(false);
  const [aviso, setAviso] = useState("");
  const [pendente, setPendente] = useState<Pedido | "invalido" | null>(() => {
    try {
      const raw = sessionStorage.getItem(chave);
      if (!raw) return null;
      const p = pedidoSchema.parse(JSON.parse(raw));
      return p.chamadoId === chamadoId && p.clienteId === clienteId ? p : "invalido";
    } catch {
      return "invalido";
    }
  });
  const envio = useMutation({
    mutationFn: async (p: Pedido) => {
      const sessao = await supabase.auth.getUser();
      if (sessao.error || sessao.data.user?.id !== userId) throw new Error("Sessão alterada.");
      const { data, error } = await supabase.schema("pcm").rpc("sso_devolver_demanda_backlog", {
        p_request_id: p.requestId,
        p_cliente_id: p.clienteId,
        p_chamado_id: p.chamadoId,
        p_motivo: p.motivo,
      });
      if (error) throw new Error(error.message);
      const r = respostaSchema.parse(data);
      if (r.chamadoId !== p.chamadoId) throw new Error("Resposta divergente.");
      return r;
    },
    onSuccess: async (r) => {
      try {
        sessionStorage.removeItem(chave);
      } catch {
        // a tentativa local some na próxima sessão; o servidor já é idempotente
      }
      setPendente(null);
      setAviso(mensagemDevolucaoBacklog(r));
      await cache.invalidateQueries({ queryKey: ["operacao"] });
      await cache.invalidateQueries({ queryKey: ["backlog-composicoes"] });
      await cache.invalidateQueries({ queryKey: ["backlog-item"] });
    },
    onError: (e) => setAviso(mensagemErroDevolucaoBacklog(e instanceof Error ? e.message : "")),
    onSettled: () => {
      trava.current = false;
    },
  });
  const enviar = (p: Pedido) => {
    if (trava.current) return;
    trava.current = true;
    envio.mutate(p);
  };
  const iniciar = () => {
    if (pendente || trava.current || !confirmado) return;
    try {
      const p = pedidoSchema.parse({
        requestId: crypto.randomUUID(),
        clienteId,
        chamadoId,
        motivo: motivo.trim(),
      });
      if (sessionStorage.getItem(chave) !== null) throw new Error();
      sessionStorage.setItem(chave, JSON.stringify(p));
      setPendente(p);
      enviar(p);
    } catch {
      setAviso("Informe o motivo e confira a sessão. Nada foi enviado.");
    }
  };
  return (
    <section aria-label="Devolver ao Backlog">
      <h4>Devolver ao Backlog</h4>
      <p>
        As Pendências deste Chamado voltam ao Item de Backlog de onde saíram e o Chamado é cancelado
        com o motivo informado. Só vale para Chamado em Demanda sem OS ativa.
      </p>
      {pendente === "invalido" && <p role="alert">Tentativa local ilegível. Procure suporte.</p>}
      {pendente && pendente !== "invalido" ? (
        <button type="button" disabled={envio.isPending} onClick={() => enviar(pendente)}>
          Repetir devolução
        </button>
      ) : (
        !pendente && (
          <form
            onSubmit={(e) => {
              e.preventDefault();
              iniciar();
            }}
          >
            <label>
              Motivo da devolução{" "}
              <input
                required
                maxLength={2000}
                value={motivo}
                onChange={(e) => {
                  setMotivo(e.target.value);
                  setConfirmado(false);
                }}
              />
            </label>
            <label>
              <input
                type="checkbox"
                checked={confirmado}
                onChange={(e) => setConfirmado(e.target.checked)}
              />{" "}
              Confirmo devolver o escopo ao Backlog e cancelar este Chamado
            </label>
            <button type="submit" disabled={!confirmado || envio.isPending || !motivo.trim()}>
              Devolver ao Backlog
            </button>
          </form>
        )
      )}
      {aviso && <output>{aviso}</output>}
    </section>
  );
}
