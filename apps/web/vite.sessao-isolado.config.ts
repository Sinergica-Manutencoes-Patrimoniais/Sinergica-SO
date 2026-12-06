import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { defineConfig, mergeConfig } from "vite";
import { cspDoArquivoHeaders } from "./src/config/csp";
import base from "./vite.config";

// E00-S47 — `vite preview` do build de produção servindo a CSP do `_headers` QUE O BUILD GEROU
// (o mesmo arquivo que o Netlify publica). Só para a prova local (e2e-isolado/sessao-csp.spec.ts).
const DIST = process.env.SESSAO_DIST ?? "node_modules/.cache/sessao-csp-dist";

export default mergeConfig(
  base,
  defineConfig({
    preview: {
      headers: {
        "Content-Security-Policy": cspDoArquivoHeaders(
          readFileSync(resolve(__dirname, DIST, "_headers"), "utf8"),
        ),
      },
    },
  }),
);
