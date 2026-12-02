// pcm-auvo-tasks-import — reconciliação Auvo→PCM de Ordens de Serviço (E01-S34). Mesmo padrão de
// `pcm-auvo-customers-import` (E01-S13): pagina as tarefas do Auvo numa janela ROLANTE de data
// (-21d/+60d — E01-S68, ver comentário na janela mais abaixo) e cria a OS local para as que não
// têm `auvo_task_id` correspondente ainda; `startDate`/`endDate` no corpo da requisição
// sobrescrevem pra um backfill pontual em fatias. Resolve cliente/numeração/autoria em LOTE
// (1 query cada pro lote inteiro) e faz insert em lote — diferente do webhook em tempo real
// (`pcm-auvo-webhook`, 1 tarefa por vez via `criarOsDaTarefa`), mas reaproveita a mesma montagem
// de linha (`montarLinhaOs`, _shared/auvo/os-from-task.ts) pra não duplicar o formato entre os dois.
//
// Assimetria intencional em relação a `pcm-auvo-customers-import`: NÃO faz soft-delete de OS que
// sumiram do Auvo. OS é dado operacional do PCM — uma tarefa cancelada/removida no Auvo não deveria
// apagar/desativar histórico local (ver design.md).
//
// Gatilho: `pg_cron` horário (migration 0084) via `net.http_post`, ou invocação manual
// (`supabase functions invoke pcm-auvo-tasks-import`).

import { serve } from "https://deno.land/std@0.224.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { corsHeaders } from "../_shared/cors.ts";
import { getSupabaseServiceKey, HttpError, requireServiceRole } from "../_shared/auth.ts";
import { AuvoApiError, auvoConfigurado, auvoGet, buildParamFilter } from "../_shared/auvo/client.ts";
import { auvoNaiveToUtc } from "../_shared/auvo/datetime.ts";
import { auvoPaginate, DEFAULT_PAGE_SIZE } from "../_shared/auvo/paginate.ts";
import { capturarEnvelopeCampo, resolverEnvelopeCampo } from "../_shared/auvo/captura-inbox.ts";
import {
  consolidarResultadoPreventiva,
  type ResultadoPreventiva,
} from "../_shared/preventivas/resultado.ts";
import {
  marcarChamadoAutomaticoComOs,
  montarLinhaOs,
  indexarChamadosPorNumero,
  obterUsuarioSistema,
  type OsStatus,
  proximosNumerosChamado,
  resolverClienteIdsPorAuvoIds,
  resolverFuncionarioIdsPorAuvoIds,
} from "../_shared/auvo/os-from-task.ts";

/** Janela rolante padrão (E01-S68 — substitui o cursor incremental da E01-S67, que dava
 * regressão: `MAX(data_agendada)` pulava pro futuro quando havia preventiva agendada e excluía
 * tarefas de hoje). Passado generoso (21d) cobre o que o webhook eventualmente perder; futuro
 * (60d) cobre preventivas já agendadas sem depender de nenhum dado local. */
const JANELA_DIAS_PASSADO = 21;
const JANELA_DIAS_FUTURO = 60;

/** Máximo de linhas por `insert()` em lote — payload único grande demais é tão arriscado quanto
 * 1 round-trip por linha; fatiar mantém os dois lados saudáveis mesmo num backfill grande. */
const TAMANHO_LOTE_INSERT = 200;

const FN = "pcm-auvo-tasks-import";

const AUVO_TASK_STATUS_FINALIZADA = 5;
const AUVO_TASK_STATUS_EM_ANDAMENTO = new Set([2, 3, 4]);

interface AuvoTask {
  // Confirmado direto na API real (2026-07-09): o campo chama-se `taskID` (maiúsculo), não
  // `id`/`taskId` como este código assumia desde sempre — extractTaskId devolvia null pra TODA
  // tarefa, então 100% caía em "ignorada" e nenhuma OS nunca foi criada por aqui. Causa raiz real
  // do problema original ("tarefas do Auvo não viram OS"), não só o paramFilter/janela.
  taskID?: number;
  id?: number;
  taskId?: number;
  // `taskTypeDescription` é o campo com texto humano de verdade na resposta real (ex.: "INÍCIO
  // VISITA"); `title`/`description`/`taskTitle` não existem no payload real — mantidos como
  // fallback caso algum tipo de tarefa os traga.
  taskTypeDescription?: string;
  title?: string;
  description?: string;
  taskTitle?: string;
  customerId?: number;
  taskStatus?: number;
  status?: number;
  // E01-S38: dado rico da tarefa — confirmado direto na API real (2026-07-09). `idUserTo` é o
  // técnico responsável (timeline agrupa por ele); `taskDate`/`checkInDate`/`checkOutDate`
  // posicionam a OS no calendário/timeline; o resto vai em `auvo_detalhes` (jsonb), só exibição —
  // "traga todas as informações e detalhes das tarefas" (Lucas, 2026-07-09).
  idUserTo?: number;
  userToName?: string;
  taskDate?: string;
  checkInDate?: string;
  checkOutDate?: string;
  address?: string;
  latitude?: number;
  longitude?: number;
  priority?: number;
  orientation?: string;
  report?: string;
  pendency?: string;
  duration?: string;
  durationDecimal?: number;
  expense?: string;
  signatureUrl?: string;
  signatureName?: string;
  attachments?: unknown[];
  products?: unknown[];
  services?: unknown[];
  additionalCosts?: unknown[];
  summary?: Record<string, unknown>;
  ticketId?: number;
  ticketTitle?: string;
  customerDescription?: string;
  taskUrl?: string;
  // E01-S70: confirmado na API real (2026-07-14) — `questionnaires[].answers[]` traz o
  // questionário preenchido em campo (pergunta/resposta/data), hoje descartado. `keyWords`/
  // `timeControl`/`financialCategory` idem — vêm no mesmo GET /tasks, sem endpoint separado.
  questionnaires?: AuvoQuestionnaire[];
  keyWords?: unknown[];
  keyWordsDescriptions?: string[];
  timeControl?: Record<string, unknown>;
  financialCategory?: string;
}

interface AuvoQuestionnaire {
  id?: number;
  name?: string;
  answers?: AuvoQuestionnaireAnswer[];
}

interface AuvoQuestionnaireAnswer {
  questionId?: number;
  questionDescription?: string;
  reply?: string;
  replyDate?: string;
  // Alguns questionários de Sistema trazem o local por avaliação. Nunca tentamos casar texto
  // com o inventário: preservamos a informação bruta vinda do técnico.
  local?: string;
  location?: string;
  localName?: string;
  photos?: unknown[];
  fotos?: unknown[];
  images?: unknown[];
  attachments?: unknown[];
  anexos?: unknown[];
  measurements?: unknown[];
  medidas?: unknown[];
  medicoes?: unknown[];
}

interface AuvoTasksResponse {
  result?: AuvoTask[] | {
    entityList?: AuvoTask[];
  };
}

interface RequestBody {
  /** Override opcional da janela padrão (ISO), usado só pro backfill histórico em fatias — ver
   * `runSyncAll`/script de backfill. Sem override, usa a janela rolante padrão (rede de segurança
   * do webhook, não backfill — ver E01-S68). */
  startDate?: string;
  endDate?: string;
}

if (import.meta.main) serve(async (req) => {
  const cors = corsHeaders(req.headers.get("Origin"));
  if (req.method === "OPTIONS") return new Response(null, { headers: cors, status: 204 });

  const reqId = crypto.randomUUID().slice(0, 8);
  const now = new Date().toISOString();
  console.log(JSON.stringify({ ts: now, nivel: "info", fn: FN, reqId, method: req.method }));

  try {
    if (req.method !== "POST") throw new HttpError(405, "Método não permitido");

    // Auth — chamada interna sistema→sistema (cron ou invocação manual autenticada), nunca frontend.
    requireServiceRole(req);

    if (!auvoConfigurado()) {
      return json(200, { estado: "desabilitado", motivo: "credenciais_auvo_ausentes" }, cors);
    }

    const inboxExclusiva = Deno.env.get("SSO_ORIGEM_CAMPO_INBOX_EXCLUSIVA_ENABLED") === "true";
    const capturaHabilitada = Deno.env.get("SSO_CAPTURA_INBOX_CAMPO_POLLING_ENABLED") === "true";
    if (inboxExclusiva && !capturaHabilitada) {
      return json(200, { estado: "desabilitado", motivo: "captura_de_origem_desabilitada" }, cors);
    }

    const url = Deno.env.get("SUPABASE_URL") ?? "";
    const serviceKey = getSupabaseServiceKey();
    if (!url || !serviceKey) throw new HttpError(500, "Ambiente Supabase incompleto");
    const db = createClient(url, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } });

    const body = (await req.json().catch(() => ({}))) as RequestBody;

    // `GET /tasks` EXIGE startDate/endDate (via paramFilter) quando customerId não é informado —
    // confirmado direto na API real (400 "Start date and end date are required when customerId is
    // not provided", errorCode 168).
    //
    // E01-S68: janela ROLANTE fixa (-21d / +60d), não mais cursor incremental (E01-S67). O cursor
    // (`MAX(data_agendada)` das OS já sincronizadas) deu regressão real em produção 2026-07-14:
    // como havia preventiva agendada pro futuro (ex.: +9 dias), o cursor pulava pra lá e a janela
    // (cursor−3d a cursor) excluía as tarefas de HOJE — 0 tarefas do dia viraram OS. O filtro do
    // Auvo é sobre `taskDate` (agendamento), não sobre criação/modificação, então um cursor
    // baseado em data agendada é estruturalmente furável por qualquer tarefa futura. A janela
    // rolante nunca depende do que já está no banco — sempre cobre "agora". O custo (mais páginas
    // por rodada que o cursor) é mitigado por: (1) o webhook (quando reconfigurado — E01-S68) é o
    // caminho primário, isto aqui é rede de segurança; (2) orçamento de tempo por etapa no
    // sync-all (E01-S62) isola qualquer etapa lenta sem travar as demais.
    const { inicio: inicioPadrao, fim: fimPadrao } = calcularJanelaRolante(new Date());
    const paramFilter = buildParamFilter({
      StartDate: body.startDate ?? inicioPadrao.toISOString().slice(0, 19),
      EndDate: body.endDate ?? fimPadrao.toISOString().slice(0, 19),
    });

    // Pagina TODAS as páginas de `GET /tasks` (se qualquer página falhar, propaga → catch →
    // nenhuma escrita no banco, mesma guarda de `pcm-auvo-customers-import`).
    const tarefas = await auvoPaginate<AuvoTask>(
      (pageNumber, pageSize) =>
        auvoGet<AuvoTasksResponse>(
          `/tasks?${paramFilter}&page=${pageNumber}&pageSize=${pageSize}&order=asc`,
        ).then((r) => {
          if (Array.isArray(r?.result)) return r.result;
          if (Array.isArray(r?.result?.entityList)) return r.result.entityList;
          if (inboxExclusiva) throw new Error("Página de tarefas inválida.");
          return [];
        }),
      { pageSize: DEFAULT_PAGE_SIZE },
    );

    if (capturaHabilitada) {
      // Não declarar captura completa se qualquer tarefa não tiver identidade ou a RPC falhar.
      for (const tarefa of tarefas) {
        const taskId = extractTaskId(tarefa);
        if (taskId === null) throw new Error("Tarefa sem identidade para captura.");
        const captura = await capturarEnvelopeCampo(db, { taskId, clienteExternoId: tarefa.customerId ?? null, payload: tarefa });
        if (Deno.env.get("SSO_RESOLUCAO_INBOX_CAMPO_ENABLED") === "true") await resolverEnvelopeCampo(db, captura.envelopeId);
      }
      if (inboxExclusiva) return json(202, { pulled: tarefas.length, estado: "capturado_pendente", eventoAplicado: false }, cors);
    }

    // Só as tarefas SEM OS local correspondente entram no fluxo de criação — a query em lote evita
    // 1 SELECT por tarefa.
    const taskIds = tarefas.map(extractTaskId).filter((id): id is number => id != null);
    const existentes = new Set<number>();
    if (taskIds.length > 0) {
      const { data, error } = await db
        .schema("pcm")
        .from("ordens_servico")
        .select("auvo_task_id")
        .in("auvo_task_id", taskIds);
      if (error) throw error;
      for (const row of data ?? []) {
        if (row.auvo_task_id != null) existentes.add(row.auvo_task_id as number);
      }
    }

    // Classifica cada tarefa SEM I/O primeiro (taskId ausente é o único motivo de "ignorada" puro
    // agora — tarefa já existente vira ENRIQUECIMENTO, não é mais pulada sem revisitar; E01-S38,
    // achado ao rodar o backfill retroativo: tasks-import só inseria tarefa nova, então as OS já
    // existentes nunca ganhavam técnico/data/check-in-out mesmo depois da migration). Só depois
    // resolve cliente/técnico/numeração/autoria em LOTE (1 query cada pro lote inteiro, não 1 por
    // tarefa) — motivo já documentado em E01-S34 (estourava 150s do Supabase 1 por 1).
    let ignoradas = 0;
    const comTaskId: Array<{
      taskId: number;
      jaExiste: boolean;
      customerId: number | null;
      titulo: string;
      status: OsStatus;
      tecnicoAuvoUserId: number | null;
      dataAgendada: string | null;
      checkInAt: string | null;
      checkOutAt: string | null;
      detalhes: Record<string, unknown>;
      questionarios: AuvoQuestionnaire[] | undefined;
    }> = [];
    for (const tarefa of tarefas) {
      const taskId = extractTaskId(tarefa);
      if (taskId == null) {
        ignoradas++;
        continue;
      }
      comTaskId.push({
        taskId,
        jaExiste: existentes.has(taskId),
        customerId: tarefa.customerId ?? null,
        titulo: tarefa.taskTypeDescription ?? tarefa.title ?? tarefa.taskTitle ?? tarefa.description ?? `Tarefa Auvo ${taskId}`,
        status: mapTaskStatusToOsStatus(tarefa.taskStatus ?? tarefa.status),
        tecnicoAuvoUserId: tarefa.idUserTo ?? null,
        // E01-S68: Auvo devolve datetime naive (Brasília) — normaliza pra UTC correto antes de
        // gravar (ver _shared/auvo/datetime.ts). Sem isso, grava 3h adiantado.
        dataAgendada: auvoNaiveToUtc(tarefa.taskDate),
        checkInAt: auvoNaiveToUtc(tarefa.checkInDate),
        checkOutAt: auvoNaiveToUtc(tarefa.checkOutDate),
        detalhes: montarDetalhes(tarefa),
        questionarios: tarefa.questionnaires,
      });
    }

    const candidatas = comTaskId.filter((t) => !t.jaExiste);
    const paraEnriquecer = comTaskId.filter((t) => t.jaExiste);

    const tecnicoAuvoUserIds = comTaskId
      .map((t) => t.tecnicoAuvoUserId)
      .filter((id): id is number => id != null);
    const funcionarioIdsPorAuvoId = await resolverFuncionarioIdsPorAuvoIds(db, tecnicoAuvoUserIds);

    let criadas = 0;
    let semCliente = 0;
    if (candidatas.length > 0) {
      const candidatasComCliente = candidatas.filter(
        (c): c is typeof c & { customerId: number } => c.customerId != null,
      );
      for (const c of candidatas) {
        if (c.customerId == null) {
          ignoradas++;
          console.warn(JSON.stringify({ ts: now, nivel: "warn", fn: FN, reqId, msg: "tarefa Auvo sem customerId — ignorada", taskId: c.taskId }));
        }
      }

      const [clienteIdsPorAuvoId, numerosChamado, systemUserId] = await Promise.all([
        resolverClienteIdsPorAuvoIds(db, candidatasComCliente.map((c) => c.customerId)),
        // E01-S99/ADR-0014: reserva de uma vez o número máximo possível de Chamado (mesmo padrão
        // da antiga `proximosNumerosOs`, E01-S88 — pode sobrar número não usado se alguma tarefa
        // for pulada abaixo por cliente ainda não sincronizado; gap aceitável em sequence).
        proximosNumerosChamado(db, candidatasComCliente.length),
        obterUsuarioSistema(db),
      ]);

      // E01-S99: toda OS criada direto do Auvo (sem ter passado por um Chamado no PCM antes)
      // ganha um Chamado automático (`origem="auvo_sync"`) por trás — o CH-XXXX dele é quem
      // vira o `numero` da OS (trigger `fn_ordens_servico_sync_numero_chamado`, migration 0151).
      const candidatasParaChamado: Array<(typeof candidatasComCliente)[number] & { clienteId: string }> = [];
      const chamadosParaCriar: Array<Record<string, unknown>> = [];
      let proximoIndiceNumero = 0;
      for (const c of candidatasComCliente) {
        const clienteId = clienteIdsPorAuvoId.get(c.customerId);
        if (!clienteId) {
          semCliente++;
          console.warn(JSON.stringify({ ts: now, nivel: "warn", fn: FN, reqId, msg: "cliente ainda não sincronizado no PCM — tarefa pulada, tenta de novo na próxima rodada", taskId: c.taskId, customerId: c.customerId }));
          continue;
        }
        const numero = numerosChamado[proximoIndiceNumero++];
        if (!numero) continue;
        candidatasParaChamado.push({ ...c, clienteId });
        chamadosParaCriar.push({
          numero,
          cliente_id: clienteId,
          titulo: c.titulo,
          origem: "auvo_sync",
          created_by: systemUserId,
          updated_by: systemUserId,
        });
      }

      const chamadosCriados: Array<{ id: string; numero: string }> = [];
      for (let i = 0; i < chamadosParaCriar.length; i += TAMANHO_LOTE_INSERT) {
        const lote = chamadosParaCriar.slice(i, i + TAMANHO_LOTE_INSERT);
        const { data, error } = await db.schema("pcm").from("chamados").insert(lote).select("id,numero");
        if (error) throw error;
        chamadosCriados.push(...((data ?? []) as Array<{ id: string; numero: string }>));
      }
      const porNumero = indexarChamadosPorNumero(chamadosParaCriar.map((c) => String(c.numero)), chamadosCriados);
      if (chamadosCriados.length > 0) {
        const eventos = chamadosCriados.map((chamado) => ({
          chamado_id: chamado.id,
          tipo: "criado" as const,
          metadata: { numero: chamado.numero, auto: true },
        }));
        const { error } = await db.schema("pcm").from("chamados_eventos").insert(eventos);
        if (error) throw error;
      }

      const linhas: Array<Record<string, unknown>> = [];
      for (let i = 0; i < candidatasParaChamado.length; i++) {
        const c = candidatasParaChamado[i];
        const numeroChamado = String(chamadosParaCriar[i]?.numero ?? "");
        const chamadoId = porNumero.get(numeroChamado);
        if (!chamadoId) throw new Error("Chamado criado não encontrado pelo número.");
        const tecnicoFuncionarioId = c.tecnicoAuvoUserId != null
          ? funcionarioIdsPorAuvoId.get(c.tecnicoAuvoUserId) ?? null
          : null;
        linhas.push(
          montarLinhaOs(
            {
              taskId: c.taskId,
              titulo: c.titulo,
              customerId: c.customerId,
              status: c.status,
              tecnicoAuvoUserId: c.tecnicoAuvoUserId,
              dataAgendada: c.dataAgendada,
              checkInAt: c.checkInAt,
              checkOutAt: c.checkOutAt,
              detalhes: c.detalhes,
            },
            { clienteId: c.clienteId, chamadoId, numeroChamado, systemUserId, tecnicoFuncionarioId },
          ),
        );
      }

      const osCriadas: Array<{ id: string; chamado_id: string }> = [];
      for (let i = 0; i < linhas.length; i += TAMANHO_LOTE_INSERT) {
        const lote = linhas.slice(i, i + TAMANHO_LOTE_INSERT);
        const { data, error } = await db
          .schema("pcm")
          .from("ordens_servico")
          .insert(lote)
          .select("id,chamado_id");
        if (error) throw error;
        osCriadas.push(...((data ?? []) as Array<{ id: string; chamado_id: string }>));
        criadas += lote.length;
      }

      for (const os of osCriadas) {
        await marcarChamadoAutomaticoComOs(db, os.chamado_id, os.id);
      }
    }

    // E01-S38: enriquece as OS que JÁ existem (não recria, não mexe em status/título/cliente) —
    // 1 RPC pro lote inteiro (`fn_enriquecer_os_em_lote`, migration 0072), não 1 UPDATE por linha.
    let enriquecidas = 0;
    if (paraEnriquecer.length > 0) {
      const atualizacoes = paraEnriquecer.map((t) => ({
        auvo_task_id: t.taskId,
        tecnico_auvo_user_id: t.tecnicoAuvoUserId,
        tecnico_funcionario_id: t.tecnicoAuvoUserId != null
          ? funcionarioIdsPorAuvoId.get(t.tecnicoAuvoUserId) ?? null
          : null,
        data_agendada: t.dataAgendada,
        check_in_at: t.checkInAt,
        check_out_at: t.checkOutAt,
        auvo_detalhes: t.detalhes,
      }));
      for (let i = 0; i < atualizacoes.length; i += TAMANHO_LOTE_INSERT) {
        const lote = atualizacoes.slice(i, i + TAMANHO_LOTE_INSERT);
        const { data, error } = await db.schema("pcm").rpc("fn_enriquecer_os_em_lote", {
          p_atualizacoes: lote,
        });
        if (error) throw error;
        enriquecidas += Number(data ?? 0);
      }
    }

    // E01-S53: só tarefas que já pertencem a uma ocorrência preventiva recebem este espelho
    // estruturado. O import geral nunca cria preventivas nem inferre achados do texto.
    const avaliacoesPreventivas = await sincronizarAvaliacoesPreventivas(db, comTaskId);

    const resultado = { pulled: tarefas.length, criadas, enriquecidas, avaliacoesPreventivas, semCliente, ignoradas };
    console.log(JSON.stringify({ ts: now, nivel: "info", fn: FN, reqId, msg: "import de reconciliação concluído", ...resultado }));
    return json(200, resultado, cors);
  } catch (e) {
    if (e instanceof HttpError) return problem(e.status, e.message, reqId, cors);
    if (e instanceof AuvoApiError) {
      console.error(JSON.stringify({ ts: now, nivel: "error", fn: FN, reqId, msg: "falha Auvo", status: e.status, requestId: e.requestId }));
      return problem(502, `Auvo indisponível ou erro: ${e.message}`, reqId, cors);
    }
    console.error(JSON.stringify({ ts: now, nivel: "error", fn: FN, reqId, msg: "erro inesperado", detail: String(e) }));
    return problem(500, "Erro interno", reqId, cors);
  }
});

/** Espelho idempotente das respostas de tarefas preventivas. `local` permanece texto bruto: uma
 * avaliação de Sistema pode ser feita em qualquer local e não deve criar/vincular inventário pelo
 * que o técnico digitou. */
async function sincronizarAvaliacoesPreventivas(
  db: any,
  tarefas: Array<{
    taskId: number;
    status: OsStatus;
    checkOutAt: string | null;
    questionarios: AuvoQuestionnaire[] | undefined;
  }>,
): Promise<number> {
  const comResposta = tarefas.filter((tarefa) => Array.isArray(tarefa.questionarios) && tarefa.questionarios.length > 0);
  if (!comResposta.length) return 0;
  const ids = comResposta.map((tarefa) => tarefa.taskId);
  const { data: osRows, error: osErro } = await db.schema("pcm").from("ordens_servico")
    .select("auvo_task_id,ocorrencia_preventiva_id").in("auvo_task_id", ids).not("ocorrencia_preventiva_id", "is", null);
  if (osErro) throw osErro;
  const ocorrenciaPorTask = new Map<number, string>();
  for (const os of osRows ?? []) {
    if (typeof os.auvo_task_id === "number" && typeof os.ocorrencia_preventiva_id === "string") ocorrenciaPorTask.set(os.auvo_task_id, os.ocorrencia_preventiva_id);
  }
  const linhas: Array<Record<string, unknown>> = [];
  const resultados: Array<{
    ocorrenciaId: string;
    resultado: ResultadoPreventiva;
    atualizadoEm: string;
  }> = [];
  const recebidoEm = new Date().toISOString();
  for (const tarefa of comResposta) {
    const ocorrenciaId = ocorrenciaPorTask.get(tarefa.taskId);
    if (!ocorrenciaId) continue;
    linhas.push(
      ...montarLinhasAvaliacaoPreventiva(
        ocorrenciaId,
        tarefa.taskId,
        tarefa.questionarios ?? [],
        recebidoEm,
      ),
    );
    const resultado = montarAtualizacaoResultadoPreventiva(ocorrenciaId, tarefa);
    if (resultado) resultados.push(resultado);
  }
  if (linhas.length) {
    const { error } = await db.schema("pcm").rpc("upsert_avaliacoes_preventivas", {
      p_linhas: linhas,
    });
    if (error) throw error;
  }
  for (const resultado of resultados) {
    const { error } = await db.schema("pcm").rpc("atualizar_resultado_preventiva", {
      p_ocorrencia_id: resultado.ocorrenciaId,
      p_resultado: resultado.resultado,
      p_atualizado_em: resultado.atualizadoEm,
    });
    if (error) throw error;
  }
  return linhas.length;
}

export interface DadosResultadoPreventiva {
  status: OsStatus;
  checkOutAt: string | null;
  questionarios: AuvoQuestionnaire[] | undefined;
}

/** Retorna `null` sem relógio de origem, para nunca regredir o histórico por uma reentrega. */
export function montarAtualizacaoResultadoPreventiva(
  ocorrenciaId: string,
  tarefa: DadosResultadoPreventiva,
): { ocorrenciaId: string; resultado: ResultadoPreventiva; atualizadoEm: string } | null {
  const respostas = (tarefa.questionarios ?? []).flatMap((questionario) => questionario.answers ?? []);
  const datas = [
    ...respostas.map((resposta) => auvoNaiveToUtc(resposta.replyDate)),
    tarefa.checkOutAt,
  ].filter((data): data is string => data != null);
  const atualizadoEm = datas.sort().at(-1);
  if (!atualizadoEm) return null;

  return {
    ocorrenciaId,
    resultado: consolidarResultadoPreventiva({
      // E01-S194 AC-8: "concluída no campo" inclui validacao_pcm — é o mesmo evento de campo
      // que antes caía direto em finalizado; a decisão do PCM é outro passo.
      osConcluida: tarefa.status === "finalizado" || tarefa.status === "validacao_pcm",
      questionarioRecebido: Array.isArray(tarefa.questionarios) && tarefa.questionarios.length > 0,
      respostas: respostas.map((resposta) => ({ valor: resposta.reply })),
    }),
    atualizadoEm,
  };
}

/** Converte resposta Auvo em linha estável. A chave nunca depende do texto digitado pelo técnico. */
export function montarLinhasAvaliacaoPreventiva(
  ocorrenciaId: string,
  taskId: number,
  questionarios: AuvoQuestionnaire[],
  recebidoEm: string,
): Array<Record<string, unknown>> {
  const linhas: Array<Record<string, unknown>> = [];
  for (const questionario of questionarios) {
    for (const resposta of questionario.answers ?? []) {
      const questionId = resposta.questionId ?? resposta.questionDescription;
      if (questionId == null) continue;
      linhas.push({
        ocorrencia_id: ocorrenciaId,
        chave_origem: `${taskId}:${questionario.id ?? "questionario"}:${questionId}`,
        item_referencia: resposta.questionDescription ?? null,
        local_informado: resposta.local ?? resposta.location ?? resposta.localName ?? null,
        resposta: {
          questionarioId: questionario.id ?? null,
          questionario: questionario.name ?? null,
          pergunta: resposta.questionDescription ?? null,
          valor: resposta.reply ?? "",
          respondidaEm: resposta.replyDate ?? null,
        },
        fotos: primeiraLista(
          resposta.photos,
          resposta.fotos,
          resposta.images,
          resposta.attachments,
          resposta.anexos,
        ),
        medicoes: primeiraLista(resposta.measurements, resposta.medidas, resposta.medicoes),
        auvo_updated_at: resposta.replyDate ?? null,
        recebido_em: recebidoEm,
      });
    }
  }
  return linhas;
}

/** Só preserva coleções reais recebidas; campo ausente nunca inventa evidência. */
function primeiraLista(...valores: Array<unknown[] | undefined>): unknown[] {
  return valores.find((valor) => Array.isArray(valor)) ?? [];
}

/** Dado rico da tarefa que só serve pra exibição (nunca WHERE/ORDER BY/GROUP BY) — vai em
 * `auvo_detalhes` (jsonb). Só inclui chaves presentes/não-vazias no payload real, sem inventar
 * default — "traga todas as informações e detalhes das tarefas" (Lucas, 2026-07-09). */
export function montarDetalhes(tarefa: AuvoTask): Record<string, unknown> {
  const detalhes: Record<string, unknown> = {};
  if (tarefa.address) detalhes.address = tarefa.address;
  if (tarefa.latitude != null) detalhes.latitude = tarefa.latitude;
  if (tarefa.longitude != null) detalhes.longitude = tarefa.longitude;
  if (tarefa.priority != null) detalhes.priority = tarefa.priority;
  if (tarefa.userToName) detalhes.tecnicoNomeAuvo = tarefa.userToName;
  if (tarefa.customerDescription) detalhes.clienteNomeAuvo = tarefa.customerDescription;
  if (tarefa.orientation) detalhes.orientacao = tarefa.orientation;
  if (tarefa.report) detalhes.relato = tarefa.report;
  if (tarefa.pendency) detalhes.pendencia = tarefa.pendency;
  if (tarefa.duration) detalhes.duracao = tarefa.duration;
  if (tarefa.durationDecimal != null) detalhes.duracaoHoras = tarefa.durationDecimal;
  if (tarefa.expense) detalhes.despesa = tarefa.expense;
  if (tarefa.signatureUrl) detalhes.assinaturaUrl = tarefa.signatureUrl;
  if (tarefa.signatureName) detalhes.assinaturaNome = tarefa.signatureName;
  if (Array.isArray(tarefa.attachments) && tarefa.attachments.length > 0) {
    detalhes.anexos = tarefa.attachments;
  }
  if (Array.isArray(tarefa.products) && tarefa.products.length > 0) {
    detalhes.produtos = tarefa.products;
  }
  if (Array.isArray(tarefa.services) && tarefa.services.length > 0) {
    detalhes.servicos = tarefa.services;
  }
  if (Array.isArray(tarefa.additionalCosts) && tarefa.additionalCosts.length > 0) {
    detalhes.custosAdicionais = tarefa.additionalCosts;
  }
  if (tarefa.summary) detalhes.resumo = tarefa.summary;
  if (tarefa.ticketId) detalhes.ticketId = tarefa.ticketId;
  if (tarefa.ticketTitle) detalhes.ticketTitulo = tarefa.ticketTitle;
  if (tarefa.taskUrl) detalhes.taskUrl = tarefa.taskUrl;
  const questionarios = achatarQuestionarios(tarefa.questionnaires);
  if (questionarios.length > 0) detalhes.questionarios = questionarios;
  if (Array.isArray(tarefa.keyWordsDescriptions) && tarefa.keyWordsDescriptions.length > 0) {
    detalhes.palavrasChave = tarefa.keyWordsDescriptions;
  } else if (Array.isArray(tarefa.keyWords) && tarefa.keyWords.length > 0) {
    detalhes.palavrasChave = tarefa.keyWords;
  }
  if (tarefa.timeControl) detalhes.controleHoras = tarefa.timeControl;
  if (tarefa.financialCategory) detalhes.categoriaFinanceira = tarefa.financialCategory;
  return detalhes;
}

/** Achata `questionnaires[].answers[]` (payload aninhado do Auvo) em uma lista plana
 * pergunta/resposta/data — formato que o componente de detalhe (E01-S70) renderiza direto. */
function achatarQuestionarios(
  questionnaires: AuvoQuestionnaire[] | undefined,
): Array<{ pergunta: string; resposta: string; data: string | null }> {
  if (!Array.isArray(questionnaires)) return [];
  const respostas: Array<{ pergunta: string; resposta: string; data: string | null }> = [];
  for (const questionario of questionnaires) {
    for (const answer of questionario.answers ?? []) {
      if (!answer.questionDescription) continue;
      respostas.push({
        pergunta: answer.questionDescription,
        resposta: answer.reply ?? "",
        data: answer.replyDate ?? null,
      });
    }
  }
  return respostas;
}

/** Função pura (E01-S68): janela rolante fixa a partir de "agora" — nunca depende de dado já no
 * banco (ao contrário do cursor da E01-S67, que dava regressão quando havia tarefa futura). */
export function calcularJanelaRolante(agora: Date): { inicio: Date; fim: Date } {
  const inicio = new Date(agora);
  inicio.setDate(inicio.getDate() - JANELA_DIAS_PASSADO);
  const fim = new Date(agora);
  fim.setDate(fim.getDate() + JANELA_DIAS_FUTURO);
  return { inicio, fim };
}

export function extractTaskId(tarefa: AuvoTask): number | null {
  const candidato = tarefa.taskID ?? tarefa.id ?? tarefa.taskId;
  return typeof candidato === "number" && Number.isFinite(candidato) ? candidato : null;
}

/** Mesmo espírito da máquina de transição de `pcm-auvo-webhook` (§2.14), simplificada porque o
 * import não tem `action` — só o `taskStatus` atual da tarefa. Sem status reconhecido (1=Aberta,
 * 6=Pausada, ou ausente), a OS nasce em `solicitacao` (AUTO-DECISION — estado inicial seguro).
 * E01-S194 AC-8: tarefa finalizada no Auvo cai em `validacao_pcm`, não `finalizado` direto — mesma
 * mudança do webhook, pelo mesmo motivo (o PCM ainda precisa decidir). */
export function mapTaskStatusToOsStatus(taskStatus: number | undefined): OsStatus {
  if (taskStatus === AUVO_TASK_STATUS_FINALIZADA) return "validacao_pcm";
  if (taskStatus != null && AUVO_TASK_STATUS_EM_ANDAMENTO.has(taskStatus)) return "em_execucao";
  return "solicitacao";
}

function json(status: number, body: unknown, cors: Record<string, string>): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json", ...cors },
  });
}

function problem(status: number, detail: string, reqId: string, cors: Record<string, string>): Response {
  const titles: Record<number, string> = {
    401: "Unauthorized",
    405: "Method Not Allowed",
    500: "Internal Server Error",
    502: "Bad Gateway",
  };
  const body = { type: "about:blank", title: titles[status] ?? "Error", status, detail, reqId };
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/problem+json", ...cors },
  });
}
