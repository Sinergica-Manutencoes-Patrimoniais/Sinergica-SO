import {
  type SaudeSyncRelatorioDiario,
  montarResumoRelatorioDiario,
} from "../domain/relatorio-diario";
import type { ApontamentoHorasGateway } from "./apontamento-horas-gateway";
import type { ChamadosGateway } from "./chamados-gateway";
import type { HubOsGateway } from "./hub-os-gateway";
import type { VisitasRelatorioGateway } from "./relatorio-visitas";

export interface SaudeSyncGatewayRelatorioDiario {
  obterSaudeSync(): Promise<SaudeSyncRelatorioDiario[]>;
}

/** E01-S134 T2: leitura sob demanda. A saúde do Auvo é complementar: se estiver indisponível, o
 * resumo operacional continua e sinaliza essa ausência na seção Atenção. */
export async function obterResumoRelatorioDiario(
  dia: string,
  gateways: {
    ordens: HubOsGateway;
    chamados: ChamadosGateway;
    apontamentos: ApontamentoHorasGateway;
    saude: SaudeSyncGatewayRelatorioDiario;
    visitas: VisitasRelatorioGateway;
  },
  signal?: AbortSignal,
) {
  const [ordens, chamados, apontamentos, resultadoSaude, visitas] = await Promise.all([
    gateways.ordens.listarOrdensServico({ incluirVinculoVisita: true }),
    gateways.chamados.listar(),
    gateways.apontamentos.listarApontamentos(dia, dia),
    gateways.saude.obterSaudeSync().then(
      (saude) => ({ saude, indisponivel: false as const }),
      () => ({ saude: null, indisponivel: true as const }),
    ),
    gateways.visitas.listar({ inicio: dia, fim: dia, signal }),
  ]);
  return montarResumoRelatorioDiario(dia, {
    ordens,
    chamados,
    apontamentos,
    saudeSync: resultadoSaude.saude,
    osPlanejadasEmVisita: new Set(visitas.flatMap((visita) => visita.osIds)),
  });
}
