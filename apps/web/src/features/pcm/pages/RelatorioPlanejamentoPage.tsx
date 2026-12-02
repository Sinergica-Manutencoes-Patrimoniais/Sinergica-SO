import { Skeleton } from "@sinergica/ui";
import { useQuery } from "@tanstack/react-query";
import { useState } from "react";
import { useAuth } from "../../../app/auth-context";
import { dataIsoLocal } from "../../../lib/data-br";
import { criarRelatorioPdf } from "../../../lib/pdf/relatorio-pdf";
import { listarOpcoesAgenda } from "../application/agenda-tecnico";
import { listarItensRelatorioPlanejamento } from "../application/relatorio-planejamento";
import {
  type ModoRelatorioPlanejamento,
  formatarTextoRelatorioPlanejamento,
} from "../domain/relatorio-planejamento";
import { supabaseAgendaTecnicoAdapter } from "../infrastructure/supabase-agenda-tecnico-adapter";
import { supabaseHubOsAdapter } from "../infrastructure/supabase-hub-os-adapter";

import { supabaseRelatorioVisitasAdapter } from "../infrastructure/supabase-relatorio-visitas-adapter";

export function RelatorioPlanejamentoPage() {
  const { user } = useAuth();
  const [data, setData] = useState(dataIsoLocal);
  const [tecnicoId, setTecnicoId] = useState("");
  const [clienteId, setClienteId] = useState("");
  const [modo, setModo] = useState<ModoRelatorioPlanejamento>("planejamento");
  const [erro, setErro] = useState<string | null>(null);
  const [copiado, setCopiado] = useState(false);
  const [baixandoPdf, setBaixandoPdf] = useState(false);

  const opcoes = useQuery({
    queryKey: ["pcm", "relatorio-planejamento", "opcoes", user?.id],
    queryFn: () => listarOpcoesAgenda(supabaseAgendaTecnicoAdapter),
    enabled: !!user,
  });
  const [funcionarios, clientes] = opcoes.data ?? [[], []];
  const consulta = useQuery({
    queryKey: ["pcm", "relatorio-planejamento", user?.id, data, tecnicoId, clienteId],
    queryFn: ({ signal }) =>
      listarItensRelatorioPlanejamento(
        supabaseAgendaTecnicoAdapter,
        supabaseHubOsAdapter,
        { data, tecnicoId: tecnicoId || undefined, clienteId: clienteId || undefined },
        supabaseRelatorioVisitasAdapter,
        new Map(funcionarios.map(({ id, nome }) => [id, nome])),
        signal,
      ),
    enabled: !!user && !!data && opcoes.isSuccess,
  });
  const itens = consulta.data ?? [];
  const carregando = opcoes.isFetching || consulta.isFetching;
  const erroConsulta =
    opcoes.isError || consulta.isError ? "Não foi possível gerar o relatório." : null;
  const texto = formatarTextoRelatorioPlanejamento(modo, itens);
  async function copiar() {
    try {
      await navigator.clipboard.writeText(texto);
      setCopiado(true);
    } catch {
      setErro("Não foi possível copiar o relatório.");
    }
  }
  async function baixarPdf() {
    setBaixandoPdf(true);
    try {
      const pdf = await criarRelatorioPdf({
        titulo: "Relatório de Planejamento",
        subtitulo: `${modo === "planejamento" ? "Planejamento" : "Execução"} · ${data}`,
      });
      pdf.escreverTexto(texto);
      const bytes = await pdf.finalizar();
      const conteudo = Uint8Array.from(bytes).buffer;
      const url = URL.createObjectURL(new Blob([conteudo], { type: "application/pdf" }));
      const link = document.createElement("a");
      link.href = url;
      link.download = `relatorio-${data}.pdf`;
      link.click();
      URL.revokeObjectURL(url);
    } catch {
      setErro("Não foi possível gerar o PDF do relatório.");
    } finally {
      setBaixandoPdf(false);
    }
  }

  return (
    <div className="flex flex-col gap-4">
      <div>
        <h1 className="text-heading font-semibold text-ink">Relatório de planejamento</h1>
        <p className="text-body text-ink-3">Agenda e OS planejadas por dia, técnico e cliente</p>
      </div>
      <div className="flex flex-wrap gap-2 rounded-lg border border-line bg-card p-3">
        <input
          aria-label="Data"
          type="date"
          value={data}
          onChange={(e) => {
            setErro(null);
            setCopiado(false);
            setData(e.target.value);
          }}
          className="input"
        />
        <select
          aria-label="Técnico"
          value={tecnicoId}
          onChange={(e) => {
            setErro(null);
            setCopiado(false);
            setTecnicoId(e.target.value);
          }}
          className="input"
        >
          <option value="">Todos os técnicos</option>
          {funcionarios.map((x) => (
            <option key={x.id} value={x.id}>
              {x.nome}
            </option>
          ))}
        </select>
        <select
          aria-label="Cliente"
          value={clienteId}
          onChange={(e) => {
            setErro(null);
            setCopiado(false);
            setClienteId(e.target.value);
          }}
          className="input"
        >
          <option value="">Todos os clientes</option>
          {clientes.map((x) => (
            <option key={x.id} value={x.id}>
              {x.nome}
            </option>
          ))}
        </select>
        <button
          type="button"
          aria-pressed={modo === "planejamento"}
          onClick={() => setModo("planejamento")}
          className={modo === "planejamento" ? "btn-primary" : "btn-secondary"}
        >
          Planejamento
        </button>
        <button
          type="button"
          aria-pressed={modo === "execucao"}
          onClick={() => setModo("execucao")}
          className={modo === "execucao" ? "btn-primary" : "btn-secondary"}
        >
          Execução
        </button>
        <button
          type="button"
          onClick={() => void copiar()}
          disabled={!texto}
          className="btn-secondary"
        >
          {copiado ? "Copiado" : "Copiar"}
        </button>
        <button
          type="button"
          onClick={() => void baixarPdf()}
          disabled={!texto || baixandoPdf}
          className="btn-secondary"
        >
          {baixandoPdf ? "Gerando PDF…" : "Baixar PDF"}
        </button>
      </div>
      {erro || erroConsulta ? (
        <p className="text-body text-danger">{erro ?? erroConsulta}</p>
      ) : carregando ? (
        <Skeleton className="h-4 w-40" />
      ) : itens.length === 0 ? (
        <p className="rounded-lg border border-line p-5 text-body text-ink-3">
          {modo === "execucao"
            ? "Nenhum registro de execução para os filtros selecionados."
            : "Nada planejado para este dia/técnico."}
        </p>
      ) : (
        <pre className="whitespace-pre-wrap rounded-lg border border-line bg-card p-4 text-body text-ink">
          {texto}
        </pre>
      )}
    </div>
  );
}
