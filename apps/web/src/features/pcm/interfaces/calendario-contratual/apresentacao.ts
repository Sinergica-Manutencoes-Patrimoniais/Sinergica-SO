import { formatarDataBr } from "../../../../lib/data-br";
import type { ContratoCalendario } from "../../application/calendario-contratual-gateway";

export function rotuloContrato(contrato: ContratoCalendario | undefined) {
  if (!contrato) return "Dados do Contrato indisponíveis";
  return `Contrato ${contrato.tipo} · ${contrato.status} · desde ${formatarDataBr(contrato.vigenciaInicio)}`;
}
