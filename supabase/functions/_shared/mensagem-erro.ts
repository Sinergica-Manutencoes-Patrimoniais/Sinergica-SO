// E02-S44 — texto legível de qualquer erro capturado. O client Supabase rejeita com objetos
// `{ message, code, details, hint }` (PostgrestError) que NÃO são `Error`: `String(e)` virava
// "[object Object]" em `wa_queue.error_message` e nos logs, escondendo o motivo real (ex.: a FK de
// `created_by` quando faltava o usuário de sistema do Zé).
export function mensagemDeErro(e: unknown): string {
  if (e instanceof Error) return e.message || e.name;
  if (typeof e === "string") return e;
  if (e && typeof e === "object") {
    const o = e as Record<string, unknown>;
    const texto = (v: unknown) => (typeof v === "string" && v.trim() ? v.trim() : null);
    const message = texto(o.message);
    if (message) {
      const code = texto(o.code);
      const extras = [texto(o.details), texto(o.hint)].filter(Boolean).join(" · ");
      return `${message}${code ? ` (${code})` : ""}${extras ? ` — ${extras}` : ""}`;
    }
    try {
      const json = JSON.stringify(e);
      if (json && json !== "{}") return json;
    } catch {
      // objeto circular: cai no String abaixo
    }
  }
  return String(e);
}
