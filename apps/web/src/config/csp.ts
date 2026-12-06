// E00-S47 (ADR-1720) — Content-Security-Policy do SO, fonte única.
// O build (plugin em vite.config.ts) grava `dist/_headers` para o Netlify com esta política e a
// origem EXATA do Supabase daquele ambiente (VITE_SUPABASE_URL do build): nada de
// `*.supabase.co`, e preview/produção recebem cada um a sua. A prova local
// (e2e-isolado/sessao-csp.spec.ts) serve o mesmo `_headers` gerado.

/** Pacotes fixados que o app carrega do jsDelivr sob demanda (pdf.js nas Inspeções, SheetJS). */
export const CDN_PDFJS = "https://cdn.jsdelivr.net/npm/pdfjs-dist@4.10.38/";
export const CDN_SHEETJS = "https://cdn.jsdelivr.net/npm/xlsx@0.18.5/";

export function montarCsp(supabaseUrl: string): string {
  const api = new URL(supabaseUrl);
  if (api.protocol !== "https:" && api.protocol !== "http:") {
    throw new Error(`CSP: VITE_SUPABASE_URL inválida (${api.protocol})`);
  }
  const origem = api.origin;
  const ws = origem.replace(/^http/, "ws");
  return [
    "default-src 'self'",
    // Sem 'unsafe-inline' nem 'unsafe-eval': script injetado não roda.
    `script-src 'self' ${CDN_PDFJS} ${CDN_SHEETJS}`,
    // Worker do pdf.js vindo do CDN é embrulhado num blob pelo próprio pdf.js.
    "worker-src 'self' blob:",
    // Só a própria origem e o Supabase DESTE ambiente (REST, Auth, Storage, Functions, Realtime).
    `connect-src 'self' ${origem} ${ws} ${CDN_PDFJS}`,
    // Mídia do Auvo e anexos vêm de URLs externas variáveis (sem inventário fechado ainda).
    // Imagem não executa código; sair por <img> exigiria um script já rodando, que o
    // script-src barra. Restringir depois do inventário (SEC-002).
    "img-src 'self' data: blob: https:",
    // Áudio/vídeo: só URLs assinadas do Storage DESTE Supabase (áudio do Atendimento) e blob:.
    // Sem esta diretiva o <audio> cairia em default-src 'self' e seria bloqueado.
    `media-src 'self' blob: ${origem}`,
    "font-src 'self' data: https://fonts.gstatic.com",
    // CSS não executa código; o shell do index.html e libs injetam <style>.
    "style-src 'self' 'unsafe-inline' https://fonts.googleapis.com",
    "frame-src 'self' blob:",
    "object-src 'none'",
    "base-uri 'self'",
    "form-action 'self'",
    "frame-ancestors 'none'",
  ].join("; ");
}

/** Conteúdo do `_headers` do Netlify (publish dir) com a CSP. */
export function arquivoHeadersNetlify(supabaseUrl: string): string {
  return `/*\n  Content-Security-Policy: ${montarCsp(supabaseUrl)}\n`;
}

/** Lê a CSP de um `_headers` gerado (prova local e testes). */
export function cspDoArquivoHeaders(conteudo: string): string {
  const m = /^\s*Content-Security-Policy:\s*(.+)$/m.exec(conteudo);
  if (!m?.[1]) throw new Error("_headers sem Content-Security-Policy");
  return m[1].trim();
}
