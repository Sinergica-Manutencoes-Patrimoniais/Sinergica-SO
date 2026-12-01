import { useMutation, useQueryClient } from "@tanstack/react-query";
import { useRef, useState } from "react";
import { z } from "zod";
import { supabase } from "../../../../lib/supabase-client";

// E01-S193 (fatia S4a, P-04): adiamento sem nova data. A OS em Planejamento que ainda não foi ao
// Auvo é cancelada com motivo e o Chamado volta a Demanda para ser replanejado depois
// (`pcm.sso_devolver_os_demanda`, migration 1925). Com tarefa Auvo, o servidor recusa.

const pedidoSchema = z
  .object({
    requestId: z.string().guid(),
    clienteId: z.string().guid(),
    osId: z.string().guid(),
    motivo: z.string().min(1).max(2000),
  })
  .strict();
type Pedido = z.infer<typeof pedidoSchema>;
const respostaSchema = z
  .object({
    requestId: z.string().guid(),
    osId: z.string().guid(),
    osStatus: z.literal("cancelado"),
    chamadoId: z.string().guid(),
    chamadoStatus: z.string(),
    chamadoVoltouDemanda: z.boolean(),
    envioAuvo: z.literal(false),
  })
  .strict();

/** Frase final para o PCM (pura, testável). */
export function mensagemDevolucaoDemanda(r: { chamadoVoltouDemanda: boolean }): string {
  return r.chamadoVoltouDemanda
    ? "OS cancelada com o motivo informado. O Chamado voltou para Demanda e será replanejado com uma OS nova."
    : "OS cancelada com o motivo informado. O Chamado continua com as outras OS ativas.";
}

/** Mensagem para os erros nomeados do servidor (pura, testável). */
export function mensagemErroDevolucaoDemanda(texto: string): string {
  if (texto.includes("efeito_remoto_exige_reconciliacao"))
    return "Esta OS já tem tarefa no Auvo: reconcilie antes de devolver.";
  if (texto.includes("os_fora_de_planejamento"))
    return "Só uma OS em Planejamento pode voltar para Demanda.";
  if (texto.includes("sem_acesso") || texto.includes("42501"))
    return "Você não tem a capacidade de gerir o escopo deste Cliente.";
  if (texto.includes("devolucao_demanda_bloqueada"))
    return "Devolver a Demanda: recurso disponível, ainda não ativado.";
  return "Resultado não confirmado. Repita a mesma tentativa ou procure suporte.";
}

export function DevolverOsDemanda({
  userId,
  clienteId,
  osId,
}: {
  userId: string;
  clienteId: string;
  osId: string;
}) {
  const cache = useQueryClient();
  const chave = `devolver-os-demanda:${JSON.stringify([userId, clienteId, osId])}`;
  const trava = useRef(false);
  const [motivo, setMotivo] = useState("");
  const [confirmado, setConfirmado] = useState(false);
  const [aviso, setAviso] = useState("");
  const [pendente, setPendente] = useState<Pedido | "invalido" | null>(() => {
    try {
      const raw = sessionStorage.getItem(chave);
      if (!raw) return null;
      const p = pedidoSchema.parse(JSON.parse(raw));
      return p.osId === osId && p.clienteId === clienteId ? p : "invalido";
    } catch {
      return "invalido";
    }
  });
  const envio = useMutation({
    mutationFn: async (p: Pedido) => {
      const sessao = await supabase.auth.getUser();
      if (sessao.error || sessao.data.user?.id !== userId) throw new Error("Sessão alterada.");
      const { data, error } = await supabase.schema("pcm").rpc("sso_devolver_os_demanda", {
        p_request_id: p.requestId,
        p_cliente_id: p.clienteId,
        p_os_id: p.osId,
        p_motivo: p.motivo,
      });
      if (error) throw new Error(error.message);
      const r = respostaSchema.parse(data);
      if (r.osId !== p.osId) throw new Error("Resposta divergente.");
      return r;
    },
    onSuccess: async (r) => {
      try {
        sessionStorage.removeItem(chave);
      } catch {
        // a tentativa local some na próxima sessão; o servidor já é idempotente
      }
      setPendente(null);
      setAviso(mensagemDevolucaoDemanda(r));
      await cache.invalidateQueries({ queryKey: ["operacao"] });
    },
    onError: (e) => setAviso(mensagemErroDevolucaoDemanda(e instanceof Error ? e.message : "")),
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
        osId,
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
    <section aria-label="Devolver a Demanda">
      <h4>Devolver a Demanda (sem nova data)</h4>
      <p>
        Cancela esta OS com o motivo informado e devolve o Chamado para Demanda, para ser
        replanejado depois. Só vale para OS que ainda não foi ao Auvo.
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
              Motivo do adiamento{" "}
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
              Confirmo cancelar esta OS e devolver o Chamado para Demanda
            </label>
            <button type="submit" disabled={!confirmado || envio.isPending || !motivo.trim()}>
              Devolver a Demanda
            </button>
          </form>
        )
      )}
      {aviso && <output>{aviso}</output>}
    </section>
  );
}
