// Erro real de uma Edge Function invocada via `supabase.functions.invoke` — o SDK só expõe
// `error.message` genérico ("Edge Function returned a non-2xx status code"); o `detail`
// problem+json de verdade fica em `error.context` (a Response bruta). Ver `problem.ts`.

// `mensagemPadrao` (E00-S32): sem `detail` no corpo, a mensagem genérica do SDK ("Edge Function
// returned a non-2xx status code", "Failed to send a request…") não diz nada ao usuário. Quem
// chama informa o que estava tentando fazer, e essa mensagem substitui a do SDK.
export async function erroDetalhado(error: unknown, mensagemPadrao?: string): Promise<Error> {
  const contexto = (error as { context?: Response })?.context;
  if (contexto && typeof contexto.json === "function") {
    try {
      const corpo = await contexto.clone().json();
      if (typeof corpo?.detail === "string" && corpo.detail) return new Error(corpo.detail);
    } catch {
      // corpo não era JSON (ou já consumido) — cai no erro original abaixo.
    }
  }
  if (mensagemPadrao) return new Error(mensagemPadrao, { cause: error });
  return error instanceof Error ? error : new Error(String(error));
}
