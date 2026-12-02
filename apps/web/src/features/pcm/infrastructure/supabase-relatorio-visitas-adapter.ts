import { supabase } from "../../../lib/supabase-client";
import type { VisitaRelatorio, VisitasRelatorioGateway } from "../application/relatorio-visitas";

interface LinhaVisita {
  id: string;
  cliente_id: string;
  inicio_em: string;
  dia: string;
  hora_inicio: string;
  estado: string;
  natureza: string;
  os_ids: string[];
  equipe_ids: string[];
}

export const supabaseRelatorioVisitasAdapter: VisitasRelatorioGateway = {
  async listar({ inicio, fim, clienteId, signal }) {
    const visitas: VisitaRelatorio[] = [];
    let cursor: LinhaVisita | undefined;
    for (;;) {
      const consulta = supabase.schema("pcm").rpc("sso_relatorio_visitas", {
        p_inicio: inicio,
        p_fim: fim,
        p_cliente_id: clienteId ?? null,
        p_apos_inicio: cursor?.inicio_em ?? null,
        p_apos_id: cursor?.id ?? null,
      });
      const { data, error } = await (signal ? consulta.abortSignal(signal) : consulta);
      if (error) throw error;
      const pagina = (data ?? []) as LinhaVisita[];
      for (const linha of pagina) {
        visitas.push({
          id: linha.id,
          clienteId: linha.cliente_id,
          dia: linha.dia,
          horaInicio: linha.hora_inicio.slice(0, 5),
          estado: linha.estado,
          natureza: linha.natureza,
          osIds: linha.os_ids,
          equipeIds: linha.equipe_ids,
        });
      }
      if (pagina.length < 100) return visitas;
      cursor = pagina.at(-1);
    }
  },
};
