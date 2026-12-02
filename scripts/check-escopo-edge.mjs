#!/usr/bin/env node
// E00-S46 F6 (ADR-1713) — escopo por Cliente nas Edge Functions que agem em nome do usuário com
// service_role (contornando o RLS).
//
// Toda Edge Function que autentica um usuário (requireAuth / auth.getUser) E usa a chave de serviço
// precisa: (a) chamar exigirEscopoCliente(db, userId, tipo, id) antes do primeiro acesso a dado pela
// chave de serviço, com o userId do requireAuth; ou (b) estar classificada em CLASSIFICADAS com o
// motivo (autoriza por RPC com o JWT do usuário, personifica o usuário numa RPC *_servico com guarda
// por Cliente, não toca dado de Cliente, ou fica fora por decisão do dono). Função nova sem uma das
// duas falha aqui.
//
// Uso: node scripts/check-escopo-edge.mjs
import { readdir, readFile } from "node:fs/promises";
import { join } from "node:path";
import { fileURLToPath } from "node:url";

/** Funções que chamam a guarda: tipo, argumento e o primeiro acesso que a guarda tem de anteceder. */
export const GUARDADAS = {
  "pmoc-generate-pdf": { tipo: "pmoc_record", arg: "recordId", primeiroAcesso: '.from("pmoc_records")' },
  "pcm-preventivas-confirmar": { tipo: "ocorrencia_preventiva", arg: "input.ocorrenciaId", primeiroAcesso: "preventiva_auvo_contrato" },
  "pcm-preventivas-enviar-backlog": { tipo: "avaliacao_preventiva", arg: "input.avaliacaoId", primeiroAcesso: '.from("achados_preventivos")' },
  "pcm-preventivas-validar-auvo": { tipo: "cliente", arg: "input.clienteId", primeiroAcesso: "preventiva_auvo_contrato" },
  "financeiro-cobranca-emitir": { tipo: "lancamento", arg: "lancamentoId", primeiroAcesso: '.from("lancamentos")' },
  "pcm-auvo-open-task": { tipo: "os", arg: "input.osId", primeiroAcesso: '.from("ordens_servico")' },
  "pcm-auvo-sync-all": { tipo: "global", arg: "null", primeiroAcesso: "criarRun(db, userId)" },
  "config-gerenciar-usuario": { tipo: "cliente", arg: "input.clienteId", primeiroAcesso: '.from("usuario_cliente")' },
};

const RPC_USUARIO = "autoriza por RPC chamada com o JWT do usuário (escopada no banco, F0–F5); a chave de serviço só assina/baixa o objeto já autorizado";
const SERVICO = "chama RPC *_servico que personifica o usuário e autoriza por capacidade no Cliente (sso_autorizar_acao); escopo implícito e, desde a 1942, a personificação não é sessão de sistema";
const SEM_CLIENTE = "não toca dado de Cliente";
const FORA = "fora do escopo por Cliente por decisão do dono";

/** Funções com usuário + chave de serviço que NÃO chamam a guarda, com o motivo. */
export const CLASSIFICADAS = {
  "despesa-visita-comprovante-seguro": RPC_USUARIO,
  "despesa-visita-comprovante-historico": RPC_USUARIO,
  "pcm-documento-levantamento-seguro": RPC_USUARIO,
  "pcm-documento-staging-ativo-seguro": RPC_USUARIO,
  "pcm-evidencia-material-segura": RPC_USUARIO,
  "pcm-evidencia-material-verificar": RPC_USUARIO,
  "pcm-foto-levantamento-segura": RPC_USUARIO,
  "pcm-foto-staging-grupo-segura": RPC_USUARIO,
  "revisao-anexo-os-seguro": RPC_USUARIO,
  "financeiro-comprovante-seguro": RPC_USUARIO,
  "despesa-visita-comprovante-digest": SERVICO,
  "despesa-visita-comprovante-historico-unificado": SERVICO,
  "despesa-visita-comprovante-unificado": SERVICO,
  "faturavel-comprovante-seguro": SERVICO,
  "pcm-comprovante-ingestao": SERVICO,
  "pcm-documento-localizacao-atualizada-seguro": SERVICO,
  "pcm-evidencia-resposta-segura": SERVICO,
  "pcm-foto-cadastral-grupo-segura": SERVICO,
  "pcm-foto-equipamento-segura": SERVICO,
  "pcm-foto-grupo-segura": SERVICO,
  "pcm-foto-ingestao-leitura-segura": SERVICO,
  "pcm-foto-ingestao-segura": SERVICO,
  "pcm-foto-localizacao-atualizada-segura": SERVICO,
  "pcm-foto-retorno-segura": SERVICO,
  "pcm-foto-staging-ativo-segura": SERVICO,
  "pcm-foto-verificada-grupo-segura": SERVICO,
  "pcm-ingestao-foto-cadastral-grupo": SERVICO,
  "portal-anexo-os-seguro": "Portal do síndico: RPC *_servico presa a config.usuario_cliente",
  "portal-anexo-proprio-seguro": "Portal do síndico: RPC *_servico presa a config.usuario_cliente",
  "pcm-auvo-ferramenta-alocacao": `${SEM_CLIENTE} (alocação de ferramenta a funcionário)`,
  "pcm-auvo-users-create": `${SEM_CLIENTE} (cadastro de funcionário/técnico)`,
  "pcm-os-gerar-titulo": `${SEM_CLIENTE} (gera título a partir do texto recebido; lê só a configuração da integração)`,
  "evolution-configurar": `${FORA} (Atendimento; só superadmin)`,
  "atendimento-meta": `${FORA} (Atendimento)`,
  "atendimento-whatsapp-envio": `${FORA} (Atendimento)`,
  "marketing-sincronizar-meta": "Marketing: pergunta ao dono para a F8 (ADR-1713); sincroniza contas de anúncio, sem dado de Cliente",
};

const USUARIO = /requireAuth\(|auth\.getUser\(/;
const SERVICO_RE = /getSupabaseServiceKey|SUPABASE_SERVICE_ROLE_KEY|SUPABASE_SECRET_KEYS/;

/** Analisa as fontes de uma função; devolve a lista de erros (vazia = ok). */
export function analisarFuncao(nome, fontes) {
  const erros = [];
  const tudo = fontes.join("\n");
  if (!(USUARIO.test(tudo) && SERVICO_RE.test(tudo))) return erros;
  const guarda = GUARDADAS[nome];
  if (guarda) {
    const index = fontes.find((f) => f.includes("exigirEscopoCliente(")) ?? "";
    const pos = index.indexOf("exigirEscopoCliente(");
    if (pos < 0) return [`${nome}: devia chamar exigirEscopoCliente e não chama`];
    const trecho = index.slice(pos, index.indexOf(";", pos));
    if (!trecho.includes(`"${guarda.tipo}"`) || !trecho.includes(guarda.arg) || !trecho.includes("userId")) {
      erros.push(`${nome}: guarda com argumentos inesperados: ${trecho}`);
    }
    const acesso = index.indexOf(guarda.primeiroAcesso);
    if (acesso < 0 || acesso < pos) erros.push(`${nome}: o primeiro acesso (${guarda.primeiroAcesso}) vem antes da guarda`);
    if (!/const\s*\{\s*userId\s*\}\s*=\s*await\s+requireAuth\(req\)/.test(index)) {
      erros.push(`${nome}: o usuário da guarda não vem do requireAuth`);
    }
    return erros;
  }
  if (tudo.includes("exigirEscopoCliente(")) {
    return [`${nome}: chama exigirEscopoCliente mas não está em GUARDADAS (registre tipo e primeiro acesso)`];
  }
  if (!CLASSIFICADAS[nome]) {
    erros.push(`${nome}: autentica usuário e usa service_role sem exigirEscopoCliente nem classificação (E00-S46 F6, ADR-1713)`);
  }
  return erros;
}

async function principal() {
  const raiz = fileURLToPath(new URL("../supabase/functions/", import.meta.url));
  const erros = [];
  const vistas = new Set();
  for (const dir of (await readdir(raiz, { withFileTypes: true })).filter((d) => d.isDirectory() && !d.name.startsWith("_"))) {
    const arquivos = (await readdir(join(raiz, dir.name))).filter((n) => n.endsWith(".ts") && !n.includes(".test."));
    const fontes = await Promise.all(arquivos.map((n) => readFile(join(raiz, dir.name, n), "utf8")));
    vistas.add(dir.name);
    erros.push(...analisarFuncao(dir.name, fontes));
  }
  for (const nome of [...Object.keys(GUARDADAS), ...Object.keys(CLASSIFICADAS)]) {
    if (!vistas.has(nome)) erros.push(`${nome}: listada no check mas a função não existe mais (retire da lista)`);
  }
  if (erros.length) {
    console.error(`✗ Escopo por Cliente nas Edge Functions (E00-S46 F6):\n  • ${erros.join("\n  • ")}`);
    process.exit(1);
  }
  console.log(`✓ Escopo por Cliente nas Edge Functions: ${Object.keys(GUARDADAS).length} com guarda, ${Object.keys(CLASSIFICADAS).length} classificadas.`);
}

if (process.argv[1] && fileURLToPath(import.meta.url) === process.argv[1]) await principal();
