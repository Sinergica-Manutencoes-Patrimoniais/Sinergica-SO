import { numeroOsParaExibicao } from "../../../lib/referencias";
import type { Chamado } from "./chamados";
import { STATUS_HISTORICO } from "./cliente-360";
import type { TipoOsHub } from "./hub-os";

export type StatusOrdemServico =
  | "solicitacao"
  | "corretiva"
  | "backlog"
  | "planejamento"
  | "em_execucao"
  /** E01-S194 AC-8: parada obrigatória entre em_execucao e finalizado — o Auvo finalizar a
   * tarefa no campo não finaliza mais a OS direto; o PCM decide. */
  | "validacao_pcm"
  | "finalizado"
  | "cancelado";

export type PrioridadeOrdemServico = "baixa" | "normal" | "media" | "alta" | "critica";

export interface OrdemServicoOperacional {
  id: string;
  numero: string;
  titulo: string;
  descricao: string | null;
  clienteId?: string;
  clienteNome: string;
  categoria: string;
  status: string;
  prioridade: PrioridadeOrdemServico | string;
  scorePcm: number;
  gravidade: number | null;
  urgencia: number | null;
  tendencia: number | null;
  /** E01-S82: "Dor do cliente" (D do GUTD) — `null` em OS antigas (retrocompat, AC-4). */
  dorCliente: number | null;
  /** E01-S83 AC-4: texto livre, distinto da `descricao` (que descreve o problema reportado). */
  observacao: string | null;
  /** E01-S83 AC-3: item de inspeção que originou este item de backlog — `null` na maioria das OS
   * (cadastro direto/Auvo). Pipeline completo de inspeção→backlog é E01-S90; aqui só exibimos. */
  origemInspecaoItemId: string | null;
  auvoTaskId: number | null;
  auvoSyncStatus: string | null;
  auvoSyncError: string | null;
  createdAt: string;
  /** E01-S38: dado rico da tarefa Auvo (Kanban/timeline/calendário) — null em OS manual. */
  tecnicoFuncionarioId: string | null;
  tecnicoNome: string | null;
  dataAgendada: string | null;
  checkInAt: string | null;
  checkOutAt: string | null;
  finalizadaEm?: string | null;
  temVisita?: boolean;
  detalhes: Record<string, unknown> | null;
  /** E01-S07: tipo do Hub (C1/C2/P1/P2/IN), gravado — `null` = fora do Hub (melhoria/outro). */
  tipoOs: TipoOsHub | null;
  pmocScheduleId: string | null;
  /** E01-S192 AC-9: origem preventiva (ocorrência) da OS — link de volta pro Plano legado que a
   * gerou; `null` em OS corretiva/manual. */
  ocorrenciaPreventivaId: string | null;
  /** E01-S116: Chamado de origem — desde E01-S99, é a mesma entidade em fase distinta; `null`
   * defensivamente (não deveria existir depois de E01-S99), usado pra navegar Kanban→Chamado. */
  chamadoId: string | null;
  /** E01-S117 AC-7: campos de intake do Chamado (a OS é a evolução dele) — exibidos no "Resumo da
   * OS". Já existiam na linha (`OrdemRow`), só não eram mapeados pro domínio. */
  localDescricao: string | null;
  solicitante: string | null;
  origem: string;
  /** E01-S152: fotos do item de inspeção que originou este item (backlog/OS), carregadas na
   * derivação — `[]` pra OS sem origem de inspeção. */
  fotoUrls: string[];
}

// E01-S118 T7: um Chamado recém-aberto ainda NÃO tem linha em `ordens_servico` (só nasce ao
// "Gerar OS"/"Enviar ao backlog") — sem isso, ele desapareceria do board até alguém agir nele,
// contradizendo o próprio ponto 1 do pedido ("sempre se abre um Chamado, que evolui pra OS").
// Solução: exibido como card sintético na coluna Solicitação, `id` prefixado pra nunca colidir
// com um id real de OS. Mesmo item, fase anterior — não é dado novo gravado em lugar nenhum.
const PREFIXO_CARD_CHAMADO_ABERTO = "chamado-aberto:";

export function idCardChamadoAberto(chamadoId: string): string {
  return `${PREFIXO_CARD_CHAMADO_ABERTO}${chamadoId}`;
}

export function ehCardChamadoAberto(id: string): boolean {
  return id.startsWith(PREFIXO_CARD_CHAMADO_ABERTO);
}

export function chamadoAbertoParaCard(
  chamado: Pick<Chamado, "id" | "numero" | "titulo" | "descricao" | "createdAt" | "fotoUrls">,
  clienteNome: string,
): OrdemServicoOperacional {
  return {
    id: idCardChamadoAberto(chamado.id),
    numero: chamado.numero,
    titulo: chamado.titulo,
    descricao: chamado.descricao,
    clienteNome,
    categoria: "corretiva",
    status: "solicitacao",
    prioridade: "normal",
    scorePcm: 0,
    gravidade: null,
    urgencia: null,
    tendencia: null,
    dorCliente: null,
    observacao: null,
    origemInspecaoItemId: null,
    auvoTaskId: null,
    auvoSyncStatus: null,
    auvoSyncError: null,
    createdAt: chamado.createdAt,
    tecnicoFuncionarioId: null,
    tecnicoNome: null,
    dataAgendada: null,
    checkInAt: null,
    checkOutAt: null,
    detalhes: null,
    tipoOs: null,
    pmocScheduleId: null,
    ocorrenciaPreventivaId: null,
    chamadoId: chamado.id,
    localDescricao: null,
    solicitante: null,
    origem: "manual",
    fotoUrls: chamado.fotoUrls,
  };
}

export interface KpisOrdensServico {
  total: number;
  abertas: number;
  emPlanejamento: number;
  emExecucao: number;
  finalizadas: number;
  criticas: number;
}

export const STATUS_OS: Array<{ value: StatusOrdemServico; label: string }> = [
  { value: "solicitacao", label: "Solicitação" },
  { value: "corretiva", label: "Corretiva" },
  { value: "backlog", label: "Backlog" },
  { value: "planejamento", label: "Planejamento" },
  { value: "em_execucao", label: "Em execução" },
  { value: "validacao_pcm", label: "Validação PCM" },
  { value: "finalizado", label: "Finalizado" },
  { value: "cancelado", label: "Cancelado" },
];

// E01-S117: rótulos das origens de intake do Chamado (mesmos valores de `OrigemChamado`).
const ORIGEM_OS_LABEL: Record<string, string> = {
  manual: "Manual",
  cliente_portal: "Portal do Cliente",
  whatsapp: "WhatsApp",
  inspecao: "Inspeção",
  auvo_sync: "Sincronizado do Auvo",
};

export function rotuloOrigemOs(origem: string): string {
  return ORIGEM_OS_LABEL[origem] ?? origem;
}

/** E01-S117 AC-2/AC-3: nunca exibir `OS-XXXX`. `CH-XXXX` é a numeração única (E01-S99) — mantém.
 * Sem CH mas com tarefa Auvo (legado importado): mostra o ID do Auvo, rastreável no Auvo. Sem
 * nenhum dos dois (caso raro): mantém o `numero` cru, é o que existe. */
export function rotuloNumeroOrdem(
  ordem: Pick<OrdemServicoOperacional, "numero" | "auvoTaskId">,
): string {
  if (ordem.numero.startsWith("CH-")) return numeroOsParaExibicao(ordem.numero);
  if (ordem.auvoTaskId !== null) return `Auvo #${ordem.auvoTaskId}`;
  return ordem.numero;
}

/** E01-S120: só um identificador Auvo positivo gera deep-link; legados nulos, zero ou negativos
 * permanecem sem link para não oferecer uma navegação quebrada. */
export function auvoTaskDeepLink(auvoTaskId: number | null | undefined): string | null {
  if (!Number.isInteger(auvoTaskId) || (auvoTaskId ?? 0) <= 0) return null;
  return `https://app.auvo.com.br/informacoes/tarefa/${auvoTaskId}`;
}

export const PRIORIDADE_LABEL: Record<string, string> = {
  baixa: "Baixa",
  normal: "Normal",
  media: "Média",
  alta: "Alta",
  critica: "Crítica",
};

export function rotuloStatusOs(status: string): string {
  return STATUS_OS.find((item) => item.value === status)?.label ?? status;
}

export function statusOsColor(status: string): string {
  if (status === "finalizado") return "bg-success-soft text-success";
  if (status === "cancelado") return "bg-danger-line text-danger";
  if (status === "em_execucao") return "bg-info-soft text-info";
  if (status === "planejamento") return "bg-warning-soft text-warning";
  if (status === "backlog") return "bg-info-line text-info";
  return "bg-line-soft text-ink-2";
}

export function prioridadeColor(prioridade: string): string {
  if (prioridade === "critica") return "bg-danger-line text-danger";
  if (prioridade === "alta") return "bg-warning-soft text-warning";
  if (prioridade === "media" || prioridade === "normal") return "bg-warning-soft text-warning";
  return "bg-line-soft text-ink-2";
}

export function ehOsHistorica(status: string): boolean {
  return (STATUS_HISTORICO as readonly string[]).includes(status);
}

export function ehOsAberta(status: string): boolean {
  return !ehOsHistorica(status);
}

// E01-S142: técnico registra entrada/saída abrindo uma tarefa no Auvo com este título literal —
// vira OS normal (usada no apontamento de horas, E01-S133/S134), mas nunca é item de trabalho a
// tratar. Match exato normalizado (trim + lowercase + sem acento) — título parecido mas diferente
// não é ocultado. Bug real achado em produção (2026-08-15): o título literal do Auvo é
// "INÍCIO VISITA " (com acento e espaço à direita) — o match sem normalizar acento nunca batia
// com "inicio visita" do Set, então a OS continuava aparecendo na lista de Chamados.
const TITULOS_REGISTRO_VISITA = new Set(["inicio visita", "fim visita"]);

function normalizarTitulo(titulo: string): string {
  return titulo
    .trim()
    .normalize("NFD")
    .replace(/\p{Diacritic}/gu, "")
    .toLowerCase();
}

export function ehOsRegistroVisita(titulo: string): boolean {
  return TITULOS_REGISTRO_VISITA.has(normalizarTitulo(titulo));
}

/** E01-S83 AC-2: item de backlog é uma OS aberta ainda sem agendamento — sem data prevista, sem
 * técnico e sem vínculo com tarefa no Auvo (a criação via `abrirOrdemServico` nunca dispara sync
 * com o Auvo — só a transição de status pra `planejamento` dispara, ver trigger
 * `pcm.fn_auvo_create_task_on_planejamento`). Deixa de ser backlog só ao ser planejado/promovido. */
export function ehItemBacklog(
  ordem: Pick<
    OrdemServicoOperacional,
    "status" | "dataAgendada" | "tecnicoFuncionarioId" | "auvoTaskId"
  >,
): boolean {
  return (
    ehOsAberta(ordem.status) &&
    ordem.dataAgendada === null &&
    ordem.tecnicoFuncionarioId === null &&
    ordem.auvoTaskId === null
  );
}

// E01-S151: item de backlog nasce sem Chamado — `numero` vira um placeholder gerado pela trigger
// (migration 0209) só pra satisfazer a constraint `not null unique`, nunca é o sinal usado aqui.
// A fonte da verdade é `chamadoId`, não o formato do texto: achado real em produção (2026-08-16)
// — 3 linhas de antes do ADR-0014 (CH-006/CH-007/CH-0061, de 2026-07-06/07/30) já tinham
// `chamado_id` null mas `numero` gravado direto como "CH-XXX" (relíquia da numeração antiga de
// OS, E01-S88), enganando uma checagem baseada em `numero.startsWith("PRE-")`. Fabrício confirma
// via "Confirmar chamado" antes de o item poder ser planejado (técnico + data).
export function ehItemPreTriagem(ordem: Pick<OrdemServicoOperacional, "chamadoId">): boolean {
  return ordem.chamadoId === null;
}

/** E01-S61 — AC-4: soltar o card na própria coluna de origem não deve disparar alteração de
 * status (evita PATCH/evento vazio no outbox Auvo). */
export function deveAlterarStatusPorDrop(statusOrigem: string, statusDestino: string): boolean {
  return statusOrigem !== statusDestino;
}

export function ordenarBacklogGut<T extends { scorePcm: number; createdAt: string }>(
  ordens: readonly T[],
): T[] {
  return [...ordens].sort(
    (a, b) => b.scorePcm - a.scorePcm || b.createdAt.localeCompare(a.createdAt),
  );
}

export function filtrarBacklogGut<
  T extends { status: string; scorePcm: number; createdAt: string; titulo: string },
>(ordens: readonly T[]): T[] {
  return ordenarBacklogGut(
    ordens.filter((ordem) => ehOsAberta(ordem.status) && !ehOsRegistroVisita(ordem.titulo)),
  );
}

export interface GrupoTecnico {
  tecnicoId: string | null;
  tecnicoNome: string;
  ordens: OrdemServicoOperacional[];
}

/** E01-S38: agrupa por técnico pra timeline — "Sem técnico" sempre por último, os demais em
 * ordem alfabética. OS sem `tecnicoFuncionarioId` (não resolvido ou OS manual) cai no grupo
 * "Sem técnico". */
export function agruparPorTecnico(ordens: readonly OrdemServicoOperacional[]): GrupoTecnico[] {
  const grupos = new Map<string, GrupoTecnico>();
  for (const ordem of ordens) {
    const chave = ordem.tecnicoFuncionarioId ?? "__sem_tecnico__";
    const nome = ordem.tecnicoFuncionarioId ? (ordem.tecnicoNome ?? "Técnico") : "Sem técnico";
    if (!grupos.has(chave))
      grupos.set(chave, { tecnicoId: ordem.tecnicoFuncionarioId, tecnicoNome: nome, ordens: [] });
    grupos.get(chave)?.ordens.push(ordem);
  }
  return [...grupos.values()].sort((a, b) => {
    if (a.tecnicoId == null) return 1;
    if (b.tecnicoId == null) return -1;
    return a.tecnicoNome.localeCompare(b.tecnicoNome);
  });
}

function paraDiaIso(dataIso: string | null): string | null {
  if (!dataIso) return null;
  const data = new Date(dataIso);
  if (Number.isNaN(data.getTime())) return null;
  return `${data.getFullYear()}-${String(data.getMonth() + 1).padStart(2, "0")}-${String(data.getDate()).padStart(2, "0")}`;
}

/** E01-S38: OS cuja `dataAgendada` cai no dia informado (`YYYY-MM-DD`, fuso local do navegador —
 * calendário é uma visão de agenda, não precisa de UTC estrito). */
export function ordensNoDia(
  ordens: readonly OrdemServicoOperacional[],
  diaIso: string,
): OrdemServicoOperacional[] {
  return ordens.filter((ordem) => paraDiaIso(ordem.dataAgendada) === diaIso);
}

/** E01-S145: índice O(N) reutilizado nas 42 células do calendário. */
export function indexarOrdensPorDia(
  ordens: readonly OrdemServicoOperacional[],
): Map<string, OrdemServicoOperacional[]> {
  const indice = new Map<string, OrdemServicoOperacional[]>();
  for (const ordem of ordens) {
    const dia = paraDiaIso(ordem.dataAgendada);
    if (!dia) continue;
    const itens = indice.get(dia);
    if (itens) itens.push(ordem);
    else indice.set(dia, [ordem]);
  }
  return indice;
}

/** E01-S38: grade de 6 semanas (42 dias) pro mês do calendário, começando no domingo anterior (ou
 * igual) ao dia 1 — inclui dias de meses adjacentes pra completar as semanas. */
export function gerarDiasDoMes(ano: number, mes: number): Date[] {
  const primeiroDia = new Date(ano, mes, 1);
  const inicio = new Date(primeiroDia);
  inicio.setDate(inicio.getDate() - primeiroDia.getDay());
  return Array.from({ length: 42 }, (_, indice) => {
    const dia = new Date(inicio);
    dia.setDate(inicio.getDate() + indice);
    return dia;
  });
}

export function formatarDiaIso(data: Date): string {
  return `${data.getFullYear()}-${String(data.getMonth() + 1).padStart(2, "0")}-${String(data.getDate()).padStart(2, "0")}`;
}

/** E01-S41: texto compacto pro tooltip de hover — descrição + os campos de `detalhes` mais úteis
 * pra reconhecer a tarefa sem abrir o painel. `null` quando não há nada pra mostrar (tooltip não
 * aparece nesse caso). */
export function resumoTooltipOrdem(ordem: OrdemServicoOperacional): string | null {
  const detalhes = ordem.detalhes ?? {};
  const texto = (chave: string) =>
    typeof detalhes[chave] === "string" ? (detalhes[chave] as string) : null;
  const tecnico = ordem.tecnicoNome ?? texto("tecnicoNomeAuvo") ?? "não atribuído";
  const linhas = [
    `${rotuloNumeroOrdem(ordem)} · ${rotuloStatusOs(ordem.status)} · ${PRIORIDADE_LABEL[ordem.prioridade] ?? ordem.prioridade}`,
    `Cliente: ${ordem.clienteNome}`,
    `Categoria: ${ordem.categoria} · Técnico: ${tecnico}`,
    ordem.descricao?.trim() || null,
    ordem.observacao?.trim() ? `Observação: ${ordem.observacao.trim()}` : null,
    texto("address") ? `Endereço: ${texto("address")}` : null,
    texto("orientacao") ? `Orientação: ${texto("orientacao")}` : null,
    texto("relato") ? `Relato: ${texto("relato")}` : null,
  ].filter((linha): linha is string => Boolean(linha));
  return linhas.join("\n");
}

// E01-S118 AC-4: métricas operacionais acionáveis, além dos KPIs de status. Puras/testáveis.
export interface MetricasOperacao {
  /** OS na raia de Backlog (aguardando priorização/planejamento). */
  backlog: number;
  /** OS aberta (não histórica) ainda sem técnico atribuído — gargalo de planejamento. */
  semTecnico: number;
  /** OS com erro de sync no Auvo — precisa de intervenção. */
  syncAuvoErro: number;
}

export function calcularMetricasOperacao(
  ordens: readonly OrdemServicoOperacional[],
): MetricasOperacao {
  let backlog = 0;
  let semTecnico = 0;
  let syncAuvoErro = 0;
  for (const ordem of ordens) {
    if (ehOsRegistroVisita(ordem.titulo)) continue;
    if (ordem.status === "backlog") backlog++;
    if (ehOsAberta(ordem.status) && ordem.tecnicoFuncionarioId === null) semTecnico++;
    if (ordem.auvoSyncError !== null) syncAuvoErro++;
  }
  return { backlog, semTecnico, syncAuvoErro };
}

export interface FiltrosOrdens {
  busca: string;
  status: string;
  tecnicoFuncionarioId: string;
  /** E01-S118 AC-5: filtro por Cliente ("todos" = sem filtro). */
  clienteId: string;
  categoria: string;
  dataInicio: string | null;
  dataFim: string | null;
}

export const FILTROS_ORDENS_VAZIO: FiltrosOrdens = {
  busca: "",
  status: "todas",
  tecnicoFuncionarioId: "todos",
  clienteId: "todos",
  categoria: "todas",
  dataInicio: null,
  dataFim: null,
};

/** E01-S42: combina busca/status/técnico/categoria/intervalo de data (E lógico entre todos os
 * filtros preenchidos). Pura pra ser testável sem montar a página. */
export function filtrarOrdens(
  ordens: readonly OrdemServicoOperacional[],
  filtros: FiltrosOrdens,
): OrdemServicoOperacional[] {
  const termo = filtros.busca.trim().toLowerCase();
  return ordens.filter((ordem) => {
    // E01-S142 AC-1: OS de registro de ponto do técnico nunca aparecem em Chamados/OS.
    if (ehOsRegistroVisita(ordem.titulo)) return false;
    const passaBusca =
      termo.length === 0 ||
      ordem.numero.toLowerCase().includes(termo) ||
      ordem.titulo.toLowerCase().includes(termo) ||
      ordem.clienteNome.toLowerCase().includes(termo);
    const passaStatus =
      filtros.status === "todas" ||
      (filtros.status === "ativos" ? ehOsAberta(ordem.status) : ordem.status === filtros.status);
    const passaTecnico =
      filtros.tecnicoFuncionarioId === "todos" ||
      ordem.tecnicoFuncionarioId === filtros.tecnicoFuncionarioId;
    const passaCategoria = filtros.categoria === "todas" || ordem.categoria === filtros.categoria;
    const dataOrdem = ordem.createdAt.slice(0, 10);
    const passaDataInicio = !filtros.dataInicio || dataOrdem >= filtros.dataInicio;
    const passaDataFim = !filtros.dataFim || dataOrdem <= filtros.dataFim;
    return (
      passaBusca && passaStatus && passaTecnico && passaCategoria && passaDataInicio && passaDataFim
    );
  });
}

export function calcularKpisOrdens(ordens: readonly OrdemServicoOperacional[]): KpisOrdensServico {
  return ordens
    .filter((ordem) => !ehOsRegistroVisita(ordem.titulo))
    .reduce<KpisOrdensServico>(
      (kpis, ordem) => ({
        total: kpis.total + 1,
        abertas: kpis.abertas + (ehOsAberta(ordem.status) ? 1 : 0),
        emPlanejamento: kpis.emPlanejamento + (ordem.status === "planejamento" ? 1 : 0),
        emExecucao: kpis.emExecucao + (ordem.status === "em_execucao" ? 1 : 0),
        finalizadas: kpis.finalizadas + (ordem.status === "finalizado" ? 1 : 0),
        criticas: kpis.criticas + (ordem.prioridade === "critica" ? 1 : 0),
      }),
      { total: 0, abertas: 0, emPlanejamento: 0, emExecucao: 0, finalizadas: 0, criticas: 0 },
    );
}
