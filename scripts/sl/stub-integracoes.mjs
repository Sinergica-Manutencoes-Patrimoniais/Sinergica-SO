#!/usr/bin/env node
// E00-S40 (ADR-1711) — stub único das integrações externas para a pilha LOCAL.
//
//   node scripts/sl/stub-integracoes.mjs [--porta 57490] [--host 127.0.0.1,172.17.0.1]
//
// As Edge Functions locais apontam para cá com INTEGRACOES_STUB_URL=http://<host>:<porta> (só vale
// com Supabase local; ver supabase/functions/_shared/integracao-url.ts). Rotas:
//   /<auvo|mercadopago|resend|openrouter|meta>/<caminho da API real>  → fixture de scripts/sl/stub-fixtures/
//   GET    /__calls[?integracao=auvo]   chamadas recebidas (credenciais mascaradas)
//   DELETE /__calls                     limpa o registro
//   POST   /__programar                 { integracao, metodo, caminho (regex), status?, corpo?, vezes? }
//                                       resposta das próximas `vezes` chamadas àquela rota (erro, JSON da IA…)
//   GET    /__saude
// Roda em Node e em Deno (node:http), para os testes de contrato subirem o mesmo stub em processo.
import { createServer } from "node:http";
// Import estático (não readdir): o `deno test` da CI roda sem --allow-read.
import auvo from "./stub-fixtures/auvo.json" with { type: "json" };
import mercadopago from "./stub-fixtures/mercadopago.json" with { type: "json" };
import meta from "./stub-fixtures/meta.json" with { type: "json" };
import openrouter from "./stub-fixtures/openrouter.json" with { type: "json" };
import resend from "./stub-fixtures/resend.json" with { type: "json" };

export const INTEGRACOES = ["auvo", "mercadopago", "resend", "openrouter", "meta"];
const FIXTURES = { auvo, mercadopago, resend, openrouter, meta };

/** Credencial nunca fica no registro: cabeçalho e parâmetro sensíveis viram `***`. */
const CABECALHOS_SENSIVEIS = /^(authorization|x-api-key|apikey|cookie)$/i;
const PARAMETROS_SENSIVEIS = /^(apikey|apitoken|access_token|token|key)$/i;

export function mascarar(cabecalhos, url) {
  const h = {};
  for (const [k, v] of Object.entries(cabecalhos)) {
    if (/^(host|connection|content-length|accept-encoding|user-agent)$/i.test(k)) continue;
    h[k.toLowerCase()] = CABECALHOS_SENSIVEIS.test(k) ? String(v).replace(/^(Bearer\s+)?.+$/i, (_, b) => `${b ?? ""}***`) : v;
  }
  const u = new URL(url, "http://stub");
  for (const k of [...u.searchParams.keys()]) if (PARAMETROS_SENSIVEIS.test(k)) u.searchParams.set(k, "***");
  return { cabecalhos: h, query: Object.fromEntries(u.searchParams) };
}

export function carregarFixtures(arquivos = FIXTURES) {
  const rotas = [];
  for (const [integracao, arquivo] of Object.entries(arquivos)) {
    for (const r of arquivo.rotas) {
      rotas.push({ integracao, metodo: r.metodo, re: new RegExp(r.caminho), status: r.status ?? 200, corpo: r.corpo });
    }
  }
  return rotas;
}

function lerCorpo(req) {
  return new Promise((ok) => {
    const partes = [];
    req.on("data", (p) => partes.push(p));
    req.on("end", () => {
      const texto = Buffer.concat(partes).toString("utf8");
      try {
        ok(texto ? JSON.parse(texto) : null);
      } catch {
        ok(texto);
      }
    });
  });
}

/**
 * Sobe o stub. Devolve { url, chamadas, fechar }.
 * @param {{ porta?: number, hosts?: string[], fixtures?: ReturnType<typeof carregarFixtures> }} opcoes
 */
export async function criarStub({ porta = 0, hosts = ["127.0.0.1"], fixtures = carregarFixtures() } = {}) {
  const chamadas = [];
  const programadas = [];

  const tratar = async (req, res) => {
    const responder = (status, corpo) => {
      res.writeHead(status, { "Content-Type": "application/json", "X-Request-Id": `stub-${chamadas.length}` });
      res.end(corpo === undefined ? "" : JSON.stringify(corpo));
    };
    const u = new URL(req.url, "http://stub");
    const corpo = await lerCorpo(req);

    if (u.pathname === "/__saude") return responder(200, { ok: true });
    if (u.pathname === "/__calls") {
      if (req.method === "DELETE") {
        chamadas.length = 0;
        return responder(204);
      }
      const filtro = u.searchParams.get("integracao");
      return responder(200, filtro ? chamadas.filter((c) => c.integracao === filtro) : chamadas);
    }
    if (u.pathname === "/__programar" && req.method === "POST") {
      const p = corpo ?? {};
      if (!INTEGRACOES.includes(p.integracao) || !p.metodo || !p.caminho) {
        return responder(400, { erro: "esperado { integracao, metodo, caminho, status?, corpo?, vezes? }" });
      }
      programadas.push({ ...p, re: new RegExp(p.caminho), vezes: p.vezes ?? 1 });
      return responder(201, { programadas: programadas.length });
    }

    const [, integracao, ...resto] = u.pathname.split("/");
    if (!INTEGRACOES.includes(integracao)) return responder(404, { erro: `integração desconhecida: ${integracao}` });
    const caminho = `/${resto.join("/")}`;
    const { cabecalhos, query } = mascarar(req.headers, req.url);
    chamadas.push({ integracao, metodo: req.method, caminho, query, cabecalhos, corpo, em: new Date().toISOString() });

    const i = programadas.findIndex((p) => p.integracao === integracao && p.metodo === req.method && p.re.test(caminho));
    if (i >= 0) {
      const p = programadas[i];
      if (--p.vezes <= 0) programadas.splice(i, 1);
      return responder(p.status ?? 200, p.corpo);
    }
    const rota = fixtures.find((r) => r.integracao === integracao && r.metodo === req.method && r.re.test(caminho));
    if (!rota) return responder(501, { erro: `stub sem fixture para ${integracao} ${req.method} ${caminho}` });
    return responder(rota.status, rota.corpo);
  };

  const servidores = [];
  let portaReal = porta;
  for (const host of hosts) {
    const srv = createServer((req, res) => {
      tratar(req, res).catch((e) => {
        res.writeHead(500);
        res.end(String(e));
      });
    });
    await new Promise((ok, falha) => {
      srv.once("error", falha);
      srv.listen(portaReal, host, ok);
    });
    portaReal = srv.address().port; // os outros hosts usam a mesma porta
    servidores.push(srv);
  }
  return {
    url: `http://${hosts[0]}:${portaReal}`,
    porta: portaReal,
    chamadas,
    // closeAllConnections: sem isto o close() espera o keep-alive do cliente expirar (~90 s no Deno).
    fechar: () =>
      Promise.all(
        servidores.map(
          (s) =>
            new Promise((ok) => {
              s.close(ok);
              s.closeAllConnections?.();
            }),
        ),
      ),
  };
}

async function main() {
  const argv = process.argv.slice(2);
  const arg = (nome, padrao) => (argv.includes(nome) ? argv[argv.indexOf(nome) + 1] : padrao);
  const hosts = arg("--host", "127.0.0.1").split(",").filter(Boolean);
  // Só loopback ou o IP de uma interface do Docker (docker0/br-*): o stub nunca escuta na rede da VM.
  // (Faixa 172.16/12 não basta: em outra máquina ela pode ser a LAN.)
  // `ip -o addr` e não os.networkInterfaces(): o Node omite a ponte do Docker quando ela está DOWN
  // (docker0 sem container), e é justamente o endereço que o host-gateway dos containers usa.
  const { execFileSync } = await import("node:child_process");
  let linhas = "";
  if (!process.env.SL_STUB_CONTAINER) try {
    linhas = execFileSync("ip", ["-o", "addr", "show"], { encoding: "utf8" });
  } catch {
    /* sem `ip`: só loopback */
  }
  const doDocker = new Set(
    linhas
      .split("\n")
      .map((l) => /^\d+:\s+(\S+)\s+inet6?\s+([^/\s]+)/.exec(l))
      .filter((m) => m && /^(docker\d+|br-[0-9a-f]+)$/.test(m[1]))
      .map((m) => m[2]),
  );
  // Dentro do container do stub (scripts/sl/stub-container.sh), 0.0.0.0 é a interface do container.
  const emContainer = process.env.SL_STUB_CONTAINER === "1";
  for (const h of hosts) {
    if (!(emContainer && h === "0.0.0.0") && !/^(127\.|::1$|localhost$)/.test(h) && !doDocker.has(h)) {
      console.error(`✗ host ${h} recusado: só loopback ou o IP de uma interface do Docker (${[...doDocker].join(", ") || "nenhuma"})`);
      process.exit(2);
    }
  }
  const stub = await criarStub({ porta: Number(arg("--porta", "57490")), hosts });
  console.log(`stub das integrações em ${hosts.map((h) => `http://${h}:${stub.porta}`).join(" e ")} — GET /__calls`);
}

if (process.argv[1] && import.meta.url === `file://${process.argv[1]}`) main();
