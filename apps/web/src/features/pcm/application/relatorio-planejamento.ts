import { auvoTaskDeepLink, rotuloStatusOs } from "../domain/ordens-servico";
import {
  type ItemRelatorioPlanejamento,
  unirItensPlanejamento,
} from "../domain/relatorio-planejamento";
import type { AgendaTecnicoGateway } from "./agenda-tecnico-gateway";
import type { HubOsGateway } from "./hub-os-gateway";
import type { VisitasRelatorioGateway } from "./relatorio-visitas";

export interface FiltrosRelatorioPlanejamento {
  data: string;
  tecnicoId?: string;
  clienteId?: string;
}

export async function listarItensRelatorioPlanejamento(
  agendaGateway: AgendaTecnicoGateway,
  osGateway: HubOsGateway,
  filtros: FiltrosRelatorioPlanejamento,
  visitasGateway: VisitasRelatorioGateway,
  funcionarios: ReadonlyMap<string, string>,
  signal?: AbortSignal,
): Promise<ItemRelatorioPlanejamento[]> {
  const [agenda, ordens, visitas] = await Promise.all([
    agendaGateway.listarSemana(filtros.data, filtros.data),
    osGateway.listarOrdensServico({
      incluirVinculoVisita: true,
      clienteId: filtros.clienteId,
    }),
    visitasGateway.listar({
      inicio: filtros.data,
      fim: filtros.data,
      clienteId: filtros.clienteId,
      signal,
    }),
  ]);
  const agendaFiltrada = agenda.filter(
    (item) =>
      item.data === filtros.data &&
      (!filtros.tecnicoId || item.funcionarioId === filtros.tecnicoId) &&
      (!filtros.clienteId || item.clienteId === filtros.clienteId),
  );
  const ordensFiltradas = ordens.filter(
    (ordem) =>
      !ordem.temVisita &&
      ordem.status === "planejamento" &&
      (!filtros.tecnicoId || ordem.tecnicoFuncionarioId === filtros.tecnicoId) &&
      ordem.dataAgendada?.slice(0, 10) === filtros.data,
  );
  const base = unirItensPlanejamento(
    agendaFiltrada.map((item) => ({
      id: item.id,
      clienteId: item.clienteId,
      clienteNome: item.clienteNome,
      tecnicoId: item.funcionarioId,
      tecnicoNome: item.funcionarioNome,
      data: item.data,
      horaInicio: item.horaInicio,
    })),
    ordensFiltradas.map((ordem) => ({
      id: ordem.id,
      clienteId: null,
      clienteNome: ordem.clienteNome,
      tecnicoId: ordem.tecnicoFuncionarioId,
      tecnicoNome: ordem.tecnicoNome,
      data: ordem.dataAgendada?.slice(0, 10) ?? null,
      localDescricao: ordem.localDescricao,
      titulo: ordem.titulo,
      prioridade: ordem.prioridade,
      createdAt: ordem.createdAt,
    })),
  );
  const porId = new Map(ordensFiltradas.map((ordem) => [`os:${ordem.id}`, ordem]));
  const legados = base.map((item) => {
    const ordem = porId.get(item.id);
    return ordem
      ? {
          ...item,
          statusExecucao: rotuloStatusOs(ordem.status),
          evidênciaAuvoUrl: auvoTaskDeepLink(ordem.auvoTaskId),
        }
      : item;
  });
  const ordensPorId = new Map(ordens.map((ordem) => [ordem.id, ordem]));
  const programadas = visitas.flatMap((visita): ItemRelatorioPlanejamento[] => {
    if (filtros.tecnicoId && !visita.equipeIds.includes(filtros.tecnicoId)) return [];
    const equipe = visita.equipeIds
      .map((id) => funcionarios.get(id))
      .filter(Boolean)
      .join(", ");
    return visita.osIds.flatMap((id) => {
      const ordem = ordensPorId.get(id);
      return ordem
        ? [
            {
              id: `os:${id}`,
              clienteId: visita.clienteId,
              clienteNome: ordem.clienteNome,
              tecnicoId: filtros.tecnicoId ?? null,
              tecnicoNome: equipe || "Sem técnico",
              data: visita.dia,
              horaInicio: visita.horaInicio,
              descricao: ordem.titulo,
              origem: "os",
              statusExecucao: rotuloStatusOs(ordem.status),
              evidênciaAuvoUrl: auvoTaskDeepLink(ordem.auvoTaskId),
            },
          ]
        : [];
    });
  });
  return [...programadas, ...legados].sort((a, b) =>
    (a.horaInicio ?? "99:99").localeCompare(b.horaInicio ?? "99:99"),
  );
}
