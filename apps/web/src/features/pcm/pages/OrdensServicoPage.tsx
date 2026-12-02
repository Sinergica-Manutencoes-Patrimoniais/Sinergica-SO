import { Button, Modal, Tooltip, useCargaVisivel } from "@sinergica/ui";
import { useQuery, useQueryClient } from "@tanstack/react-query";
import {
  Calendar,
  ClipboardList,
  Clock3,
  Expand,
  Headset,
  Kanban,
  LayoutGrid,
  List,
  RefreshCw,
} from "lucide-react";
import { type ReactNode, useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useAuth } from "../../../app/auth-context";
import { usePermissoes } from "../../../app/permissoes-context";
import { flagLigada } from "../../../config/flags-sso";
import { numeroOsParaExibicao } from "../../../lib/referencias";
import { supabase } from "../../../lib/supabase-client";
import { useDebouncedValue } from "../../../lib/use-debounced-value";
import { carregarDadosAberturaOs } from "../application/abrir-ordem-servico";
import { criarChamado } from "../application/chamados";
import { useDemandaEmAberto } from "../application/contagem-operacional-queries";
import { obterPreferenciaColunas, salvarPreferenciaColunas } from "../application/kanban-colunas";
import type { ConsultaOperacao } from "../application/operacao-gateway";
import {
  marcarConteudoPintadoChamados,
  marcarDadosProntosChamados,
  marcarInicioNavegacaoChamados,
} from "../application/operacao-performance";
import {
  OPERACAO_CATALOGO_STALE_TIME,
  OPERACAO_KPI_VAZIO,
  dadosFeedParaOrdens,
  mesclarDetalhe,
  operacaoQueryKeys,
  resumoParaOrdem,
  useAlterarStatusOperacao,
  useDetalheOperacao,
  useFeedOperacao,
  useFeedsKanban,
  useKpisOperacao,
} from "../application/operacao-queries";
import type { DadosAberturaOs } from "../application/ordem-servico-gateway";
import { listarProximasPreventivas } from "../application/pmoc";
import type { PmocPreventivaResumo } from "../application/pmoc-gateway";
import { carregarResumosChamados } from "../application/resumos-chamados-lote";
import { AbrirOsAuvoModal } from "../components/AbrirOsAuvoModal";
import { AjudaPcm } from "../components/AjudaPcm";
import { ChamadoPainel } from "../components/ChamadoPainel";
import { DetalhesTarefaAuvo } from "../components/DetalhesTarefaAuvo";
import { NovaOrdemServicoModal } from "../components/NovaOrdemServicoModal";
import { NovoChamadoModal } from "../components/NovoChamadoModal";
import { OsCalendarioView } from "../components/OsCalendarioView";
import { OsKanbanView } from "../components/OsKanbanView";
import { OsTimelineView } from "../components/OsTimelineView";
import { CATEGORIAS_OS } from "../domain/abertura-os";
import { type ItemCampoAConciliar, rotuloMotivoCampo } from "../domain/campo-a-conciliar";
import type { ChamadoFormData } from "../domain/chamados";
import { CONTAGEM_OPERACIONAL_VAZIA } from "../domain/contagem-operacional";
import { montarOpcoesTecnico } from "../domain/filtro-tecnicos";
import { TIPO_OS_HUB_LABEL, calcularPrioridadeHub } from "../domain/hub-os";
import {
  COLUNAS_KANBAN_PADRAO,
  type ColunaKanbanId,
  type ColunaKanbanPreferencia,
  alternarVisibilidadeColuna,
  moverColuna,
} from "../domain/kanban-colunas";
import type {
  FiltrosOrdens,
  OrdemServicoOperacional,
  StatusOrdemServico,
} from "../domain/ordens-servico";
import {
  FILTROS_ORDENS_VAZIO,
  PRIORIDADE_LABEL,
  STATUS_OS,
  auvoTaskDeepLink,
  calcularKpisOrdens,
  calcularMetricasOperacao,
  ehCardChamadoAberto,
  filtrarOrdens,
  prioridadeColor,
  resumoTooltipOrdem,
  rotuloNumeroOrdem,
  rotuloOrigemOs,
  rotuloStatusOs,
  statusOsColor,
} from "../domain/ordens-servico";
import { TIPO_MANUTENCAO_LABEL } from "../domain/pmoc";
import { mensagemFalhaStatusLote, transicaoManualOrdem } from "../domain/transicoes-os";
import { supabaseChamadosAdapter } from "../infrastructure/supabase-chamados-adapter";
import { supabaseContagemOperacionalAdapter } from "../infrastructure/supabase-contagem-operacional-adapter";
import { supabaseKanbanColunasAdapter } from "../infrastructure/supabase-kanban-colunas-adapter";
import {
  listarCampoAConciliar,
  obterResumoOsDoCliente,
  resolverPlanoOrigemOs,
  supabaseOperacaoAdapter,
} from "../infrastructure/supabase-operacao-adapter";
import { supabaseOrdemServicoAdapter } from "../infrastructure/supabase-ordem-servico-adapter";
import { supabasePmocAdapter } from "../infrastructure/supabase-pmoc-adapter";
import { DevolverDemandaBacklog } from "../interfaces/chamados-os/DevolverDemandaBacklog";
import { DevolverOsDemanda } from "../interfaces/chamados-os/DevolverOsDemanda";
import { QuadroGerencial } from "../interfaces/chamados-os/QuadroGerencial";
import { CentralMateriaisGlobal } from "../interfaces/listas-materiais/Central";
import { TriagemCampoAConciliar } from "../interfaces/origem-campo/TriagemChamadoProvisorio";
import { PainelLateralBacklog } from "../interfaces/pendencias-tecnicas/PainelLateralBacklog";
import { BacklogGutPage } from "./BacklogGutPage";

type Visao = "lista" | "kanban" | "timeline" | "calendario" | "backlog";

const VISOES: Array<{ value: Visao; label: string; Icone: typeof List }> = [
  { value: "lista", label: "Lista", Icone: List },
  { value: "kanban", label: "Kanban", Icone: Kanban },
  { value: "timeline", label: "Timeline", Icone: Clock3 },
  { value: "calendario", label: "Calendário", Icone: Calendar },
  // E01-S118 AC-3: Backlog GUT deixa de ser tela/menu à parte e vira aba (visão priorizada por GUT).
  { value: "backlog", label: "Backlog", Icone: LayoutGrid },
];

function intervaloAgendaInicial() {
  const hoje = new Date();
  const inicio = new Date(hoje.getFullYear(), hoje.getMonth(), 1);
  inicio.setDate(inicio.getDate() - inicio.getDay());
  const fim = new Date(inicio);
  fim.setDate(fim.getDate() + 41);
  const isoLocal = (data: Date) =>
    `${data.getFullYear()}-${String(data.getMonth() + 1).padStart(2, "0")}-${String(data.getDate()).padStart(2, "0")}`;
  return { inicio: isoLocal(inicio), fim: isoLocal(fim) };
}

export function OrdensServicoPage({
  refreshKey = 0,
  onNovaOs,
  abaInicial,
  osIdInicialToken,
  filtrosIniciais,
  painelOrcamentoOs,
}: {
  refreshKey?: number;
  onNovaOs: () => void;
  /** E01-S118: aba inicial (ex.: `view=backlog` do Dashboard abre já na aba Backlog). */
  abaInicial?: Visao;
  /** Formato `${osId}::${seq}` (E01-S49) — `seq` muda a cada clique no cliente-360, mesmo pra
   * mesma OS, forçando o efeito abaixo a reagir mesmo quando o id não muda de valor. */
  osIdInicialToken?: string;
  /** E01-S75 AC-5: semeia os filtros no mount (ex. vindo de "técnico" no Apontamento de Horas) —
   * a página sempre remonta ao navegar pra cá (branch diferente no switch de `pcmView`), então
   * seed-no-mount basta, sem precisar do padrão seq/useEffect do `osIdInicialToken`. */
  filtrosIniciais?: Partial<FiltrosOrdens>;
  painelOrcamentoOs?: (osId: string) => ReactNode;
}) {
  const { user } = useAuth();
  useState(() => marcarInicioNavegacaoChamados());
  const { carregando: permissoesCarregando, podeAcessar } = usePermissoes();
  const [selecionadaId, setSelecionadaId] = useState<string | null>(null);
  const [origemCentral, setOrigemCentral] = useState<{ cliente: string; os: string } | null>(null);
  const [conversaoPendente, setConversaoPendente] = useState<{
    chamadoId: string;
    statusDestino: Exclude<StatusOrdemServico, "solicitacao">;
  } | null>(null);
  // E01-S118 AC-6: incrementa a cada clique de card pra reabrir o modal de detalhe (mesmo card 2x).
  const [modalDetalheSeq, setModalDetalheSeq] = useState(0);
  const [visao, setVisao] = useState<Visao>(abaInicial ?? "lista");
  const [intervaloAgenda, setIntervaloAgenda] = useState(intervaloAgendaInicial);
  const [filtros, setFiltros] = useState<FiltrosOrdens>(() => ({
    ...FILTROS_ORDENS_VAZIO,
    status: "ativos",
    ...filtrosIniciais,
  }));
  const [prioridadeBacklog, setPrioridadeBacklog] = useState("todas");
  const [salvando, setSalvando] = useState(false);
  const [erroAcao, setErroAcao] = useState<string | null>(null);
  const [reciboBacklog, setReciboBacklog] = useState<{
    userId: string;
    clienteId: string;
    mensagem: string;
  } | null>(null);
  const [selecionados, setSelecionados] = useState<Set<string>>(new Set());
  const [editando, setEditando] = useState(false);
  const [colunasKanban, setColunasKanban] =
    useState<ColunaKanbanPreferencia[]>(COLUNAS_KANBAN_PADRAO);
  const [preventivas, setPreventivas] = useState<PmocPreventivaResumo[]>([]);
  const [novoChamadoAberto, setNovoChamadoAberto] = useState(false);
  const [aberturaAuvoOsId, setAberturaAuvoOsId] = useState<string | null>(null);
  const [triagemCampo, setTriagemCampo] = useState<{
    item: ItemCampoAConciliar;
    clienteId: string;
    userId: string;
  } | null>(null);
  const queryClient = useQueryClient();

  const temLeitura = podeAcessar("pcm", "leitura");
  const temEscrita = podeAcessar("pcm", "escrita");
  const buscaDebounced = useDebouncedValue(filtros.busca, 250);
  const consulta = useMemo<ConsultaOperacao>(
    () => ({
      busca: buscaDebounced || undefined,
      status:
        visao === "backlog"
          ? "ativos"
          : filtros.status === "todas"
            ? "todos"
            : (filtros.status as ConsultaOperacao["status"]),
      tecnicoFuncionarioId:
        filtros.tecnicoFuncionarioId !== "todos" ? filtros.tecnicoFuncionarioId : undefined,
      clienteId: filtros.clienteId !== "todos" ? filtros.clienteId : undefined,
      somenteBacklog: visao === "backlog" || undefined,
      prioridade:
        visao === "backlog" && prioridadeBacklog !== "todas" ? prioridadeBacklog : undefined,
      ocultarTriagemInspecao: visao === "lista" || undefined,
      categoria: filtros.categoria !== "todas" ? filtros.categoria : undefined,
      dataInicio:
        filtros.dataInicio ??
        (visao === "timeline" || visao === "calendario" ? intervaloAgenda.inicio : null),
      dataFim:
        filtros.dataFim ??
        (visao === "timeline" || visao === "calendario" ? intervaloAgenda.fim : null),
      ordem:
        visao === "backlog"
          ? "gutd"
          : visao === "timeline" || visao === "calendario"
            ? "agenda"
            : "recentes",
      limite: visao === "timeline" || visao === "calendario" ? 200 : visao === "kanban" ? 210 : 50,
    }),
    [buscaDebounced, filtros, visao, intervaloAgenda, prioridadeBacklog],
  );
  // E00-S29 — `!permissoesCarregando` saiu daqui de propósito. Ele serializava a tela: nenhuma
  // consulta de dado partia antes da viagem de permissão terminar. `temLeitura` já é `false`
  // enquanto a permissão não resolveu (`podeAcessar` devolve `false` sem dado), então o gate
  // continua igualmente seguro — só deixou de ser sequencial. Com a permissão em cache
  // (permissoes-queries.ts), na segunda visita as consultas partem no primeiro render.
  const consultasAtivas = temLeitura;
  const consultaKpis = useMemo(
    () => ({
      busca: consulta.busca,
      clienteId: consulta.clienteId,
      tecnicoFuncionarioId: consulta.tecnicoFuncionarioId,
      categoria: consulta.categoria,
      dataInicio: consulta.dataInicio,
      dataFim: consulta.dataFim,
    }),
    [consulta],
  );
  const feed = useFeedOperacao(
    supabaseOperacaoAdapter,
    consulta,
    consultasAtivas && visao !== "kanban",
  );
  const feedsKanban = useFeedsKanban(
    supabaseOperacaoAdapter,
    { ...consultaKpis, status: consulta.status, ocultarTriagemInspecao: true },
    consultasAtivas && visao === "kanban",
  );
  const queryKpis = useKpisOperacao(supabaseOperacaoAdapter, consultaKpis, consultasAtivas);
  // E01-S204: Demanda em aberto (três parcelas) e Backlog vêm da contagem oficial do servidor,
  // com os mesmos filtros dos KPIs — não do recorte já carregado na página.
  const queryDemanda = useDemandaEmAberto(
    supabaseContagemOperacionalAdapter,
    consultaKpis,
    consultasAtivas,
  );
  const queryCatalogos = useQuery({
    queryKey: [...operacaoQueryKeys.catalogos(), "abertura-os"],
    queryFn: () => carregarDadosAberturaOs(supabaseOrdemServicoAdapter),
    enabled: consultasAtivas && (visao === "backlog" || visao === "kanban" || visao === "lista"),
    staleTime: OPERACAO_CATALOGO_STALE_TIME,
  });
  const dadosOs: DadosAberturaOs | null = queryCatalogos.data ?? null;
  const mutacaoStatus = useAlterarStatusOperacao(supabaseOperacaoAdapter);
  const paginasFeed = visao === "kanban" ? feedsKanban.pages : feed.data?.pages;
  const ordensCarregadas = useMemo(() => dadosFeedParaOrdens(paginasFeed), [paginasFeed]);
  const chamadosParaResumo = useMemo(
    () =>
      [
        ...new Set(
          (paginasFeed ?? []).flatMap((pagina) =>
            pagina.itens.map((item) => item.chamadoId).filter((id): id is string => !!id),
          ),
        ),
      ].sort(),
    [paginasFeed],
  );
  const resumoChamados = useQuery({
    queryKey: ["s167-resumo-chamados", user?.id, chamadosParaResumo],
    queryFn: ({ signal }) => carregarResumosChamados(chamadosParaResumo, signal),
    enabled:
      consultasAtivas &&
      visao === "kanban" &&
      flagLigada("VITE_SSO_RESUMO_CHAMADOS_ENABLED") &&
      chamadosParaResumo.length > 0,
    staleTime: 0,
    refetchInterval: 30000,
  });
  const clienteSelecionadoId = filtros.clienteId !== "todos" ? filtros.clienteId : null;

  // E01-S199 — fila "Campo a conciliar" (BL 007 AC-5): terceira fila de ENTRADA do Kanban, com
  // as OS que chegaram do Auvo sem ID de Chamado e ainda não foram conciliadas pelo PCM. Só faz
  // sentido com um Cliente específico filtrado (a RPC é por Cliente, como a triagem). `retry:
  // false` porque gate fechado e falta de capacidade são erros permanentes: repetir só atrasaria
  // a mensagem certa.
  const campoAConciliar = useQuery({
    queryKey: operacaoQueryKeys.campoAConciliar(clienteSelecionadoId ?? ""),
    queryFn: ({ signal }) =>
      listarCampoAConciliar(user?.id as string, clienteSelecionadoId as string, signal),
    enabled: Boolean(
      consultasAtivas &&
        visao === "kanban" &&
        user?.id &&
        clienteSelecionadoId &&
        flagLigada("VITE_SSO_CAMPO_A_CONCILIAR_ENABLED"),
    ),
    retry: false,
    staleTime: 0,
  });

  // E00-S28 AC-F3: recurso desligado se anuncia. A RPC devolve erro NOMEADO para cada caso, e
  // cada um pede uma frase diferente — `return null` silencioso aqui seria indistinguível de
  // "não há nada a conciliar", que é justamente o engano que a regra de alcance proíbe.
  const avisoCampoAConciliar = ((): string | null => {
    if (!flagLigada("VITE_SSO_CAMPO_A_CONCILIAR_ENABLED"))
      return "Campo a conciliar: recurso disponível, ainda não ativado.";
    if (!clienteSelecionadoId)
      return "Selecione um Cliente para consultar a fila de conciliação do campo.";
    if (!campoAConciliar.isError) return null;
    const mensagem =
      campoAConciliar.error && typeof campoAConciliar.error === "object"
        ? String((campoAConciliar.error as { message?: unknown }).message ?? "")
        : "";
    if (mensagem.includes("consulta_desabilitada"))
      return "Campo a conciliar: recurso disponível, ainda não ativado para este Cliente.";
    if (mensagem.includes("sem_acesso"))
      return "Campo a conciliar: você não tem a capacidade de validação neste Cliente.";
    return "Não foi possível consultar a fila de conciliação do campo.";
  })();

  const detalhe = useDetalheOperacao(
    supabaseOperacaoAdapter,
    selecionadaId,
    Boolean(selecionadaId),
  );
  const feedPendente = visao === "kanban" ? feedsKanban.isPending : feed.isPending;
  // E00-S29 — o mesmo anti-flash que o DataTable já usa: nada aparece antes de 200ms, e o que
  // apareceu fica no mínimo 400ms. Sem ele, cache quente pinta e apaga o esqueleto no mesmo
  // piscar de olhos.
  const mostrarEsqueleto = useCargaVisivel(feedPendente);
  const feedBuscando = visao === "kanban" ? feedsKanban.isFetching : feed.isFetching;
  const feedErro = visao === "kanban" ? feedsKanban.isError : feed.isError;
  const erroFeed = visao === "kanban" ? feedsKanban.error : feed.error;
  const temProximaPagina =
    visao === "kanban" ? feedsKanban.hasNextPage : !feed.isPlaceholderData && feed.hasNextPage;
  const buscandoProximaPagina =
    visao === "kanban" ? feedsKanban.isFetchingNextPage : feed.isFetchingNextPage;
  const recarregando = feedBuscando || queryKpis.isFetching || queryDemanda.isFetching;
  const carregar = useCallback(async () => {
    setErroAcao(null);
    await Promise.all([
      visao === "kanban" ? feedsKanban.refetch() : feed.refetch(),
      queryKpis.refetch(),
      queryDemanda.refetch(),
      ...(flagLigada("VITE_SSO_RESUMO_CHAMADOS_ENABLED") && chamadosParaResumo.length
        ? [resumoChamados.refetch()]
        : []),
    ]);
  }, [
    visao,
    feedsKanban.refetch,
    feed.refetch,
    queryKpis.refetch,
    queryDemanda.refetch,
    chamadosParaResumo.length,
    resumoChamados.refetch,
  ]);
  const primeiraPinturaMarcada = useRef(false);
  useEffect(() => {
    if (!paginasFeed || primeiraPinturaMarcada.current) return;
    primeiraPinturaMarcada.current = true;
    marcarDadosProntosChamados();
    requestAnimationFrame(() => marcarConteudoPintadoChamados());
  }, [paginasFeed]);

  async function salvarNovoChamado(dados: ChamadoFormData) {
    if (!user) return;
    await criarChamado(supabaseChamadosAdapter, { ...dados, userId: user.id });
    setNovoChamadoAberto(false);
    await carregar();
  }

  // E01-S44: `carregar` agora muda de identidade a cada troca de filtro (server-side), então este
  // efeito NÃO pode reagir a `carregar` mudar — só a `refreshKey` mudar de verdade (senão duplica o
  // fetch: o efeito acima já dispara pela troca de filtro). `refreshKeyAnteriorRef` detecta a
  // mudança real, independente de `carregar` ter sido recriado por outro motivo.
  const refreshKeyAnteriorRef = useRef(refreshKey);
  useEffect(() => {
    if (refreshKey === refreshKeyAnteriorRef.current) return;
    refreshKeyAnteriorRef.current = refreshKey;
    if (refreshKey > 0 && !permissoesCarregando && temLeitura) carregar();
  }, [refreshKey, permissoesCarregando, temLeitura, carregar]);

  // E01-S49: deep-link vindo do cliente-360 — abre o painel de detalhe dessa OS específica
  // independente do filtro ativo (`selecionada` busca no array completo, não no filtrado).
  useEffect(() => {
    const osId = osIdInicialToken?.split("::")[0];
    if (osId) {
      setOrigemCentral(null);
      setSelecionadaId(osId);
    }
  }, [osIdInicialToken]);

  // E01-S84 AC-1/AC-2: preferência de colunas do Kanban é por usuário — carrega só quando a visão
  // Kanban é aberta pela primeira vez (lazy, evita round-trip nas outras visões).
  const colunasCarregadasRef = useRef(false);
  useEffect(() => {
    if (visao !== "kanban" || !user?.id || colunasCarregadasRef.current) return;
    colunasCarregadasRef.current = true;
    obterPreferenciaColunas(supabaseKanbanColunasAdapter, user.id)
      .then(setColunasKanban)
      .catch(() => setColunasKanban(COLUNAS_KANBAN_PADRAO));
    listarProximasPreventivas(supabasePmocAdapter)
      .then(setPreventivas)
      .catch(() => setPreventivas([]));
  }, [visao, user?.id]);

  function persistirColunas(proximo: ColunaKanbanPreferencia[]) {
    setColunasKanban(proximo);
    if (user?.id) salvarPreferenciaColunas(supabaseKanbanColunasAdapter, user.id, proximo);
  }

  function onMoverColunaKanban(id: ColunaKanbanId, direcao: "cima" | "baixo") {
    persistirColunas(moverColuna(colunasKanban, id, direcao));
  }

  function onAlternarVisibilidadeColunaKanban(id: ColunaKanbanId) {
    persistirColunas(alternarVisibilidadeColuna(colunasKanban, id));
  }

  // E01-S07: ordenação opcional pela prioridade do Hub (calculada, nunca gravada) — quem não tem
  // tipoOs (melhoria/outro, fora do Hub) fica sempre por último, sem sumir da lista.
  const [ordenarPorHub, setOrdenarPorHub] = useState(false);

  const temFiltros =
    Boolean(filtros.busca.trim() || filtros.dataInicio || filtros.dataFim) ||
    filtros.clienteId !== "todos" ||
    filtros.tecnicoFuncionarioId !== "todos" ||
    filtros.categoria !== "todas" ||
    filtros.status !== "ativos";
  const preventivasFiltradas = preventivas.filter((item) => {
    const termo = buscaDebounced.trim().toLowerCase();
    const data = item.scheduledDate.slice(0, 10);
    return (
      (filtros.clienteId === "todos" || item.clienteId === filtros.clienteId) &&
      filtros.tecnicoFuncionarioId === "todos" &&
      (filtros.categoria === "todas" || filtros.categoria === "preventiva") &&
      (filtros.status === "ativos" || filtros.status === "todas") &&
      (!filtros.dataInicio || data >= filtros.dataInicio) &&
      (!filtros.dataFim || data <= filtros.dataFim) &&
      [item.clienteNome, item.imovelNome, TIPO_MANUTENCAO_LABEL[item.maintenanceType]].some(
        (texto) => texto.toLowerCase().includes(termo),
      )
    );
  });
  const ordensFiltradas = useMemo(() => {
    const filtrosAplicados = { ...filtros, busca: buscaDebounced };
    const solicitacoesKanban = visao === "kanban" && filtros.status === "solicitacao";
    const ordens = solicitacoesKanban
      ? ordensCarregadas.filter(
          (ordem) => ordem.status === "solicitacao" || ordem.status === "aberto",
        )
      : ordensCarregadas;
    const filtradas = filtrarOrdens(ordens, {
      ...filtrosAplicados,
      status: solicitacoesKanban ? "ativos" : filtrosAplicados.status,
    });
    if (!ordenarPorHub) return filtradas;
    return [...filtradas].sort((a, b) => {
      const prioA = calcularPrioridadeHub(a.tipoOs, a.dataAgendada) ?? Number.POSITIVE_INFINITY;
      const prioB = calcularPrioridadeHub(b.tipoOs, b.dataAgendada) ?? Number.POSITIVE_INFINITY;
      return prioA - prioB;
    });
  }, [ordensCarregadas, filtros, buscaDebounced, ordenarPorHub, visao]);

  // DEF-33: regra em domain/filtro-tecnicos.ts — o técnico selecionado continua na lista
  // mesmo quando o recorte atual não tem OS dele.
  const nomesTecnicosVistos = useRef(new Map<string, string>());
  const tecnicosDisponiveis = useMemo(
    () =>
      montarOpcoesTecnico(
        ordensCarregadas,
        filtros.tecnicoFuncionarioId,
        nomesTecnicosVistos.current,
      ),
    [ordensCarregadas, filtros.tecnicoFuncionarioId],
  );

  const resumoCentral = useQuery({
    queryKey: ["operacao", "resumo-central", user?.id, origemCentral?.cliente, origemCentral?.os],
    queryFn: async ({ signal }) => {
      const antes = await supabase.auth.getUser();
      if (antes.error || !user?.id || antes.data.user?.id !== user.id || signal.aborted)
        throw new Error("Sessão alterada.");
      const resumo = await obterResumoOsDoCliente(
        origemCentral?.cliente ?? "",
        origemCentral?.os ?? "",
        signal,
      );
      const depois = await supabase.auth.getUser();
      if (depois.error || depois.data.user?.id !== user.id || signal.aborted)
        throw new Error("Sessão alterada.");
      return resumo;
    },
    enabled: Boolean(
      user?.id &&
        consultasAtivas &&
        origemCentral &&
        origemCentral.cliente === filtros.clienteId &&
        origemCentral.os === selecionadaId,
    ),
    gcTime: 0,
    retry: false,
  });
  const selecionada = useMemo(() => {
    if (
      origemCentral &&
      (origemCentral.cliente !== filtros.clienteId || origemCentral.os !== selecionadaId)
    )
      return null;
    const resumo = origemCentral
      ? !resumoCentral.isFetching && !resumoCentral.isError && resumoCentral.data
        ? resumoParaOrdem(resumoCentral.data)
        : null
      : (ordensCarregadas.find((ordem) => ordem.id === selecionadaId) ?? null);
    return resumo ? mesclarDetalhe(resumo, detalhe.data) : null;
  }, [
    ordensCarregadas,
    selecionadaId,
    detalhe.data,
    origemCentral,
    filtros.clienteId,
    resumoCentral.data,
    resumoCentral.isFetching,
    resumoCentral.isError,
  ]);

  const kpis = queryKpis.data ?? OPERACAO_KPI_VAZIO;
  const demanda = queryDemanda.data ?? CONTAGEM_OPERACIONAL_VAZIA;
  const totalFiltrado = visao === "kanban" ? feedsKanban.total : (feed.data?.pages[0]?.total ?? 0);

  // E01-S118 AC-4: métricas operacionais acionáveis, sobre o conjunto filtrado visível.
  const metricasExtra = useMemo(() => calcularMetricasOperacao(ordensFiltradas), [ordensFiltradas]);

  function limparFiltros() {
    setFiltros({ ...FILTROS_ORDENS_VAZIO, status: "ativos" });
  }

  function onMudarClienteFiltro(clienteId: string) {
    setTriagemCampo(null);
    setFiltros((atuais) => ({ ...atuais, clienteId }));
    setSelecionados(new Set());
    setSelecionadaId(null);
    setOrigemCentral(null);
  }

  function onMudarVisao(proxima: Visao) {
    setTriagemCampo(null);
    setVisao(proxima);
    setSelecionados(new Set());
  }

  const onIntervaloCalendario = useCallback((inicio: string, fim: string) => {
    setIntervaloAgenda((atual) =>
      atual.inicio === inicio && atual.fim === fim ? atual : { inicio, fim },
    );
  }, []);

  // E01-S118 AC-6: clicar num card (Kanban/Timeline/Calendário) seleciona e abre o modal de detalhe.
  function abrirDetalheCard(id: string) {
    setOrigemCentral(null);
    setSelecionadaId(id);
    setModalDetalheSeq((seq) => seq + 1);
  }

  function onToggleSelecionado(id: string) {
    // E01-S118 T7: card sintético de Chamado aberto não entra em seleção em lote (não é OS real).
    if (ehCardChamadoAberto(id)) return;
    setSelecionados((atual) => {
      const proximo = new Set(atual);
      if (proximo.has(id)) {
        proximo.delete(id);
      } else {
        proximo.add(id);
      }
      return proximo;
    });
  }

  async function onAplicarStatusLote(status: StatusOrdemServico) {
    if (!user || !temEscrita || salvando || selecionados.size === 0) return;
    setSalvando(true);
    setErroAcao(null);
    try {
      const ids: string[] = [];
      const falhas: { id: string; erro: string | null }[] = [];
      for (const id of selecionados) {
        const ordem = ordensCarregadas.find((item) => item.id === id);
        const regra = ordem && transicaoManualOrdem(ordem, status);
        if (regra?.permitida) ids.push(id);
        else
          falhas.push({
            id,
            erro: regra?.motivo ?? "Atualize a lista e selecione a OS novamente.",
          });
      }
      if (ids.length > 0) {
        const resultado = await mutacaoStatus.mutateAsync({ ids, status });
        falhas.push(...resultado.filter((item) => !item.sucesso));
      }
      if (falhas.length > 0) {
        setSelecionados(new Set(falhas.map((f) => f.id)));
        setErroAcao(
          `${falhas.length} OS não atualizada(s): ${falhas
            .map((f) => {
              const numero = ordensCarregadas.find((os) => os.id === f.id)?.numero;
              const motivo = mensagemFalhaStatusLote(f.erro);
              return numero ? `${numeroOsParaExibicao(numero)} (${motivo})` : motivo;
            })
            .join(", ")}`,
        );
      } else {
        setSelecionados(new Set());
      }
    } catch (error) {
      setErroAcao(error instanceof Error ? error.message : "Não foi possível aplicar em lote.");
    } finally {
      if (flagLigada("VITE_SSO_RESUMO_CHAMADOS_ENABLED") && chamadosParaResumo.length)
        await resumoChamados.refetch();
      setSalvando(false);
    }
  }

  async function onAlterarStatusDe(id: string, status: StatusOrdemServico) {
    if (!user || !temEscrita || salvando) return;
    const atual =
      ordensCarregadas.find((ordem) => ordem.id === id) ??
      (selecionada?.id === id ? selecionada : null);
    if (!atual || atual.status === status) return;
    const regra = transicaoManualOrdem(atual, status);
    if (!regra.permitida) {
      setErroAcao(regra.motivo);
      return;
    }
    if (ehCardChamadoAberto(id)) {
      if (status === "solicitacao") return;
      const chamadoId = id.replace("chamado-aberto:", "");
      setOrigemCentral(null);
      setSelecionadaId(id);
      setConversaoPendente({ chamadoId, statusDestino: status });
      return;
    }
    setSalvando(true);
    setErroAcao(null);
    try {
      const [resultado] = await mutacaoStatus.mutateAsync({ ids: [id], status });
      if (!resultado?.sucesso) throw new Error(mensagemFalhaStatusLote(resultado?.erro ?? null));
      // E01-S125: status persiste primeiro; criação Auvo nunca é efeito colateral. Só a
      // transição individual abre a confirmação (lote fica manual, por OS, no detalhe).
      if (origemCentral?.os === id) await resumoCentral.refetch();
      if (status === "planejamento" && atual && atual.auvoTaskId == null) setAberturaAuvoOsId(id);
    } catch (error) {
      setErroAcao(error instanceof Error ? error.message : "Não foi possível alterar status.");
    } finally {
      if (flagLigada("VITE_SSO_RESUMO_CHAMADOS_ENABLED") && chamadosParaResumo.length)
        await resumoChamados.refetch();
      setSalvando(false);
    }
  }

  function onAlterarStatus(status: StatusOrdemServico) {
    if (!selecionada) return;
    return onAlterarStatusDe(selecionada.id, status);
  }

  if (!temLeitura) {
    return (
      <div className="p-12 text-center">
        <h2 className="text-lg font-semibold text-ink-2">Acesso restrito</h2>
        <p className="text-body text-ink-3 mt-1">
          Você não tem permissão de leitura no módulo PCM.
        </p>
      </div>
    );
  }

  if (feedErro && ordensCarregadas.length === 0) {
    return (
      <div className="p-12 text-center">
        <h2 className="text-lg font-semibold text-ink-2">Algo deu errado</h2>
        <p className="text-body text-ink-3 mt-1">
          {erroFeed instanceof Error ? erroFeed.message : "Não foi possível carregar chamados."}
        </p>
        <Button variant="ghost" onClick={carregar} className="mt-4">
          Tentar novamente
        </Button>
      </div>
    );
  }

  return (
    <div className="flex flex-col gap-4">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div>
          <h1 className="text-heading font-semibold text-ink">Operação</h1>
          <AjudaPcm assunto="inicio" rotulo="Manual de Chamados e OS" />
          <p className="text-body text-ink-3">
            Chamados e OS — do intake à execução (mesmo item, em fases), com sync Auvo
          </p>
        </div>
        <div className="flex items-center gap-2">
          {recarregando && <span className="text-caption text-ink-3">Atualizando…</span>}
          <Button
            variant="secondary"
            size="sm"
            icon={<RefreshCw className="h-4 w-4" />}
            onClick={carregar}
            disabled={recarregando}
          >
            Atualizar
          </Button>
          {temEscrita && (
            <>
              {/* E01-S118 AC-2: "Novo Chamado" é o intake primário — a OS é a evolução dele. */}
              <Button
                variant="primary"
                size="sm"
                icon={<Headset className="h-4 w-4" />}
                onClick={async () => {
                  if (!dadosOs) await queryCatalogos.refetch();
                  setNovoChamadoAberto(true);
                }}
              >
                Novo Chamado
              </Button>
              <Button
                variant="secondary"
                size="sm"
                icon={<ClipboardList className="h-4 w-4" />}
                onClick={onNovaOs}
              >
                Nova OS
              </Button>
            </>
          )}
        </div>
      </div>

      {erroAcao && (
        <div
          role="alert"
          className="rounded-md border border-danger-line bg-danger-soft px-4 py-2 text-body text-danger"
        >
          {erroAcao}
        </div>
      )}
      {reciboBacklog &&
        reciboBacklog.userId === user?.id &&
        (filtros.clienteId === "todos" || filtros.clienteId === reciboBacklog.clienteId) && (
          <output className="rounded-md border border-line bg-card px-4 py-2 text-body text-ink">
            {reciboBacklog.mensagem} Consulte a devolução no histórico do Item de Backlog.
          </output>
        )}
      {feedErro && ordensCarregadas.length > 0 && (
        <div className="flex items-center justify-between rounded-md border border-warning bg-warning-soft px-4 py-2 text-body text-warning">
          <span>Não foi possível atualizar. Os dados anteriores foram preservados.</span>
          <Button variant="ghost" size="sm" onClick={carregar}>
            Tentar novamente
          </Button>
        </div>
      )}

      {kpis && (
        <div className="grid grid-cols-2 gap-2.5 md:grid-cols-3 lg:grid-cols-6">
          {[
            ["Total", kpis.total],
            ["Demanda em aberto", demanda.demandaEmAberto],
            ["Planejamento", kpis.emPlanejamento],
            ["Execução", kpis.emExecucao],
            ["Finalizadas", kpis.finalizadas],
            ["Críticas", kpis.criticas],
          ].map(([label, valor]) => (
            <div key={label} className="rounded-lg border border-line bg-card px-3 py-2">
              <p className="text-micro font-semibold uppercase tracking-wider text-ink-3">
                {label}
              </p>
              <p className="mt-0.5 text-title font-bold leading-none text-ink">{valor}</p>
            </div>
          ))}
          {/* E01-S204 (D4): as três parcelas que somam a Demanda em aberto, escritas na tela. */}
          <p
            className="col-span-full text-caption text-ink-3"
            data-testid="parcelas-demanda-em-aberto"
          >
            Demanda em aberto = {demanda.osAbertas} OS abertas + {demanda.preChamados} pré-chamados
            + {demanda.chamadosAbertos} chamados sem OS
          </p>
        </div>
      )}

      {/* E01-S118 AC-4: métricas operacionais acionáveis (gargalos), abaixo dos KPIs de status. */}
      <div className="flex flex-wrap gap-2">
        {[
          ["Backlog", demanda.backlog, "text-info"],
          ["Sem técnico", metricasExtra.semTecnico, "text-warning"],
          ["Sync Auvo c/ erro", metricasExtra.syncAuvoErro, "text-danger"],
        ].map(([label, valor, cor]) => (
          <span
            key={label as string}
            className="inline-flex items-center gap-1.5 rounded-full border border-line bg-card px-3 py-1 text-caption font-semibold text-ink-2"
          >
            {label}
            <span className={`font-bold tabular-nums ${cor}`}>{valor}</span>
          </span>
        ))}
      </div>

      <div className="flex items-center gap-1 border-b border-line-soft">
        {VISOES.map(({ value, label, Icone }) => (
          <button
            key={value}
            type="button"
            onClick={() => onMudarVisao(value)}
            className={`inline-flex items-center gap-1.5 border-b-2 px-2.5 py-1.5 text-caption font-semibold ${
              visao === value
                ? "border-orange text-ink"
                : "border-transparent text-ink-3 hover:text-ink-2"
            }`}
          >
            <Icone className="h-4 w-4" />
            {label}
          </button>
        ))}
      </div>

      {/* E01-S118 AC-3: aba Backlog reusa a página priorizada por GUT; as demais abas seguem o
          fluxo de filtros/visões da OS. */}
      {/* E00-S29 — cabeçalho, filtros e abas acima ficam SEMPRE montados. Só esta região
          troca, e a troca passa pelo anti-flash: requisição rápida não chega a mostrar
          esqueleto, e esqueleto exibido fica no mínimo 400ms. */}
      {mostrarEsqueleto ? (
        <SkeletonOperacao />
      ) : (
        <div className="anim-conteudo flex flex-col gap-4">
          {visao === "backlog" ? (
            <BacklogGutPage
              clienteControladoId={clienteSelecionadoId ?? "todos"}
              clientesControlados={dadosOs?.clientes}
              carregandoControlado={
                feed.isPending || feed.isPlaceholderData || filtros.busca !== buscaDebounced
              }
              filtrosControlados={{
                busca: filtros.busca,
                categoria: filtros.categoria,
                prioridade: prioridadeBacklog,
              }}
              onAlterarFiltros={(novos) => {
                setFiltros((atuais) => ({
                  ...atuais,
                  busca: novos.busca,
                  categoria: novos.categoria,
                }));
                setPrioridadeBacklog(novos.prioridade);
              }}
              onAlterarCliente={onMudarClienteFiltro}
              ordensControladas={feed.isPlaceholderData ? [] : ordensCarregadas}
              totalControlado={feed.isPlaceholderData ? undefined : totalFiltrado}
              onPlanejarControlado={(ordem) => onAlterarStatusDe(ordem.id, "planejamento")}
              onAtualizarControlado={carregar}
            />
          ) : (
            <>
              <div className="grid grid-cols-1 gap-2 rounded-xl border border-line bg-card p-3 md:grid-cols-6">
                <input
                  className="input md:col-span-2"
                  placeholder="Buscar por número, cliente ou título"
                  value={filtros.busca}
                  onChange={(event) => setFiltros((f) => ({ ...f, busca: event.target.value }))}
                />
                <select
                  className="input"
                  value={filtros.status}
                  onChange={(event) => setFiltros((f) => ({ ...f, status: event.target.value }))}
                >
                  <option value="ativos">Ativos</option>
                  <option value="todas">Todos os status</option>
                  {STATUS_OS.map((status) => (
                    <option key={status.value} value={status.value}>
                      {status.label}
                    </option>
                  ))}
                </select>
                <select
                  className="input"
                  value={filtros.tecnicoFuncionarioId}
                  onChange={(event) =>
                    setFiltros((f) => ({ ...f, tecnicoFuncionarioId: event.target.value }))
                  }
                >
                  <option value="todos">Todos os técnicos</option>
                  {tecnicosDisponiveis.map((tecnico) => (
                    <option key={tecnico.id} value={tecnico.id}>
                      {tecnico.nome}
                    </option>
                  ))}
                </select>
                {/* E01-S118 AC-5: filtro por Cliente. */}
                <select
                  className="input"
                  aria-label="Filtrar por cliente"
                  value={filtros.clienteId}
                  onFocus={() => {
                    if (!dadosOs) queryCatalogos.refetch();
                  }}
                  onChange={(event) => onMudarClienteFiltro(event.target.value)}
                >
                  <option value="todos">Todos os clientes</option>
                  {(dadosOs?.clientes ?? []).map((cliente) => (
                    <option key={cliente.id} value={cliente.id}>
                      {cliente.nome}
                    </option>
                  ))}
                </select>
                <select
                  className="input"
                  value={filtros.categoria}
                  onChange={(event) => setFiltros((f) => ({ ...f, categoria: event.target.value }))}
                >
                  <option value="todas">Todas as categorias</option>
                  {CATEGORIAS_OS.map((categoria) => (
                    <option key={categoria.value} value={categoria.value}>
                      {categoria.label}
                    </option>
                  ))}
                </select>
                <div className="flex items-center gap-1.5">
                  <input
                    type="date"
                    className="input"
                    value={filtros.dataInicio ?? ""}
                    onChange={(event) =>
                      setFiltros((f) => ({ ...f, dataInicio: event.target.value || null }))
                    }
                    aria-label="Data inicial"
                  />
                  <input
                    type="date"
                    className="input"
                    value={filtros.dataFim ?? ""}
                    onChange={(event) =>
                      setFiltros((f) => ({ ...f, dataFim: event.target.value || null }))
                    }
                    aria-label="Data final"
                  />
                </div>
                <button
                  type="button"
                  onClick={limparFiltros}
                  className="md:col-span-6 justify-self-start text-caption font-semibold text-ink-3 hover:text-orange"
                >
                  Limpar filtros
                </button>
              </div>

              {user && filtros.clienteId !== "todos" && (
                <CentralMateriaisGlobal
                  usuario={user.id}
                  cliente={filtros.clienteId}
                  onAbrirOs={(os) => {
                    setOrigemCentral({ cliente: filtros.clienteId, os });
                    setSelecionadaId(os);
                    setVisao("lista");
                  }}
                />
              )}

              {temEscrita && selecionados.size > 0 && (visao === "lista" || visao === "kanban") && (
                <div className="flex flex-wrap items-center gap-3 rounded-xl border border-orange bg-orange-soft px-4 py-3">
                  <p className="text-body font-semibold text-warning">
                    {selecionados.size} selecionada{selecionados.size > 1 ? "s" : ""}
                  </p>
                  <select
                    className="input h-8 w-auto text-caption"
                    aria-label="Aplicar status às OS selecionadas"
                    disabled={salvando}
                    value=""
                    onChange={(event) => {
                      if (event.target.value)
                        onAplicarStatusLote(event.target.value as StatusOrdemServico);
                    }}
                  >
                    <option value="">Aplicar status a todas…</option>
                    {STATUS_OS.map((status) => (
                      <option key={status.value} value={status.value}>
                        {status.label}
                      </option>
                    ))}
                  </select>
                  <button
                    type="button"
                    onClick={() => setSelecionados(new Set())}
                    className="text-caption font-semibold text-warning hover:underline"
                  >
                    Limpar seleção
                  </button>
                </div>
              )}

              {visao !== "lista" && (
                <div className="bg-card rounded-xl border border-line p-4">
                  {visao === "kanban" &&
                    user &&
                    filtros.clienteId !== "todos" &&
                    flagLigada("VITE_SSO_QUADRO_CHAMADOS_ENABLED") && (
                      <QuadroGerencial
                        key={`${user.id}:${filtros.clienteId}`}
                        usuario={user.id}
                        cliente={filtros.clienteId}
                        onAbrirOs={(id) => {
                          setOrigemCentral({ cliente: filtros.clienteId, os: id });
                          setSelecionadaId(id);
                          setVisao("lista");
                        }}
                      />
                    )}
                  {visao === "kanban" &&
                    user &&
                    filtros.clienteId !== "todos" &&
                    flagLigada("VITE_SSO_KANBAN_BACKLOG_ESCOPO_ENABLED") && (
                      <PainelLateralBacklog
                        key={`${user.id}:${filtros.clienteId}`}
                        userId={user.id}
                        clienteId={filtros.clienteId}
                      />
                    )}
                  {visao === "kanban" &&
                    user &&
                    filtros.clienteId === "todos" &&
                    flagLigada("VITE_SSO_KANBAN_BACKLOG_ESCOPO_ENABLED") && (
                      <p>Selecione um Cliente para consultar seu backlog de escopo.</p>
                    )}
                  {visao === "kanban" && (
                    <OsKanbanView
                      ordens={ordensFiltradas}
                      temEscrita={temEscrita}
                      salvando={salvando}
                      onAlterarStatus={(id, status) => onAlterarStatusDe(id, status)}
                      onSelecionar={abrirDetalheCard}
                      onTriarCampo={(item) => {
                        if (user && clienteSelecionadoId) {
                          setTriagemCampo({
                            item,
                            clienteId: clienteSelecionadoId,
                            userId: user.id,
                          });
                        }
                      }}
                      selecionados={selecionados}
                      onToggleSelecionado={onToggleSelecionado}
                      colunas={colunasKanban}
                      onMoverColuna={onMoverColunaKanban}
                      onAlternarVisibilidadeColuna={onAlternarVisibilidadeColunaKanban}
                      preventivas={preventivasFiltradas}
                      camposAConciliar={
                        campoAConciliar.isFetching || campoAConciliar.isError
                          ? undefined
                          : campoAConciliar.data
                      }
                      avisoCampoAConciliar={avisoCampoAConciliar}
                      resumosChamados={
                        !salvando &&
                        !feedBuscando &&
                        !resumoChamados.isFetching &&
                        !resumoChamados.isError
                          ? resumoChamados.data
                          : undefined
                      }
                    />
                  )}
                  {visao === "timeline" && (
                    <OsTimelineView ordens={ordensFiltradas} onSelecionar={abrirDetalheCard} />
                  )}
                  {visao === "calendario" && (
                    <OsCalendarioView
                      ordens={ordensFiltradas}
                      onSelecionar={abrirDetalheCard}
                      onIntervaloChange={onIntervaloCalendario}
                    />
                  )}
                </div>
              )}

              {visao !== "lista" && selecionada && (
                <section className="min-w-0 rounded-xl border border-line bg-card">
                  <DetalheOs
                    key={selecionada.id}
                    selecionada={selecionada}
                    clienteId={filtros.clienteId !== "todos" ? filtros.clienteId : null}
                    temEscrita={temEscrita}
                    salvando={salvando}
                    onAlterarStatus={onAlterarStatus}
                    onEditar={() => setEditando(true)}
                    dadosOs={dadosOs}
                    onRecarregar={carregar}
                    onAbrirOsVinculada={(cliente, os) => {
                      setFiltros((atual) => ({ ...atual, clienteId: cliente }));
                      setOrigemCentral({ cliente, os });
                      setSelecionadaId(os);
                      setVisao("lista");
                    }}
                    onAbrirAuvo={(osId) => setAberturaAuvoOsId(osId ?? selecionada.id)}
                    painelOrcamento={painelOrcamentoOs?.(selecionada.id)}
                    aberturaModalSeq={modalDetalheSeq}
                    destinoConversao={
                      selecionada.chamadoId === conversaoPendente?.chamadoId
                        ? conversaoPendente.statusDestino
                        : null
                    }
                    onConversaoFinalizada={() => setConversaoPendente(null)}
                    onDevolvidaBacklog={setReciboBacklog}
                  />
                </section>
              )}

              {visao === "lista" && (
                <div className="grid grid-cols-1 gap-3 xl:grid-cols-[360px_1fr]">
                  <section className="bg-card rounded-xl border border-line overflow-hidden max-h-[calc(100vh-220px)] overflow-y-auto">
                    <div className="flex items-center justify-between border-b border-line-soft bg-paper px-4 py-2.5">
                      <div>
                        <h3 className="text-caption font-semibold text-ink">Fila de ordens</h3>
                        <p className="text-micro text-ink-3">Selecione uma OS para ver o resumo</p>
                      </div>
                      <div className="flex items-center gap-2">
                        <label className="flex items-center gap-1.5 text-micro font-semibold text-ink-2">
                          <input
                            type="checkbox"
                            checked={ordenarPorHub}
                            onChange={(e) => setOrdenarPorHub(e.target.checked)}
                            className="h-3.5 w-3.5 accent-orange"
                          />
                          Ordenar por Hub
                        </label>
                        <span className="rounded-full border border-line bg-card px-2 py-0.5 text-micro font-semibold tabular-nums text-ink-2">
                          {ordensFiltradas.length} de {totalFiltrado}
                        </span>
                      </div>
                    </div>
                    {ordensFiltradas.length === 0 ? (
                      // E00-S17 AC-6 — "nunca houve" e "filtro zerou" não podem parecer a mesma tela.
                      <div className="flex flex-col items-center gap-2 px-5 py-8 text-center text-body text-ink-3">
                        {temFiltros || ordensCarregadas.length > 0 ? (
                          <>
                            Nenhuma OS para estes filtros.
                            <Button variant="secondary" size="sm" onClick={limparFiltros}>
                              Limpar filtros
                            </Button>
                          </>
                        ) : (
                          "Nenhuma OS cadastrada ainda."
                        )}
                      </div>
                    ) : (
                      <div className="overflow-x-auto">
                        <table className="w-full text-caption">
                          <thead className="sticky top-0 bg-paper text-micro text-ink-3">
                            <tr className="border-b border-line-soft">
                              {temEscrita && <th className="w-8 px-2 py-2" />}
                              <th className="px-2 py-2 text-left font-semibold">Nº</th>
                              <th className="px-2 py-2 text-left font-semibold">OS</th>
                              <th className="px-2 py-2 text-left font-semibold">Status</th>
                              <th className="px-2 py-2 text-left font-semibold">Prioridade</th>
                            </tr>
                          </thead>
                          <tbody className="divide-y divide-line-soft">
                            {ordensFiltradas.map((ordem) => (
                              // biome-ignore lint/a11y/useKeyWithClickEvents: mesmo padrão de linha clicável do BacklogGutPage — checkbox interno já é acessível via teclado.
                              <tr
                                key={ordem.id}
                                onClick={() => {
                                  setOrigemCentral(null);
                                  setSelecionadaId(ordem.id);
                                }}
                                aria-selected={ordem.id === selecionadaId}
                                className={`cursor-pointer border-l-2 ${
                                  ordem.id === selecionadaId
                                    ? "border-orange bg-line-soft"
                                    : "border-transparent hover:bg-line-soft"
                                }`}
                              >
                                {temEscrita && (
                                  // biome-ignore lint/a11y/useKeyWithClickEvents: só existe pra impedir o clique no checkbox de também disparar a seleção da linha (checkbox já tem seu próprio onChange).
                                  <td className="px-2 py-2" onClick={(e) => e.stopPropagation()}>
                                    <input
                                      type="checkbox"
                                      checked={selecionados.has(ordem.id)}
                                      onChange={() => onToggleSelecionado(ordem.id)}
                                      aria-label={`Selecionar ${ordem.numero}`}
                                      className="h-4 w-4 accent-orange"
                                    />
                                  </td>
                                )}
                                <td className="px-2 py-2 whitespace-nowrap font-brand tabular-nums text-ink-3">
                                  {rotuloNumeroOrdem(ordem)}
                                </td>
                                <td className="px-2 py-2">
                                  <Tooltip content={resumoTooltipOrdem(ordem)}>
                                    <div className="min-w-[180px]">
                                      <p className="truncate font-semibold text-ink">
                                        {ordem.titulo}
                                      </p>
                                      <p className="mt-0.5 truncate text-micro text-ink-3">
                                        {ordem.clienteNome} · {ordem.categoria} ·{" "}
                                        {ordem.tecnicoNome ?? "sem técnico"}
                                      </p>
                                      {ordem.tipoOs && (
                                        <div className="mt-1">
                                          <BadgeHubOs
                                            tipoOs={ordem.tipoOs}
                                            dataAgendada={ordem.dataAgendada}
                                          />
                                        </div>
                                      )}
                                    </div>
                                  </Tooltip>
                                </td>
                                <td className="px-2 py-2 whitespace-nowrap">
                                  <span
                                    className={`rounded-full px-2 py-0.5 text-micro font-semibold ${statusOsColor(ordem.status)}`}
                                  >
                                    {rotuloStatusOs(ordem.status)}
                                  </span>
                                </td>
                                <td className="px-2 py-2 whitespace-nowrap">
                                  <span
                                    className={`rounded-full px-2 py-0.5 text-micro font-semibold ${prioridadeColor(ordem.prioridade)}`}
                                  >
                                    {PRIORIDADE_LABEL[ordem.prioridade] ?? ordem.prioridade}
                                  </span>
                                </td>
                              </tr>
                            ))}
                          </tbody>
                        </table>
                      </div>
                    )}
                  </section>

                  <section className="min-w-0 max-h-[calc(100vh-220px)] overflow-y-auto rounded-xl border border-line bg-card">
                    {selecionada ? (
                      <DetalheOs
                        key={selecionada.id}
                        selecionada={selecionada}
                        clienteId={filtros.clienteId !== "todos" ? filtros.clienteId : null}
                        temEscrita={temEscrita}
                        salvando={salvando}
                        onAlterarStatus={onAlterarStatus}
                        onEditar={() => setEditando(true)}
                        dadosOs={dadosOs}
                        onRecarregar={async () => {
                          await carregar();
                          if (origemCentral) await resumoCentral.refetch();
                        }}
                        onAbrirOsVinculada={(cliente, os) => {
                          setFiltros((atual) => ({ ...atual, clienteId: cliente }));
                          setOrigemCentral({ cliente, os });
                          setSelecionadaId(os);
                          setVisao("lista");
                        }}
                        onAbrirAuvo={(osId) => setAberturaAuvoOsId(osId ?? selecionada.id)}
                        painelOrcamento={painelOrcamentoOs?.(selecionada.id)}
                        destinoConversao={
                          selecionada.chamadoId === conversaoPendente?.chamadoId
                            ? conversaoPendente.statusDestino
                            : null
                        }
                        onConversaoFinalizada={() => setConversaoPendente(null)}
                        onDevolvidaBacklog={setReciboBacklog}
                      />
                    ) : (
                      <div className="p-8 text-body text-ink-3">
                        {origemCentral && resumoCentral.isFetching
                          ? "Carregando OS…"
                          : origemCentral && (resumoCentral.isError || resumoCentral.data === null)
                            ? "OS indisponível neste Cliente."
                            : "Selecione uma OS."}
                      </div>
                    )}
                  </section>
                </div>
              )}
            </>
          )}
        </div>
      )}
      {temProximaPagina && (
        <button
          type="button"
          onClick={() => (visao === "kanban" ? feedsKanban.fetchNextPage() : feed.fetchNextPage())}
          disabled={buscandoProximaPagina}
          className="btn-secondary self-center"
        >
          {buscandoProximaPagina ? "Carregando…" : "Carregar mais"}
        </button>
      )}

      {editando && selecionada && (
        <NovaOrdemServicoModal
          aberto={editando}
          ordem={selecionada}
          onFechar={() => setEditando(false)}
          onEditada={() => {
            setEditando(false);
            carregar();
            if (origemCentral) void resumoCentral.refetch();
          }}
        />
      )}

      {novoChamadoAberto && (
        <NovoChamadoModal
          clientes={dadosOs?.clientes ?? []}
          onCancel={() => setNovoChamadoAberto(false)}
          onSalvar={salvarNovoChamado}
        />
      )}
      {aberturaAuvoOsId && (
        <AbrirOsAuvoModal
          osId={aberturaAuvoOsId}
          onFechar={() => setAberturaAuvoOsId(null)}
          onAberta={carregar}
        />
      )}
      {triagemCampo &&
        visao === "kanban" &&
        temLeitura &&
        user?.id === triagemCampo.userId &&
        clienteSelecionadoId === triagemCampo.clienteId && (
          <Modal
            open
            onOpenChange={(aberto) => {
              if (!aberto) setTriagemCampo(null);
            }}
            titulo="Triagem de Campo a conciliar"
            descricao={rotuloMotivoCampo(triagemCampo.item.motivo)}
            tamanho="lg"
          >
            <div className="space-y-4">
              <div className="space-y-1 rounded-md border border-line bg-paper p-3">
                <p className="text-body font-semibold text-ink">{triagemCampo.item.titulo}</p>
                <p className="text-caption text-ink-2">
                  {triagemCampo.item.osNumero} · {triagemCampo.item.chamadoNumero}
                  {triagemCampo.item.taskId !== null &&
                    ` · Tarefa Auvo ${triagemCampo.item.taskId}`}
                </p>
              </div>
              <TriagemCampoAConciliar
                userId={triagemCampo.userId}
                clienteId={triagemCampo.clienteId}
                osId={triagemCampo.item.osId}
                chamadoId={triagemCampo.item.chamadoId}
                onConcluida={() => {
                  void queryClient.invalidateQueries({
                    queryKey: operacaoQueryKeys.campoAConciliar(triagemCampo.clienteId),
                  });
                  void queryClient.invalidateQueries({
                    queryKey: operacaoQueryKeys.detalhe(triagemCampo.item.osId),
                  });
                  void queryClient.invalidateQueries({
                    queryKey: operacaoQueryKeys.feeds(),
                    refetchType: "none",
                  });
                  void carregar();
                }}
              />
            </div>
          </Modal>
        )}
    </div>
  );
}

// E00-S29 — este esqueleto cobre SÓ a região da lista/quadro. O cabeçalho, os cartões de KPI, os
// filtros e as abas agora ficam montados o tempo todo, então desenhar um fantasma deles aqui
// mostraria a tela duas vezes: a real por cima e a falsa por baixo.
function SkeletonOperacao() {
  return (
    <div
      className="grid grid-cols-1 gap-3 xl:grid-cols-[360px_1fr]"
      aria-label="Carregando chamados"
    >
      <div className="h-[480px] animate-pulse rounded-xl bg-line-soft" />
      <div className="h-[480px] animate-pulse rounded-xl bg-line-soft" />
    </div>
  );
}

/** E01-S07: badge do tipo do Hub + prioridade calculada; sinaliza P1 atrasada (risco legal PMOC). */
function BadgeHubOs({
  tipoOs,
  dataAgendada,
}: {
  tipoOs: NonNullable<OrdemServicoOperacional["tipoOs"]>;
  dataAgendada: string | null;
}) {
  const prioridade = calcularPrioridadeHub(tipoOs, dataAgendada);
  const atrasada =
    tipoOs === "P1" && dataAgendada != null && new Date(dataAgendada).getTime() < Date.now();
  return (
    <span
      className={`rounded-full px-2 py-0.5 text-micro font-semibold ${
        atrasada ? "bg-danger-line text-danger" : "bg-info-soft text-navy"
      }`}
      title={TIPO_OS_HUB_LABEL[tipoOs]}
    >
      {tipoOs} · P{prioridade}
      {atrasada && " · atrasada"}
    </span>
  );
}

function Info({ label, value }: { label: string; value: ReactNode }) {
  return (
    <div className="rounded-lg border border-line bg-paper px-2.5 py-2">
      <p className="text-micro font-semibold uppercase tracking-wider text-ink-3">{label}</p>
      <p className="mt-0.5 text-caption font-medium text-ink">{value}</p>
    </div>
  );
}

function DetalheOs({
  selecionada,
  clienteId = null,
  temEscrita,
  salvando,
  onAlterarStatus,
  onEditar,
  dadosOs,
  onRecarregar,
  onAbrirOsVinculada,
  onAbrirAuvo,
  aberturaModalSeq = 0,
  destinoConversao = null,
  onConversaoFinalizada,
  onDevolvidaBacklog,
  painelOrcamento,
}: {
  selecionada: OrdemServicoOperacional;
  /** E01-S192 AC-9: só presente quando um Cliente específico está filtrado (não "todos") — a
   * mesma condição que já gate outros painéis contextuais nesta tela. */
  clienteId?: string | null;
  temEscrita: boolean;
  salvando: boolean;
  onAlterarStatus: (status: StatusOrdemServico) => void;
  onEditar: () => void;
  /** E01-S118 T7: clientes/tipos/técnicos pro "Gerar OS" do Chamado vinculado. */
  dadosOs: DadosAberturaOs | null;
  /** E01-S118 T7: refetch do board após uma ação do Chamado (gerar OS, cancelar). */
  onRecarregar: () => void;
  onAbrirOsVinculada: (clienteId: string, osId: string) => void;
  onAbrirAuvo: (osId?: string) => void;
  /** E01-S118 AC-6: clicar num card do Kanban/Timeline/Calendário abre este modal direto. O pai
   * incrementa `aberturaModalSeq` a cada clique (mesmo card duas vezes seguidas ainda reabre). */
  aberturaModalSeq?: number;
  destinoConversao?: Exclude<StatusOrdemServico, "solicitacao"> | null;
  onConversaoFinalizada?: () => void;
  onDevolvidaBacklog: (recibo: { userId: string; clienteId: string; mensagem: string }) => void;
  painelOrcamento?: ReactNode;
}) {
  // E01-S75 AC-2: "Expandir" abre a mesma info + abas ricas do Auvo (questionários/fotos) num
  // modal grande — o painel inline continua compacto (master-detail), o modal é onde dá pra ler
  // com folga. Fecha por Esc, clique fora, ou no X.
  const [expandido, setExpandido] = useState(false);
  const [recusaStatus, setRecusaStatus] = useState("");

  // E01-S118 AC-6: abre o modal quando o pai sinaliza um clique de card (seq > 0).
  useEffect(() => {
    if (aberturaModalSeq > 0) setExpandido(true);
  }, [aberturaModalSeq]);

  useEffect(() => {
    if (!expandido) return;
    function onKeyDown(event: KeyboardEvent) {
      if (event.key === "Escape") setExpandido(false);
    }
    window.addEventListener("keydown", onKeyDown);
    return () => window.removeEventListener("keydown", onKeyDown);
  }, [expandido]);

  // E01-S118 T7: card sintético de Chamado ainda sem OS — não faz sentido mostrar
  // status/GUT/Auvo/técnico (nada disso existe ainda); só o painel do Chamado (abaixo) importa.
  const ehChamadoSemOs = ehCardChamadoAberto(selecionada.id);
  const { user: usuarioDetalhe } = useAuth();
  const clienteDoChamado = selecionada.clienteId;
  // E01-S193 S4a: adiamento sem nova data — só OS em Planejamento, com Chamado e sem tarefa Auvo.
  const podeDevolverDemanda =
    !ehChamadoSemOs &&
    temEscrita &&
    flagLigada("VITE_SSO_DEVOLVER_OS_DEMANDA_ENABLED") &&
    selecionada.status === "planejamento" &&
    selecionada.chamadoId !== null &&
    selecionada.auvoTaskId === null &&
    Boolean(selecionada.clienteId) &&
    Boolean(usuarioDetalhe);
  // E01-S193 S4b (T6): o card do Chamado em Demanda devolve o escopo ao Backlog.
  const podeDevolverBacklog =
    ehChamadoSemOs &&
    temEscrita &&
    flagLigada("VITE_SSO_DEVOLVER_DEMANDA_BACKLOG_ENABLED") &&
    selecionada.status === "demanda" &&
    selecionada.chamadoId !== null &&
    Boolean(selecionada.clienteId) &&
    Boolean(usuarioDetalhe);

  // E01-S192 AC-9: link de volta pro Plano (legado) que originou esta OS preventiva — lazy, só
  // dispara quando o card tem `ocorrenciaPreventivaId` e um Cliente específico está filtrado.
  const planoOrigem = useQuery({
    queryKey: operacaoQueryKeys.planoOrigemOs(
      clienteId ?? "",
      selecionada.ocorrenciaPreventivaId ?? "",
    ),
    queryFn: ({ signal }) =>
      resolverPlanoOrigemOs(
        clienteId as string,
        selecionada.ocorrenciaPreventivaId as string,
        signal,
      ),
    enabled: Boolean(clienteId && selecionada.ocorrenciaPreventivaId),
  });

  const corpo = (
    <>
      {podeDevolverDemanda && usuarioDetalhe && selecionada.clienteId && (
        <DevolverOsDemanda
          key={`${usuarioDetalhe.id}:${selecionada.id}`}
          userId={usuarioDetalhe.id}
          clienteId={selecionada.clienteId}
          osId={selecionada.id}
        />
      )}
      {podeDevolverBacklog && usuarioDetalhe && clienteDoChamado && selecionada.chamadoId && (
        <DevolverDemandaBacklog
          key={`${usuarioDetalhe.id}:${selecionada.chamadoId}`}
          userId={usuarioDetalhe.id}
          clienteId={clienteDoChamado}
          chamadoId={selecionada.chamadoId}
          onDevolvida={(mensagem) =>
            onDevolvidaBacklog({
              userId: usuarioDetalhe.id,
              clienteId: clienteDoChamado,
              mensagem,
            })
          }
        />
      )}
      {!ehChamadoSemOs && (
        <>
          <div className="grid grid-cols-2 gap-2 text-body">
            <Info label="Status" value={rotuloStatusOs(selecionada.status)} />
            <Info
              label="Prioridade"
              value={PRIORIDADE_LABEL[selecionada.prioridade] ?? selecionada.prioridade}
            />
            <Info label="Categoria" value={selecionada.categoria} />
            <Info label="Origem" value={rotuloOrigemOs(selecionada.origem)} />
            <Info label="Solicitante" value={selecionada.solicitante ?? "—"} />
            <Info label="Local" value={selecionada.localDescricao ?? "—"} />
            <Info label="Score GUT" value={String(selecionada.scorePcm)} />
            <Info
              label="Fatores"
              value={`${selecionada.gravidade ?? 1} · ${selecionada.urgencia ?? 1} · ${
                selecionada.tendencia ?? 1
              }`}
            />
            <Info
              label="Auvo"
              value={
                auvoTaskDeepLink(selecionada.auvoTaskId) ? (
                  <a
                    href={auvoTaskDeepLink(selecionada.auvoTaskId) ?? undefined}
                    target="_blank"
                    rel="noreferrer"
                    className="font-semibold text-orange hover:underline"
                  >
                    Auvo #{selecionada.auvoTaskId}
                  </a>
                ) : (
                  "Sem OS no Auvo"
                )
              }
            />
            <Info
              label="Técnico"
              value={
                selecionada.tecnicoNome ??
                (typeof selecionada.detalhes?.tecnicoNomeAuvo === "string"
                  ? selecionada.detalhes.tecnicoNomeAuvo
                  : "Não atribuído")
              }
            />
            {selecionada.dataAgendada && (
              <Info
                label="Agendada"
                value={new Date(selecionada.dataAgendada).toLocaleString("pt-BR")}
              />
            )}
            {selecionada.ocorrenciaPreventivaId && (
              <Info
                label="Plano de origem"
                value={
                  !clienteId
                    ? "Selecione um Cliente pra ver o Plano"
                    : planoOrigem.isFetching
                      ? "Carregando…"
                      : planoOrigem.isError
                        ? "Não foi possível carregar"
                        : (planoOrigem.data ?? "Sem Plano correspondente (legado)")
                }
              />
            )}
            {selecionada.checkInAt && (
              <Info
                label="Check-in"
                value={new Date(selecionada.checkInAt).toLocaleString("pt-BR")}
              />
            )}
            {selecionada.checkOutAt && (
              <Info
                label="Check-out"
                value={new Date(selecionada.checkOutAt).toLocaleString("pt-BR")}
              />
            )}
          </div>

          {selecionada.fotoUrls.length > 0 && (
            <div>
              <p className="mb-1 text-xs font-semibold text-ink-3">
                Fotos ({selecionada.fotoUrls.length})
              </p>
              <div className="flex flex-wrap gap-2">
                {selecionada.fotoUrls.map((url) => (
                  <a key={url} href={url} target="_blank" rel="noreferrer">
                    <img
                      src={url}
                      alt=""
                      className="h-16 w-16 rounded-md border border-line object-cover"
                    />
                  </a>
                ))}
              </div>
            </div>
          )}

          {selecionada.auvoSyncError && (
            <div className="rounded-lg border border-danger-line bg-danger-soft px-3 py-2">
              <p className="text-micro font-semibold uppercase tracking-wider text-danger">
                Erro Auvo
              </p>
              <p className="mt-1 text-body text-danger">{selecionada.auvoSyncError}</p>
            </div>
          )}

          {temEscrita && selecionada.auvoTaskId == null && (
            <button
              type="button"
              onClick={() => onAbrirAuvo()}
              className="h-8 rounded-md bg-navy px-3 text-caption font-semibold text-white hover:bg-navy-deep"
            >
              Abrir OS Auvo
            </button>
          )}

          {selecionada.detalhes && Object.keys(selecionada.detalhes).length > 0 && (
            <DetalhesTarefaAuvo
              detalhes={selecionada.detalhes}
              checkInAt={selecionada.checkInAt}
              checkOutAt={selecionada.checkOutAt}
            />
          )}

          {temEscrita && (
            <div className="rounded-lg border border-line bg-paper p-2.5">
              <label
                htmlFor="status-os-operacional"
                className="text-caption font-semibold uppercase tracking-wider text-ink-3"
              >
                Alterar status
              </label>
              <div className="mt-2 flex gap-2">
                <select
                  id="status-os-operacional"
                  className="input flex-1"
                  value={selecionada.status}
                  disabled={salvando}
                  onChange={(event) => {
                    const destino = event.target.value as StatusOrdemServico;
                    const regra = transicaoManualOrdem(selecionada, destino);
                    setRecusaStatus(regra.motivo);
                    if (regra.permitida) onAlterarStatus(destino);
                  }}
                >
                  {STATUS_OS.map((status) => (
                    <option key={status.value} value={status.value}>
                      {status.label}
                    </option>
                  ))}
                </select>
              </div>
              {recusaStatus && (
                <p role="alert" className="mt-2 text-caption text-danger">
                  {recusaStatus}
                </p>
              )}
              <p className="mt-2 text-caption text-ink-3">
                Planejamento não abre task automaticamente. Confirme pelo botão Auvo.
              </p>
            </div>
          )}
        </>
      )}

      {/* E01-S118 T7: Chamado vinculado — histórico (WhatsApp/Zé), datas e ações. O histórico
          continua acessível mesmo depois do Chamado ter virado OS (carrega sempre por chamadoId). */}
      {selecionada.chamadoId && (
        <ChamadoPainel
          chamadoId={selecionada.chamadoId}
          dadosOs={dadosOs}
          temEscrita={temEscrita}
          onMutou={onRecarregar}
          onAbrirOsVinculada={onAbrirOsVinculada}
          onOsPlanejada={onAbrirAuvo}
          auvoTaskId={selecionada.auvoTaskId}
          destinoConversao={destinoConversao}
          onConversaoFinalizada={onConversaoFinalizada}
        />
      )}
    </>
  );

  return (
    <div className="wrap-anywhere">
      <div className="border-b border-line-soft px-4 py-3">
        <div className="flex items-start justify-between gap-2">
          <p className="text-micro font-semibold uppercase tracking-[0.14em] text-ink-3">
            {ehChamadoSemOs ? "Resumo do Chamado" : "Resumo da OS"}
          </p>
          <div className="flex items-center gap-3">
            <button
              type="button"
              onClick={() => setExpandido(true)}
              className="inline-flex items-center gap-1 text-caption font-semibold text-ink-2 hover:text-ink"
              aria-label="Expandir detalhe"
            >
              <Expand className="h-3.5 w-3.5" />
              Expandir
            </button>
            {/* E01-S118 T7: sem OS ainda, "Editar" (campos de OS) não se aplica — a edição do
                Chamado é pelas ações do ChamadoPainel (Gerar OS/Backlog/Cancelar/datas). */}
            {temEscrita && !ehChamadoSemOs && (
              <button
                type="button"
                onClick={onEditar}
                className="text-caption font-semibold text-orange hover:text-orange-deep"
              >
                Editar
              </button>
            )}
          </div>
        </div>
        <Tooltip content="Identificador da OS ou do Chamado. O vínculo com várias OS está em preparação; sem identificador CH, pode aparecer o ID do Auvo.">
          <p className="mt-1 inline-block text-caption font-brand tabular-nums text-ink-3">
            {rotuloNumeroOrdem(selecionada)}
          </p>
        </Tooltip>
        <h3 className="mt-1 text-heading font-semibold text-ink">{selecionada.titulo}</h3>
        <p className="mt-0.5 text-caption text-ink-3">{selecionada.clienteNome}</p>
        <p className="mt-2 whitespace-pre-wrap text-caption leading-relaxed text-ink-2">
          {selecionada.descricao?.trim() || "Sem descrição informada para esta OS."}
        </p>
      </div>

      <div className="space-y-3 p-4">
        {corpo}
        {!expandido && !ehChamadoSemOs && painelOrcamento}
      </div>

      {expandido && (
        <Modal
          open
          onOpenChange={(aberto) => {
            if (!aberto) setExpandido(false);
          }}
          titulo={<span className="wrap-anywhere">{selecionada.titulo}</span>}
          descricao={
            <span className="wrap-anywhere">
              <Tooltip content="Identificador da OS ou do Chamado. O vínculo com várias OS está em preparação; sem identificador CH, pode aparecer o ID do Auvo.">
                <span className="inline-block font-brand tabular-nums">
                  {rotuloNumeroOrdem(selecionada)}
                </span>
              </Tooltip>
              {" · "}
              {selecionada.clienteNome}
            </span>
          }
          tamanho="lg"
        >
          <div className="flex flex-col gap-3 wrap-anywhere">
            <p className="whitespace-pre-wrap text-body leading-relaxed text-ink-2">
              {selecionada.descricao?.trim() || "Sem descrição informada para esta OS."}
            </p>
            {corpo}
            {!ehChamadoSemOs && painelOrcamento}
          </div>
        </Modal>
      )}
    </div>
  );
}
