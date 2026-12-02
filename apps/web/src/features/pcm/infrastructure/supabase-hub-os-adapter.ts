import { supabase } from "../../../lib/supabase-client";
import type {
  AlterarStatusOsInput,
  FiltrosServidorOrdens,
  HubOsGateway,
} from "../application/hub-os-gateway";
import type { TipoOsHub } from "../domain/hub-os";
import type { KpisOrdensServico, OrdemServicoOperacional } from "../domain/ordens-servico";
import { PESOS_GUTD_PADRAO } from "../domain/priorizacao-backlog";
import type { PesosGutd } from "../domain/priorizacao-backlog";

interface KpiRpcRow {
  total: number | string;
  abertas: number | string;
  em_planejamento: number | string;
  em_execucao: number | string;
  finalizadas: number | string;
  criticas: number | string;
}

interface ClienteRow {
  id: string;
  nome: string;
}

interface FuncionarioRow {
  id: string;
  nome: string;
}

interface OrdemRow {
  id: string;
  client_id: string;
  numero: string;
  titulo: string;
  descricao: string | null;
  categoria: string;
  status: string;
  prioridade: string;
  gravidade: number | null;
  urgencia: number | null;
  tendencia: number | null;
  dor_cliente: number | null;
  observacao: string | null;
  origem_inspecao_item_id: string | null;
  score_pcm: number;
  local_descricao: string | null;
  solicitante: string | null;
  origem: string;
  auvo_task_id: number | null;
  auvo_sync_status: string | null;
  auvo_sync_error: string | null;
  created_at: string;
  updated_at: string | null;
  tecnico_funcionario_id: string | null;
  data_agendada: string | null;
  check_in_at: string | null;
  check_out_at: string | null;
  finalizada_em?: string | null;
  vinculo_visita?: { id: string }[];
  auvo_detalhes: Record<string, unknown> | null;
  tipo_os: TipoOsHub | null;
  pmoc_schedule_id: string | null;
  ocorrencia_preventiva_id: string | null;
  chamado_id: string | null;
  foto_urls: string[] | null;
}

const COLUNAS_OS =
  "id,client_id,numero,titulo,descricao,categoria,status,prioridade,gravidade,urgencia,tendencia,dor_cliente,observacao,origem_inspecao_item_id,score_pcm,local_descricao,solicitante,origem,auvo_task_id,auvo_sync_status,auvo_sync_error,created_at,updated_at,tecnico_funcionario_id,data_agendada,check_in_at,check_out_at,auvo_detalhes,tipo_os,pmoc_schedule_id,ocorrencia_preventiva_id,chamado_id,foto_urls" as const;
const COLUNAS_OS_RELATORIO =
  `${COLUNAS_OS},finalizada_em,vinculo_visita:visita_ordens_servico(id)` as const;

function mapearOrdem(
  row: OrdemRow,
  clientes: Map<string, string>,
  funcionarios: Map<string, string>,
): OrdemServicoOperacional {
  return {
    id: row.id,
    numero: row.numero,
    titulo: row.titulo,
    descricao: row.descricao,
    clienteId: row.client_id,
    clienteNome: clientes.get(row.client_id) ?? "Cliente não identificado",
    categoria: row.categoria,
    status: row.status,
    prioridade: row.prioridade,
    scorePcm: row.score_pcm,
    gravidade: row.gravidade,
    urgencia: row.urgencia,
    tendencia: row.tendencia,
    dorCliente: row.dor_cliente,
    observacao: row.observacao,
    origemInspecaoItemId: row.origem_inspecao_item_id,
    auvoTaskId: row.auvo_task_id,
    auvoSyncStatus: row.auvo_sync_status,
    auvoSyncError: row.auvo_sync_error,
    createdAt: row.created_at,
    tecnicoFuncionarioId: row.tecnico_funcionario_id,
    tecnicoNome: row.tecnico_funcionario_id
      ? (funcionarios.get(row.tecnico_funcionario_id) ?? null)
      : null,
    dataAgendada: row.data_agendada,
    checkInAt: row.check_in_at,
    checkOutAt: row.check_out_at,
    finalizadaEm: row.finalizada_em,
    temVisita: row.vinculo_visita?.length ? true : undefined,
    detalhes: row.auvo_detalhes,
    tipoOs: row.tipo_os,
    pmocScheduleId: row.pmoc_schedule_id,
    ocorrenciaPreventivaId: row.ocorrencia_preventiva_id,
    chamadoId: row.chamado_id,
    localDescricao: row.local_descricao,
    solicitante: row.solicitante,
    origem: row.origem,
    fotoUrls: row.foto_urls ?? [],
  };
}

/** PostgREST tem um teto de linhas por requisição (`db-max-rows`, tipicamente 1000) —
 * `.limit(200)` sozinho já cortava a lista bem antes disso. Pagina via `.range()` até esgotar ou
 * até `LIMITE_PAGINAS` (segurança), reunindo tudo. Achado testando em produção (2026-07-09): com
 * ~2364 OS reais pós-backfill, `limit(200)` fazia os KPIs (Total/Abertas/Execução) mentirem —
 * eram calculados em cima só das 200 mais recentes, não do total real.
 *
 * E01-S44: os filtros de status/técnico/categoria/data (E01-S42) agora são empurrados pro `WHERE`
 * aqui, em vez de buscar tudo e filtrar depois em JS — a paginação acima só entra em jogo se o
 * conjunto FILTRADO ainda for grande (raro). KPIs de verdade (sem baixar OS nenhuma) vêm da RPC
 * `fn_kpis_ordens_servico` (`contarKpis`, abaixo). Busca livre (nome de cliente) continua fora
 * daqui — só existe depois do JOIN em memória, refinada no client (`filtrarOrdens`). */
const TAMANHO_PAGINA = 1000;
const LIMITE_PAGINAS = 10;

async function buscarTodasOrdens(filtros?: FiltrosServidorOrdens): Promise<OrdemRow[]> {
  const todas: OrdemRow[] = [];
  for (let pagina = 0; pagina < LIMITE_PAGINAS; pagina++) {
    const inicio = pagina * TAMANHO_PAGINA;
    let query = supabase
      .schema("pcm")
      .from("ordens_servico")
      .select<typeof COLUNAS_OS | typeof COLUNAS_OS_RELATORIO, OrdemRow>(
        filtros?.incluirVinculoVisita ? COLUNAS_OS_RELATORIO : COLUNAS_OS,
      )
      .is("deleted_at", null);
    if (filtros?.incluirVinculoVisita) query = query.is("vinculo_visita.encerrado_em", null);
    if (filtros?.status) query = query.eq("status", filtros.status);
    if (filtros?.tecnicoFuncionarioId) {
      query = query.eq("tecnico_funcionario_id", filtros.tecnicoFuncionarioId);
    }
    if (filtros?.clienteId) query = query.eq("client_id", filtros.clienteId);
    if (filtros?.categoria) query = query.eq("categoria", filtros.categoria);
    if (filtros?.dataInicio) query = query.gte("created_at", filtros.dataInicio);
    if (filtros?.dataFim) query = query.lte("created_at", `${filtros.dataFim}T23:59:59.999`);
    const { data, error } = await query
      // Desempate por `id` obrigatório: os inserts em lote do backfill (2026-07-09) gravam
      // centenas de linhas com o MESMO `created_at` (uma única transação, `now()` é fixo por
      // statement) — paginar por `.range()` só em `created_at` é instável entre requisições
      // quando há empate (a mesma linha pode cair em duas páginas, causando id duplicado na
      // lista/keys React duplicadas). `id` é único, garante ordem determinística.
      .order("created_at", { ascending: false })
      .order("id", { ascending: true })
      .range(inicio, inicio + TAMANHO_PAGINA - 1);
    if (error) throw error;
    const lote = data ?? [];
    todas.push(...lote);
    if (lote.length < TAMANHO_PAGINA) break;
  }
  return todas;
}

async function clientesPorId(): Promise<Map<string, string>> {
  const { data, error } = await supabase
    .schema("pcm")
    .from("clientes")
    .select("id,nome")
    .is("deleted_at", null);
  if (error) throw error;
  return new Map(((data ?? []) as ClienteRow[]).map((cliente) => [cliente.id, cliente.nome]));
}

async function funcionariosPorId(): Promise<Map<string, string>> {
  const { data, error } = await supabase
    .schema("pcm")
    .from("funcionarios")
    .select("id,nome")
    .is("deleted_at", null);
  if (error) throw error;
  return new Map(
    ((data ?? []) as FuncionarioRow[]).map((funcionario) => [funcionario.id, funcionario.nome]),
  );
}

async function buscarOrdem(id: string): Promise<OrdemRow> {
  const { data, error } = await supabase
    .schema("pcm")
    .from("ordens_servico")
    .select(COLUNAS_OS)
    .eq("id", id)
    .is("deleted_at", null)
    .single();
  if (error) throw error;
  return data as OrdemRow;
}

export const supabaseHubOsAdapter: HubOsGateway = {
  async listarOrdensServico(filtros?: FiltrosServidorOrdens): Promise<OrdemServicoOperacional[]> {
    const [clientes, funcionarios, ordens] = await Promise.all([
      clientesPorId(),
      funcionariosPorId(),
      buscarTodasOrdens(filtros),
    ]);
    return ordens.map((row) => mapearOrdem(row, clientes, funcionarios));
  },

  /** E01-S44: RPC agregada — não baixa nenhuma OS pra calcular os 6 KPIs. */
  async contarKpis(filtros?: FiltrosServidorOrdens): Promise<KpisOrdensServico> {
    const { data, error } = await supabase.schema("pcm").rpc("fn_kpis_ordens_servico", {
      p_status: filtros?.status ?? null,
      p_tecnico_funcionario_id: filtros?.tecnicoFuncionarioId ?? null,
      p_categoria: filtros?.categoria ?? null,
      p_data_inicio: filtros?.dataInicio ?? null,
      p_data_fim: filtros?.dataFim ?? null,
    });
    if (error) throw error;
    const linha = (data as KpiRpcRow[] | null)?.[0];
    return {
      total: Number(linha?.total ?? 0),
      abertas: Number(linha?.abertas ?? 0),
      emPlanejamento: Number(linha?.em_planejamento ?? 0),
      emExecucao: Number(linha?.em_execucao ?? 0),
      finalizadas: Number(linha?.finalizadas ?? 0),
      criticas: Number(linha?.criticas ?? 0),
    };
  },

  async alterarStatus(input: AlterarStatusOsInput): Promise<OrdemServicoOperacional> {
    const { data, error } = await supabase
      .schema("pcm")
      .from("ordens_servico")
      .update({
        status: input.status,
        updated_at: new Date().toISOString(),
        updated_by: input.updatedBy,
      })
      .eq("id", input.id)
      .is("deleted_at", null)
      .select(COLUNAS_OS)
      .single();

    if (error) throw error;
    const [clientes, funcionarios] = await Promise.all([clientesPorId(), funcionariosPorId()]);
    return mapearOrdem((data ?? (await buscarOrdem(input.id))) as OrdemRow, clientes, funcionarios);
  },

  async obterPesosGutd(): Promise<PesosGutd> {
    const { data, error } = await supabase
      .schema("config")
      .from("priorizacao_gutd")
      .select("peso_gravidade,peso_urgencia,peso_tendencia,peso_dor_cliente")
      .eq("id", 1)
      .maybeSingle();
    if (error) throw error;
    if (!data) return PESOS_GUTD_PADRAO;
    return {
      gravidade: data.peso_gravidade,
      urgencia: data.peso_urgencia,
      tendencia: data.peso_tendencia,
      dorCliente: data.peso_dor_cliente,
    };
  },
};
