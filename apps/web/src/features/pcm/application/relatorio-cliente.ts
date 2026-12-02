import { z } from "zod";
import { montarRelatorioCliente } from "../domain/relatorio-cliente";
import type { AtividadeRelatorioCliente } from "../domain/relatorio-cliente";
import type { AgendaTecnicoGateway } from "./agenda-tecnico-gateway";
import type { HubOsGateway } from "./hub-os-gateway";
import type { PmocGateway } from "./pmoc-gateway";
import type { QualidadeGateway } from "./qualidade-gateway";
import type { VisitasRelatorioGateway } from "./relatorio-visitas";

function adicionarDias(iso: string, dias: number): string {
  const data = new Date(`${iso}T12:00:00Z`);
  data.setUTCDate(data.getUTCDate() + dias);
  return data.toISOString().slice(0, 10);
}

const dataIso = z.iso.date();

export function erroPeriodoRelatorioCliente({ inicio, fim }: { inicio: string; fim: string }) {
  if (!dataIso.safeParse(inicio).success || !dataIso.safeParse(fim).success) {
    return "Informe as datas de início e fim do período.";
  }
  if (inicio > fim) return "O início do período deve ser anterior ou igual ao fim.";
  return null;
}

/** E01-S135 T2: a leitura do relatório já restringe as OS ao cliente no servidor. O domínio só
 * transforma o conjunto permitido em passado e cronograma, sem acesso ao Supabase. */
export async function obterRelatorioCliente(
  gateway: HubOsGateway,
  agendaGateway: AgendaTecnicoGateway,
  pmocGateway: PmocGateway,
  qualidadeGateway: QualidadeGateway,
  cliente: { id: string; nome: string },
  periodo: { inicio: string; fim: string },
  visitasGateway: VisitasRelatorioGateway,
  signal?: AbortSignal,
) {
  const erroPeriodo = erroPeriodoRelatorioCliente(periodo);
  if (erroPeriodo) throw new Error(erroPeriodo);

  const inicioFuturo = adicionarDias(periodo.fim, 1);
  const fimFuturo = adicionarDias(periodo.fim, 365);
  const [ordens, agenda, preventivas, inspecoes, visitas] = await Promise.all([
    gateway.listarOrdensServico({ clienteId: cliente.id, incluirVinculoVisita: true }),
    agendaGateway.listarSemana(inicioFuturo, fimFuturo),
    pmocGateway.listarProximasPreventivas(),
    qualidadeGateway.listarInspecoes(),
    visitasGateway.listar({
      inicio: periodo.inicio,
      fim: fimFuturo,
      clienteId: cliente.id,
      signal,
    }),
  ]);
  const atividades: AtividadeRelatorioCliente[] = inspecoes
    .filter(
      (inspecao) =>
        inspecao.status === "concluida" &&
        inspecao.clientId === cliente.id &&
        inspecao.dataInspecao >= periodo.inicio &&
        inspecao.dataInspecao <= periodo.fim,
    )
    .map((inspecao) => ({
      numero: `INS-${inspecao.codigo ?? inspecao.id.slice(0, 8)}`,
      titulo: `Inspeção: ${inspecao.titulo}`,
      descricao: inspecao.observacoesGerais,
      data: inspecao.dataInspecao,
      evidenciaUrl: null,
    }));
  const cronograma: AtividadeRelatorioCliente[] = [
    ...visitas
      .filter((visita) =>
        ["planejada", "confirmada", "enviada", "reprogramada"].includes(visita.estado),
      )
      .map((visita) => ({
        numero: `VISITA-${visita.id}`,
        titulo:
          visita.natureza === "extra" ? "Visita extra programada" : "Visita técnica programada",
        descricao: `Início às ${visita.horaInicio}`,
        data: visita.dia,
        evidenciaUrl: null,
      })),
    ...preventivas
      .filter(
        (preventiva) =>
          preventiva.clienteId === cliente.id && preventiva.scheduledDate >= inicioFuturo,
      )
      .map((preventiva) => ({
        numero: `PMOC-${preventiva.id}`,
        titulo: `Preventiva PMOC: ${preventiva.maintenanceType}`,
        descricao: preventiva.imovelNome,
        data: preventiva.scheduledDate,
        evidenciaUrl: null,
      })),
    ...agenda
      .filter((alocacao) => alocacao.clienteId === cliente.id)
      .map((alocacao) => ({
        numero: `AGENDA-${alocacao.id}`,
        titulo: "Visita técnica programada",
        descricao: alocacao.funcionarioNome,
        data: alocacao.data,
        evidenciaUrl: null,
      })),
  ];
  return montarRelatorioCliente(cliente, periodo.inicio, periodo.fim, ordens, {
    atividades,
    cronograma,
  });
}
