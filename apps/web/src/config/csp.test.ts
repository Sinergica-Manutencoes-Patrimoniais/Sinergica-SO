import { describe, expect, it } from "vitest";
import { arquivoHeadersNetlify, cspDoArquivoHeaders, montarCsp } from "./csp";

const PROD = "https://abcdefghijklmnop.supabase.co";
const diretiva = (csp: string, nome: string) =>
  csp
    .split(";")
    .map((d) => d.trim())
    .find((d) => d.startsWith(`${nome} `)) ?? "";

describe("CSP do SO (E00-S47)", () => {
  const csp = montarCsp(PROD);

  it("script-src sem inline/eval/curinga; jsDelivr só nos dois pacotes fixados", () => {
    const s = diretiva(csp, "script-src");
    expect(s).not.toMatch(/unsafe-inline|unsafe-eval|unsafe-hashes|\*/);
    expect(s.split(/\s+/).slice(1)).toEqual([
      "'self'",
      "https://cdn.jsdelivr.net/npm/pdfjs-dist@4.10.38/",
      "https://cdn.jsdelivr.net/npm/xlsx@0.18.5/",
    ]);
  });

  it("connect-src fixa a origem EXATA do Supabase do ambiente (sem *.supabase.co)", () => {
    expect(diretiva(csp, "connect-src").split(/\s+/).slice(1)).toEqual([
      "'self'",
      PROD,
      "wss://abcdefghijklmnop.supabase.co",
      "https://cdn.jsdelivr.net/npm/pdfjs-dist@4.10.38/",
    ]);
    expect(csp).not.toContain("*.supabase.co");
  });

  it("media-src libera só o Storage deste Supabase (áudio do Atendimento) e blob:", () => {
    expect(diretiva(csp, "media-src").split(/\s+/).slice(1)).toEqual(["'self'", "blob:", PROD]);
  });

  it("ambiente local usa ws:// e a porta", () => {
    expect(diretiva(montarCsp("http://127.0.0.1:56321/"), "connect-src")).toContain(
      "http://127.0.0.1:56321 ws://127.0.0.1:56321",
    );
  });

  it("trava o resto: object-src none, base-uri self, frame-ancestors none", () => {
    expect(diretiva(csp, "object-src")).toBe("object-src 'none'");
    expect(diretiva(csp, "base-uri")).toBe("base-uri 'self'");
    expect(diretiva(csp, "frame-ancestors")).toBe("frame-ancestors 'none'");
  });

  it("_headers do Netlify vale para todas as rotas e devolve a mesma CSP", () => {
    const arquivo = arquivoHeadersNetlify(PROD);
    expect(arquivo.startsWith("/*\n")).toBe(true);
    expect(cspDoArquivoHeaders(arquivo)).toBe(csp);
  });

  it("URL que não é http(s) é recusada (build falha em vez de publicar CSP quebrada)", () => {
    expect(() => montarCsp("ftp://x")).toThrow();
    expect(() => montarCsp("não é url")).toThrow();
  });
});
