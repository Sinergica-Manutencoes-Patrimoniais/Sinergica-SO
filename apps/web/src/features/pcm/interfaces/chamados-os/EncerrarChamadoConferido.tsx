import { useMutation, useQueryClient } from "@tanstack/react-query";
import { useRef, useState } from "react";
import { flagLigada } from "../../../../config/flags-sso";
import { supabase } from "../../../../lib/supabase-client";
import { AptidaoChamado } from "./AptidaoChamado";
type Pedido = {
  requestId: string;
  clienteId: string;
  chamadoId: string;
  revision: number;
  motivo: string;
};

type Props = {
  usuario: string;
  cliente: string;
  chamado: string;
  revision: number;
  incompleto: boolean;
};
export function EncerrarChamadoConferido(props: Props) {
  return (
    <EncerrarChamadoConferidoInterno
      key={JSON.stringify([props.usuario, props.cliente, props.chamado])}
      {...props}
    />
  );
}
function EncerrarChamadoConferidoInterno({
  usuario,
  cliente,
  chamado,
  revision,
  incompleto,
}: Props) {
  const cache = useQueryClient();
  const storageKey = `sso-encerrar-chamado:${JSON.stringify([usuario, cliente, chamado])}`;
  const trava = useRef(false);
  async function conferirSessao() {
    const { data, error } = await supabase.auth.getUser();
    if (error || data.user?.id !== usuario) throw new Error("Sessão alterada.");
  }
  const [motivo, setMotivo] = useState("");
  const [confirmado, setConfirmado] = useState<string | null>(null);
  const [aviso, setAviso] = useState("");
  const fotografia = JSON.stringify([usuario, cliente, chamado, revision, motivo.trim()]);
  const [pendente, setPendente] = useState<Pedido | "invalido" | null>(() => {
    try {
      const raw = sessionStorage.getItem(storageKey);
      if (!raw) return null;
      const p = JSON.parse(raw) as Pedido;
      return p.clienteId === cliente &&
        p.chamadoId === chamado &&
        typeof p.requestId === "string" &&
        Number.isSafeInteger(p.revision) &&
        typeof p.motivo === "string"
        ? p
        : "invalido";
    } catch {
      return "invalido";
    }
  });
  async function limparTentativa(p: Pedido) {
    await conferirSessao();
    if (sessionStorage.getItem(storageKey) !== JSON.stringify(p)) return false;
    sessionStorage.removeItem(storageKey);
    setPendente(null);
    setConfirmado(null);
    return true;
  }

  async function atualizarConsultas() {
    await Promise.all([
      cache.invalidateQueries({ queryKey: ["gestao-escopo-chamado", usuario, cliente, chamado] }),
      cache.invalidateQueries({
        queryKey: ["chamado-escopo-avaliacao", usuario, cliente, chamado],
      }),
      cache.invalidateQueries({ queryKey: ["aptidao-chamado", usuario, cliente, chamado] }),
      cache.invalidateQueries({ queryKey: ["aptidao-chamado-itens", usuario, cliente, chamado] }),
      cache.invalidateQueries({ queryKey: ["reabrir-chamado", usuario, cliente, chamado] }),
    ]);
  }
  const envio = useMutation({
    mutationFn: async (p: Pedido) => {
      await conferirSessao();
      if (sessionStorage.getItem(storageKey) !== JSON.stringify(p))
        throw new Error("Tentativa alterada.");
      const { data, error } = await supabase.schema("pcm").rpc("sso_encerrar_chamado_conferido", {
        p_request_id: p.requestId,
        p_cliente_id: p.clienteId,
        p_chamado_id: p.chamadoId,
        p_expected_revision: p.revision,
        p_motivo: p.motivo,
      });
      if (error) throw error;
      await conferirSessao();
      if (!data || data.requestId !== p.requestId || data.osAlteradas !== false)
        throw new Error("Resposta inválida.");
    },
    onSuccess: async (_resultado, p) => {
      await atualizarConsultas();
      try {
        if (!(await limparTentativa(p))) {
          setAviso("Transição registrada, mas tentativa local alterada. Reabra para conferir.");
          return;
        }
      } catch {
        setAviso("Tentativa local não pôde ser removida; procure suporte.");
        return;
      }
      setAviso("Encerramento registrado; nenhuma OS foi alterada.");
    },
    onError: async (erro, p) => {
      // Somente erros explícitos que abortaram a transação liberam um novo pedido.
      const resposta = erro as { code?: string; message?: string } | null;
      const escopoPendente =
        resposta?.code === "23514" && resposta.message === "escopo_nao_atendido";
      const revisaoObsoleta = resposta?.code === "40001" && resposta.message === "revisao_obsoleta";
      if (escopoPendente || revisaoObsoleta) {
        try {
          if (await limparTentativa(p)) {
            setAviso(
              escopoPendente
                ? "Finalize as OS e confira as parcelas, a composição do escopo e as continuidades antes de encerrar."
                : "O Chamado mudou. Confira a revisão atual antes de encerrar.",
            );
            await atualizarConsultas();
            return;
          }
        } catch {
          // A sessão ou o armazenamento mudou. Preserva o pedido para reconciliação.
        }
      }
      setAviso(
        resposta?.code === "55000"
          ? "O encerramento deste Chamado ainda não foi liberado."
          : resposta?.code === "42501"
            ? "Você não tem permissão para encerrar este Chamado neste Cliente."
            : resposta?.code === "55P03"
              ? "As permissões estão sendo atualizadas. Aguarde e repita a mesma tentativa."
              : "Resultado não confirmado. Confira a situação do Chamado antes de repetir a tentativa.",
      );
    },
    onSettled: () => {
      trava.current = false;
    },
  });
  const enviar = (p: Pedido) => {
    if (trava.current) return;
    try {
      const salvo = sessionStorage.getItem(storageKey);
      if (pendente ? salvo !== JSON.stringify(p) : salvo !== null) {
        setAviso("Tentativa local alterada. Reabra para conferir.");
        return;
      }
      if (!pendente) sessionStorage.setItem(storageKey, JSON.stringify(p));
    } catch {
      setAviso("Não foi possível guardar ou conferir tentativa; nada enviado.");
      return;
    }
    setPendente(p);
    trava.current = true;
    envio.mutate(p);
  };
  return (
    <section aria-label="Encerramento conferido do Chamado">
      <h4>Encerrar Chamado</h4>
      <p>
        Para encerrar, confirme o escopo integral atendido, as continuidades decididas e todas as OS
        finalizadas.
      </p>
      {flagLigada("VITE_SSO_DIAGNOSTICO_APTIDAO_CHAMADO_ENABLED") && (
        <AptidaoChamado usuario={usuario} cliente={cliente} chamado={chamado} />
      )}
      <form
        onSubmit={(e) => {
          e.preventDefault();
          if (pendente || incompleto || confirmado !== fotografia || !motivo.trim()) return;
          enviar({
            requestId: crypto.randomUUID(),
            clienteId: cliente,
            chamadoId: chamado,
            revision,
            motivo: motivo.trim(),
          });
        }}
      >
        <fieldset disabled={!!pendente || envio.isPending || incompleto}>
          <label>
            Motivo{" "}
            <textarea
              required
              maxLength={2000}
              value={motivo}
              onChange={(e) => setMotivo(e.target.value)}
            />
          </label>{" "}
          <label>
            <input
              type="checkbox"
              checked={confirmado === fotografia}
              onChange={(e) => setConfirmado(e.target.checked ? fotografia : null)}
            />{" "}
            Conferi o escopo e autorizo encerrar o Chamado
          </label>
          <button type="submit" disabled={confirmado !== fotografia}>
            Encerrar Chamado
          </button>
        </fieldset>
      </form>
      {pendente === "invalido" && <p role="alert">Tentativa local ilegível; procure suporte.</p>}
      {pendente && pendente !== "invalido" && (
        <button type="button" disabled={envio.isPending} onClick={() => enviar(pendente)}>
          Repetir tentativa pendente
        </button>
      )}
      {aviso && <output>{aviso}</output>}
    </section>
  );
}
