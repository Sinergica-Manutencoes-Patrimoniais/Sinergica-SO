// E01-S125 — nenhum clique cria task automaticamente: primeiro busca preview sem efeito, depois
// exige confirmação explícita. O contrato de Edge devolve somente campos não secretos.
import { Button, Modal } from "@sinergica/ui";
import { useEffect, useState } from "react";
import { erroDetalhado } from "../../../lib/http/edge-function-error";
import { supabase } from "../../../lib/supabase-client";
import { AjudaPcm } from "./AjudaPcm";

interface PreviewAuvo {
  jaAberta: boolean;
  taskIdExistente: number | null;
  podeAbrir: boolean;
  pendencias: string[];
  payload: {
    customerId: number | null;
    taskTypeId: number | null;
    priority: number;
    orientation: string;
  };
  conferenciaPcm: {
    cliente: string;
    tecnico: string;
    dataAgendada: string | null;
    local: string | null;
  };
}

export function AbrirOsAuvoModal({
  osId,
  onFechar,
  onAberta,
}: { osId: string; onFechar: () => void; onAberta: () => void }) {
  const [preview, setPreview] = useState<PreviewAuvo | null>(null);
  const [erro, setErro] = useState<string | null>(null);
  const [salvando, setSalvando] = useState(false);
  // E01-S196 AC-9: abrir manualmente é contingência, não o fluxo normal (confirmação PCM + T-24)
  // — exige motivo registrado e auditado, nunca só um clique.
  const [motivo, setMotivo] = useState("");

  useEffect(() => {
    let ativo = true;
    async function carregar() {
      setErro(null);
      const { data, error } = await supabase.functions.invoke("pcm-auvo-open-task", {
        body: { osId, dryRun: true },
      });
      if (error) {
        const falha = await erroDetalhado(
          error,
          "Não foi possível consultar a prévia da OS no Auvo. Confira a disponibilidade da integração.",
        );
        if (ativo) setErro(falha.message);
        return;
      }
      if (ativo) setPreview(data as PreviewAuvo);
    }
    carregar();
    return () => {
      ativo = false;
    };
  }, [osId]);

  async function confirmar() {
    if (!motivo.trim()) {
      setErro("Informe o motivo da abertura manual — vira contingência auditada.");
      return;
    }
    setSalvando(true);
    setErro(null);
    try {
      const { data, error } = await supabase.functions.invoke("pcm-auvo-open-task", {
        body: { osId, dryRun: false, requestId: crypto.randomUUID(), motivo: motivo.trim() },
      });
      if (error)
        throw await erroDetalhado(
          error,
          "Não foi possível confirmar a abertura no Auvo. Confira se uma tarefa foi criada antes de tentar novamente.",
        );
      const resultado = data as { ok?: boolean; taskId?: number; detail?: string };
      if (!resultado.ok)
        throw new Error(resultado.detail ?? "Auvo não confirmou a abertura. Tente novamente.");
      onAberta();
      onFechar();
    } catch (causa) {
      setErro(causa instanceof Error ? causa.message : "Não foi possível abrir OS no Auvo.");
    } finally {
      setSalvando(false);
    }
  }

  return (
    <Modal
      open
      onOpenChange={(open) => {
        if (!open) onFechar();
      }}
      titulo="Abrir OS no Auvo?"
      descricao="Confira dados. Nada foi enviado durante esta prévia."
    >
      <div className="space-y-3 text-body">
        <AjudaPcm assunto="auvo" rotulo="Ajuda com envio e pendências Auvo" />
        {!preview && !erro && <p className="py-8 text-body text-ink-3">Montando prévia…</p>}
        {preview && (
          <div className="space-y-3 text-body">
            {preview.jaAberta ? (
              <p className="rounded-md bg-orange-soft px-3 py-2 text-orange">
                Task Auvo #{preview.taskIdExistente} já existe. Nenhuma duplicata será criada.
              </p>
            ) : (
              <>
                <Campos
                  titulo="Campos enviados"
                  itens={[
                    [
                      "Cliente Auvo",
                      preview.payload.customerId == null
                        ? "Será resolvido ao confirmar"
                        : String(preview.payload.customerId),
                    ],
                    [
                      "Tipo de tarefa",
                      preview.payload.taskTypeId == null
                        ? "Não configurado"
                        : String(preview.payload.taskTypeId),
                    ],
                    ["Prioridade", String(preview.payload.priority)],
                    ["Orientação", preview.payload.orientation],
                  ]}
                />
                <Campos
                  titulo="Conferência PCM"
                  itens={[
                    ["Cliente", preview.conferenciaPcm.cliente],
                    ["Técnico", preview.conferenciaPcm.tecnico],
                    [
                      "Data",
                      preview.conferenciaPcm.dataAgendada
                        ? new Date(preview.conferenciaPcm.dataAgendada).toLocaleString("pt-BR")
                        : "Não agendada",
                    ],
                    ["Local", preview.conferenciaPcm.local ?? "Não informado"],
                  ]}
                />
                {preview.pendencias.map((pendencia) => (
                  <p key={pendencia} className="text-caption text-danger">
                    {pendencia}
                  </p>
                ))}
                <p className="text-micro text-ink-3">
                  Técnico, data e local são exibidos para conferência. Contrato Auvo atual não
                  confirma envio desses campos.
                </p>
              </>
            )}
          </div>
        )}
        {preview && !preview.jaAberta && preview.podeAbrir && (
          <div>
            <label htmlFor="auvo-motivo-contingencia" className="text-caption text-ink-3">
              Motivo da abertura manual (contingência auditada)
            </label>
            <textarea
              id="auvo-motivo-contingencia"
              value={motivo}
              onChange={(e) => setMotivo(e.target.value)}
              className="mt-1 w-full rounded-md border border-line-soft p-2 text-body"
              rows={2}
            />
          </div>
        )}
        {erro && <p className="text-body text-danger">{erro}</p>}
        <div className="flex justify-end gap-2 border-t border-line-soft pt-3">
          <Button variant="secondary" onClick={onFechar}>
            {preview?.jaAberta ? "Fechar" : "Agora não"}
          </Button>
          {preview && !preview.jaAberta && (
            <Button
              variant="primary"
              onClick={confirmar}
              disabled={!preview.podeAbrir || salvando}
              loading={salvando}
            >
              {salvando ? "Abrindo…" : "Confirmar abertura"}
            </Button>
          )}
        </div>
      </div>
    </Modal>
  );
}

function Campos({ titulo, itens }: { titulo: string; itens: Array<[string, string]> }) {
  return (
    <div>
      <p className="mb-1 text-micro font-semibold uppercase tracking-wider text-ink-3">{titulo}</p>
      {itens.map(([rotulo, valor]) => (
        <p
          key={rotulo}
          className="grid grid-cols-[110px_1fr] gap-2 border-b border-line-soft py-1 text-caption"
        >
          <span className="text-ink-3">{rotulo}</span>
          <span className="break-words text-ink">{valor}</span>
        </p>
      ))}
    </div>
  );
}
