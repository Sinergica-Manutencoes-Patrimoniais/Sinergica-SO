import { useRef, useState } from "react";
import { flagLigada } from "../../../../config/flags-sso";
import { supabase } from "../../../../lib/supabase-client";
import { centavosParaEntradaReais, valorReaisParaCentavos } from "../../domain/valor-em-reais";
import {
  type PrepararOrcamento,
  supabaseOrcamentoOperacionalAdapter,
  validarPrepararOrcamento,
} from "../../infrastructure/supabase-orcamento-operacional-adapter";
import { PrepararParcelas } from "./PrepararParcelas";

const converterValor = (valor: string) =>
  valorReaisParaCentavos(valor, undefined, { arredondar: true });

type Props = {
  usuario: string;
  cliente: string;
  propostaId: string;
  propostaRevisao: number;
  listaId: string;
  listaRevisao: number;
  permitirEdicao: boolean;
  aoSalvar: () => void;
};
/** A RPC permanece sem EXECUTE para papéis de aplicação até a revisão. */
export function PrepararOrcamentoOperacional(props: Props) {
  const [modoRecuperacao, setModoRecuperacao] = useState<"manual" | "parcelas" | null>(null);
  const [, atualizar] = useState(0);
  let manualPendente: boolean;
  let parcelasPendentes: boolean;
  try {
    manualPendente =
      sessionStorage.getItem(
        `sso-composicao-orcamento:${JSON.stringify([props.usuario, props.cliente, props.propostaId])}`,
      ) !== null;
    parcelasPendentes =
      sessionStorage.getItem(
        `sso-composicao-parcelas:${JSON.stringify([props.usuario, props.cliente, props.propostaId])}`,
      ) !== null;
  } catch {
    return (
      <p role="alert">
        Não foi possível conferir operações pendentes. Procure suporte antes de criar outra
        composição.
      </p>
    );
  }
  const aoSalvar = () => {
    setModoRecuperacao(null);
    atualizar((v) => v + 1);
    props.aoSalvar();
  };
  if (manualPendente && parcelasPendentes && !modoRecuperacao)
    return (
      <section aria-label="Recuperação de composições">
        <p role="alert">
          Existem tentativas pendentes nos dois modos de composição. Confira e reconcilie uma por
          vez; não crie outra até resolver ambas.
        </p>
        <button type="button" onClick={() => setModoRecuperacao("manual")}>
          Conferir tentativa manual
        </button>
        <button type="button" onClick={() => setModoRecuperacao("parcelas")}>
          Conferir tentativa por parcelas
        </button>
      </section>
    );
  if (parcelasPendentes && (!manualPendente || modoRecuperacao === "parcelas"))
    return <PrepararParcelas {...props} aoSalvar={aoSalvar} />;
  if (manualPendente && (!parcelasPendentes || modoRecuperacao === "manual"))
    return (
      <Conteudo
        key={JSON.stringify([props.usuario, props.cliente, props.propostaId, props.listaId])}
        {...props}
        aoSalvar={aoSalvar}
      />
    );
  if (flagLigada("VITE_SSO_ORCAMENTO_PARCELAS_ENABLED"))
    return <PrepararParcelas {...props} aoSalvar={aoSalvar} />;
  return (
    <Conteudo
      key={JSON.stringify([
        props.usuario,
        props.cliente,
        props.propostaId,
        props.propostaRevisao,
        props.listaId,
        props.listaRevisao,
      ])}
      {...props}
      aoSalvar={aoSalvar}
    />
  );
}
function Conteudo({
  usuario,
  cliente,
  propostaId,
  propostaRevisao,
  listaId,
  listaRevisao,
  permitirEdicao,
  aoSalvar,
}: Props) {
  const chave = `sso-composicao-orcamento:${JSON.stringify([usuario, cliente, propostaId])}`;
  const [descricao, setDescricao] = useState("");
  const [custo, setCusto] = useState("");
  const [adicional, setAdicional] = useState("0");
  const [fator, setFator] = useState("1.5");
  const [preco, setPreco] = useState("");
  const [pendente, setPendente] = useState<PrepararOrcamento | "invalido" | null>(() => {
    try {
      const salvo = sessionStorage.getItem(chave);
      if (!salvo) return null;
      const pedido = validarPrepararOrcamento(JSON.parse(salvo));
      return pedido.propostaId === propostaId && pedido.listaId === listaId ? pedido : "invalido";
    } catch {
      return "invalido";
    }
  });
  const [erro, setErro] = useState("");
  const [ocupado, setOcupado] = useState(false);
  const enviando = useRef(false);
  const custoCentavos = converterValor(custo);
  const adicionalCentavos = converterValor(adicional);
  const precoCentavos = converterValor(preco);
  // Mesma fórmula positiva em centavos do servidor; prévia não substitui validação/piso da RPC.
  function calcularSugestao(): string | null {
    if (
      custoCentavos === null ||
      adicionalCentavos === null ||
      !/^\d{1,3}(?:\.\d{1,4})?$/.test(fator)
    )
      return null;
    const [inteiro = "0", frac = ""] = fator.split(".");
    const multiplicador = BigInt(inteiro) * 10000n + BigInt(frac.padEnd(4, "0"));
    if (multiplicador < 10000n || multiplicador > 1000000n) return null;
    const aquisicao = BigInt(custoCentavos);
    const operacional = BigInt(adicionalCentavos);
    const sugerido = (aquisicao * multiplicador + 5000n) / 10000n + operacional;
    return sugerido <= 1000000000000n ? sugerido.toString() : null;
  }
  const sugestao = calcularSugestao();
  const formatoReal = (centavos: string | number) =>
    new Intl.NumberFormat("pt-BR", { style: "currency", currency: "BRL" }).format(
      Number(centavos) / 100,
    );
  async function enviar(comando: PrepararOrcamento) {
    if (enviando.current) return;
    try {
      if (sessionStorage.getItem(chave) !== JSON.stringify(comando))
        throw new Error("Tentativa divergente.");
    } catch {
      setErro("Tentativa local alterada ou indisponível. Procure suporte antes de repetir.");
      return;
    }
    enviando.current = true;
    setOcupado(true);
    setErro("");
    try {
      const antes = await supabase.auth.getUser();
      if (
        antes.error ||
        antes.data.user?.id !== usuario ||
        sessionStorage.getItem(chave) !== JSON.stringify(comando)
      )
        throw new Error("Sessão ou tentativa alterada.");
      await supabaseOrcamentoOperacionalAdapter.preparar(comando);
      const depois = await supabase.auth.getUser();
      if (depois.error || depois.data.user?.id !== usuario) throw new Error("Sessão alterada.");
      if (sessionStorage.getItem(chave) !== JSON.stringify(comando))
        throw new Error("Tentativa local divergente.");
      sessionStorage.removeItem(chave);
      setPendente(null);
      aoSalvar();
    } catch {
      setErro(
        "Não foi possível confirmar. Tente novamente com os mesmos dados; não feche esta tela até conferir a operação.",
      );
    } finally {
      enviando.current = false;
      setOcupado(false);
    }
  }
  function iniciar() {
    if (!permitirEdicao || pendente || enviando.current) return;
    try {
      if (
        custoCentavos === null ||
        adicionalCentavos === null ||
        precoCentavos === null ||
        !fator.trim()
      )
        throw new Error("Valores obrigatórios em reais.");
      const comando = validarPrepararOrcamento({
        requestId: crypto.randomUUID(),
        propostaId,
        expectedRevision: propostaRevisao,
        listaId,
        listaRevision: listaRevisao,
        descricao,
        custoAquisicaoCentavos: custoCentavos,
        custosOperacionaisCentavos: adicionalCentavos,
        fator: Number(fator),
        precoCentavos,
      });
      if (sessionStorage.getItem(chave)) throw new Error("Tentativa anterior pendente.");
      sessionStorage.setItem(chave, JSON.stringify(comando));
      setPendente(comando);
      void enviar(comando);
    } catch {
      setErro("Confira descrição, fator e valores em reais (por exemplo, 1.234,56).");
    }
  }
  if (!permitirEdicao && !pendente) return null;
  return (
    <section aria-label="Preparar orçamento operacional">
      <p>Composição interna. Esta etapa não envia proposta, cria OS nem gera cobrança.</p>
      {erro && <p role="alert">{erro}</p>}
      {pendente === "invalido" ? (
        <p role="alert">
          Tentativa local ilegível ou divergente; procure suporte antes de criar outra.
        </p>
      ) : pendente ? (
        <div>
          <p>
            Resultado anterior não confirmado. Repita a mesma tentativa; não crie outra composição.
            O servidor revalida sua autorização e somente retorna a operação anterior se ela foi
            registrada.
          </p>
          <button type="button" disabled={ocupado} onClick={() => void enviar(pendente)}>
            Tentar salvar novamente
          </button>
        </div>
      ) : (
        <form
          onSubmit={(e) => {
            e.preventDefault();
            iniciar();
          }}
        >
          <label>
            Descrição do fornecimento
            <textarea
              required
              maxLength={4000}
              value={descricao}
              onChange={(e) => setDescricao(e.target.value)}
            />
          </label>
          <label>
            Custo de aquisição em reais
            <input
              type="text"
              inputMode="decimal"
              maxLength={24}
              required
              value={custo}
              onChange={(e) => setCusto(e.target.value)}
            />
          </label>
          <label>
            Custos operacionais em reais
            <input
              type="text"
              inputMode="decimal"
              maxLength={24}
              required
              value={adicional}
              onChange={(e) => setAdicional(e.target.value)}
            />
          </label>
          <label>
            Fator de preço
            <input
              type="number"
              min="1"
              max="100"
              step="0.0001"
              required
              value={fator}
              onChange={(e) => setFator(e.target.value)}
            />
          </label>
          <label>
            Preço de venda em reais
            <input
              type="text"
              inputMode="decimal"
              maxLength={24}
              required
              value={preco}
              onChange={(e) => setPreco(e.target.value)}
            />
          </label>
          <p>
            Use vírgula para os centavos, por exemplo 1.234,56. Valores com mais casas decimais
            serão arredondados.
          </p>
          {sugestao !== null && (
            <p>
              Preço sugerido: {formatoReal(sugestao)}. O servidor valida o piso e a autorização.
            </p>
          )}
          <button
            type="button"
            disabled={sugestao === null || ocupado}
            onClick={() => {
              if (sugestao !== null) setPreco(centavosParaEntradaReais(sugestao));
            }}
          >
            Usar preço sugerido
          </button>
          {precoCentavos !== null && <p>Preço de venda informado: {formatoReal(precoCentavos)}.</p>}
          <button type="submit" disabled={ocupado}>
            Salvar composição
          </button>
        </form>
      )}
    </section>
  );
}
