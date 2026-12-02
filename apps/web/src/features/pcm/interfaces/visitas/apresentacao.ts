export const estadosVisita: Record<string, string> = {
  rascunho: "Rascunho",
  planejada: "Planejada",
  confirmada: "Confirmada",
  enviada: "Enviada",
  em_execucao: "Em execução",
  parcial: "Parcial",
  concluida: "Concluída",
  reprogramada: "Reprogramada",
  cancelada: "Cancelada",
};

export function formatarHorarioVisita(tempo: string, fuso: string) {
  try {
    return new Intl.DateTimeFormat("pt-BR", {
      dateStyle: "short",
      timeStyle: "short",
      timeZone: fuso,
    }).format(new Date(tempo));
  } catch {
    return "Horário indisponível";
  }
}

export function rotuloVisita({
  inicioEm,
  fuso,
  estado,
}: { inicioEm: string; fuso: string; estado: string }) {
  return `${formatarHorarioVisita(inicioEm, fuso)} (${fuso}) — ${estadosVisita[estado] ?? "Situação indisponível"}`;
}
