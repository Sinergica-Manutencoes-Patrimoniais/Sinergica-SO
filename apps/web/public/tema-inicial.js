// E00-S47 — antes inline no index.html; arquivo próprio para a CSP (script-src 'self', sem inline).
// Roda síncrono no <head>, antes da primeira pintura.
(() => {
  // Resolve o tema ANTES da primeira pintura, com a mesma regra do ThemeProvider
  // (apps/web/src/app/theme-context.tsx): valor salvo primeiro, preferência do sistema
  // depois. Sem isto o shell nasceria claro para quem usa o tema escuro e piscaria branco.
  try {
    const salvo = window.localStorage.getItem("sinergica-so-theme");
    const modo =
      salvo || (window.matchMedia("(prefers-color-scheme: dark)").matches ? "dark" : "light");
    document.documentElement.setAttribute("data-theme", modo);
  } catch (e) {
    /* localStorage bloqueado: segue no tema claro, que é o padrão do CSS */
  }

  // E00-S29 — folha do Google Fonts carregada como `media="print"` (fora do caminho crítico) e
  // trocada para `all` quando chega. Antes era `onload="this.media='all'"` no atributo.
  for (const folha of document.querySelectorAll("link[data-fonte-adiada]")) {
    const ativar = () => {
      folha.media = "all";
    };
    if (folha.sheet) ativar();
    else folha.addEventListener("load", ativar);
  }
})();
