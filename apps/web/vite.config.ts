import { resolve } from "node:path";
import tailwindcss from "@tailwindcss/vite";
import react from "@vitejs/plugin-react";
import { type Plugin, defineConfig } from "vite";
import { arquivoHeadersNetlify } from "./src/config/csp";

// E00-S47 (ADR-1720): grava `_headers` do Netlify com a CSP e a origem exata do Supabase do
// ambiente do build. Sem VITE_SUPABASE_URL o build falha: melhor que publicar CSP sem API.
function cspNetlify(): Plugin {
  let supabaseUrl = "";
  return {
    name: "sso-csp-netlify",
    apply: "build",
    configResolved(config) {
      supabaseUrl = config.env.VITE_SUPABASE_URL ?? "";
    },
    generateBundle() {
      if (!supabaseUrl) this.error("VITE_SUPABASE_URL ausente: não dá para gerar a CSP (_headers)");
      this.emitFile({
        type: "asset",
        fileName: "_headers",
        source: arquivoHeadersNetlify(supabaseUrl),
      });
    },
  };
}

export default defineConfig({
  envDir: resolve(__dirname, "../.."),
  plugins: [react(), tailwindcss(), cspNetlify()],
  // E00-S29 — vendors pesados em chunks próprios. `pdf-lib`, `@xyflow/react`, `@zip.js` e
  // `qrcode` servem a uma tela cada; sem isto os quatro viajavam no chunk de entrada de todo
  // mundo, inclusive do síndico que só abre o Portal.
  build: {
    rollupOptions: {
      output: {
        manualChunks: {
          "vendor-react": ["react", "react-dom", "react-router"],
          "vendor-dados": ["@tanstack/react-query", "@supabase/supabase-js"],
          "vendor-pdf": ["pdf-lib"],
          "vendor-arquivo": ["@zip.js/zip.js", "@xmldom/xmldom"],
          "vendor-qrcode": ["qrcode"],
        },
      },
    },
  },
  resolve: {
    alias: {
      "@sinergica/shared": resolve(__dirname, "../../packages/shared/src/index.ts"),
      "@sinergica/ui": resolve(__dirname, "../../packages/ui/src/index.ts"),
      "@sinergica/portal-core": resolve(__dirname, "../../packages/portal-core/src/index.ts"),
    },
  },
});
