// E00-S47 — a CSP de produção (netlify.toml) não libera `unsafe-eval`. O zod v4 testa
// `new Function("")` para compilar validadores (JIT); sob a CSP o teste falha (é capturado),
// mas gera uma violação no console a cada carga. `jitless` usa só o caminho interpretado e não
// faz o teste. Importado primeiro no main.tsx, antes de qualquer schema rodar.
import { config } from "zod";

config({ jitless: true });
