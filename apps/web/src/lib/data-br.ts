// Formatação de data para pt-BR sem deslocar o dia (DEF-31, DEF-44).
//
// Colunas `date` do Postgres (saldo_inicial_em, data_inspecao, …) chegam ao front como
// "YYYY-MM-DD", sem hora e sem fuso. `new Date("2026-11-25")` interpreta isso como
// meia-noite UTC; renderizado em America/Sao_Paulo (UTC-3) vira 24/11/2026 — um dia antes
// do que está gravado. Data sem hora é um dia de calendário: formata-se pelos próprios
// componentes da string, nunca pelo relógio do navegador.

const SOMENTE_DATA = /^(\d{4})-(\d{2})-(\d{2})$/;

/**
 * Formata uma data vinda do backend em dd/mm/aaaa.
 * - "YYYY-MM-DD" (coluna `date`): dia de calendário, sem conversão de fuso.
 * - timestamp com hora: convertido para o fuso local, como antes.
 * Entrada inválida é devolvida como veio, para não esconder o dado de quem olha a tela.
 */
export function formatarDataBr(valor: string | null | undefined): string {
  if (!valor) return "—";
  const somenteData = SOMENTE_DATA.exec(valor);
  if (somenteData) {
    const [, ano, mes, dia] = somenteData;
    return `${dia}/${mes}/${ano}`;
  }
  const parsed = new Date(valor);
  if (Number.isNaN(parsed.getTime())) return valor;
  return new Intl.DateTimeFormat("pt-BR", {
    day: "2-digit",
    month: "2-digit",
    year: "numeric",
  }).format(parsed);
}

/**
 * Competência ("AAAA-MM-DD" ou "AAAA-MM") em mm/aaaa, pelos componentes da string.
 * Lançamentos, recorrências e provisões nascem no dia 1º: via `new Date("AAAA-MM-DD")` o dia 1º virava
 * o mês anterior em America/Sao_Paulo.
 */
export function formatarCompetenciaBr(valor: string | null | undefined): string {
  if (!valor) return "—";
  const partes = /^(\d{4})-(\d{2})(?:-\d{2})?$/.exec(valor);
  if (!partes) return valor;
  return `${partes[2]}/${partes[1]}`;
}

/** Mês de referência ("AAAA-MM-DD") por extenso — "dezembro de 2026" —, sem deslocar o mês. */
export function formatarMesExtensoBr(valor: string | null | undefined): string {
  if (!valor) return "—";
  const partes = /^(\d{4})-(\d{2})(?:-\d{2})?$/.exec(valor);
  if (!partes) return valor;
  // Construtor por componentes = meia-noite local do dia 1º: o mês exibido é o da string.
  const data = new Date(Number(partes[1]), Number(partes[2]) - 1, 1);
  return new Intl.DateTimeFormat("pt-BR", { month: "long", year: "numeric" }).format(data);
}

/** Data de calendário para campos date, no fuso local do navegador. */
export function dataIsoLocal(data = new Date()): string {
  const mes = String(data.getMonth() + 1).padStart(2, "0");
  const dia = String(data.getDate()).padStart(2, "0");
  return `${data.getFullYear()}-${mes}-${dia}`;
}

/**
 * E04-S14 (classe "hoje em UTC"): 1º dia do mês corrente no fuso local, deslocado `meses` meses
 * ("AAAA-MM-01"). `new Date().toISOString()` dá o dia em UTC: entre 21h e 0h em America/Sao_Paulo
 * já é o dia seguinte, e no último dia do mês a competência pulava para o mês que vem.
 */
export function competenciaLocalIso(meses = 0, agora = new Date()): string {
  const data = new Date(agora.getFullYear(), agora.getMonth() + meses, 1);
  return `${data.getFullYear()}-${String(data.getMonth() + 1).padStart(2, "0")}-01`;
}
