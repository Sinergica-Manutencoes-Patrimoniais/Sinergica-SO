import { type FormEvent, type ReactNode, useState } from "react";
import { flagLigada } from "../../../../config/flags-sso";
import {
  type ContextoItensMateriais,
  useItensMateriais,
  useOperarItensMateriais,
} from "../../application/itens-materiais-queries";
import type { EdicaoMateriais } from "../../domain/edicao-materiais";
import {
  type ComandoItensMateriais,
  type ItemMaterial,
  motivoExcecao,
  situacaoInformada,
  supabaseItensMateriaisAdapter,
  validarComandoItens,
} from "../../infrastructure/supabase-itens-materiais-adapter";
import { EditorMateriais } from "./EditorMateriais";
import { rotuloEstadoListaMaterial } from "./ResumoListaMaterial";

type Operacao =
  | "disponibilidade"
  | "conferencia"
  | "excecao"
  | "aquisicao"
  | "dispensa"
  | "conclusao";
type Acao = Pick<ComandoItensMateriais, "operacao" | "dados">;
type Props = ContextoItensMateriais & {
  estado: string;
  revisaoLista: number;
  responsavel: "cliente" | "sinergica";
  textoOriginal: string;
  children: (adotada: boolean, itens?: ItemMaterial[], revisao?: number) => ReactNode;
};

const rotulosCampo = {
  recebido: "Recebido",
  faltante: "Faltante",
  parcial: "Parcial",
  errado: "Incorreto",
};

function mensagemFalha(falha: unknown): string {
  const codigo = falha && typeof falha === "object" && "code" in falha ? falha.code : "";
  if (codigo === "42501") return "Você não tem acesso a esta lista de materiais.";
  if (codigo === "55000") return "A operação por item está temporariamente indisponível.";
  if (codigo === "40001") return "A lista mudou. Confira a revisão atual antes de registrar.";
  const mensagem = falha && typeof falha === "object" && "message" in falha ? falha.message : "";
  switch (mensagem) {
    case "confirme_linhas_antes_da_adocao":
      return "Organize e salve as linhas antes de ativar a situação por item.";
    case "quantidade_adquirida_invalida":
      return "Use uma quantidade entre zero e a quantidade requerida do item.";
    case "correcao_aquisicao_exige_motivo":
      return "Descreva o motivo da correção da quantidade adquirida.";
    case "quantidade_exige_reconciliacao":
      return "Faça um novo levantamento antes de alterar uma quantidade com situação registrada.";
    case "aposentar_item_exige_motivo":
      return "Informe o motivo para retirar ou substituir um item com situação registrada.";
    case "novo_levantamento_exige_todos_itens":
      return "Selecione todos os itens para reabrir a lista dispensada.";
    case "linhas_invalidas":
      return "Mantenha pelo menos um item na lista.";
    case "item_material_nao_disponivel":
      return "Conclua somente itens integralmente disponíveis.";
    case "lista_materiais_dispensada":
      return "Registre um novo levantamento para reabrir a lista dispensada.";
    case "item_material_encerrado":
      return "Confira a seleção de itens concluídos ou dispensados.";
    default:
      return "Não foi possível registrar a operação. Confira os dados.";
  }
}

export function OperacaoItensMateriais(props: Props) {
  return flagLigada("VITE_SSO_MATERIAIS_POR_ITEM_ENABLED") ? (
    <Conteudo {...props} />
  ) : (
    props.children(false)
  );
}

function Conteudo({
  children,
  estado,
  revisaoLista,
  responsavel,
  textoOriginal,
  ...contexto
}: Props) {
  const consulta = useItensMateriais(contexto, revisaoLista, supabaseItensMateriaisAdapter);
  const { operacao, atualizar } = useOperarItensMateriais(contexto, supabaseItensMateriaisAdapter);
  const [erro, setErro] = useState("");
  const [pendente, setPendente] = useState<ComandoItensMateriais | null>(null);
  const [editando, setEditando] = useState(false);
  const [motivoEdicao, setMotivoEdicao] = useState("");
  const dados = consulta.data;
  if (consulta.isPending) return <output>Consultando situação por item…</output>;
  if (consulta.isError || !dados)
    return (
      <p role="alert">
        Não foi possível consultar os itens.{" "}
        <button type="button" onClick={() => void consulta.refetch()}>
          Tentar novamente
        </button>
      </p>
    );

  async function enviar(comando: ComandoItensMateriais) {
    if (operacao.isPending) return;
    setErro("");
    setPendente(comando);
    try {
      await operacao.mutateAsync(comando);
      setPendente(null);
      setEditando(false);
      setMotivoEdicao("");
    } catch (falha) {
      const codigo = falha && typeof falha === "object" && "code" in falha ? falha.code : null;
      if (typeof codigo === "string" && /^(22|23|42|55000|40001)/.test(codigo)) {
        setPendente(null);
        if (codigo === "40001" || codigo === "42501" || codigo === "55000") await atualizar();
        setErro(mensagemFalha(falha));
      } else {
        setErro("Confirmação indisponível. Repita a operação para consultar o mesmo registro.");
      }
      throw falha;
    }
  }

  async function iniciar(acao: Acao) {
    const resultado = await consulta.refetch();
    // O formulário refere-se à revisão e aos itens apresentados antes da confirmação.
    if (
      !resultado.isSuccess ||
      pendente ||
      operacao.isPending ||
      resultado.data.revisao !== dados?.revisao
    ) {
      const texto = "A lista mudou. Confira os itens na revisão atual.";
      setErro(texto);
      throw new Error(texto);
    }
    let comando: ComandoItensMateriais;
    try {
      comando = validarComandoItens({
        requestId: crypto.randomUUID(),
        listaId: contexto.listaId,
        expectedRevision: dados.revisao,
        ...acao,
      });
    } catch (falha) {
      setErro("Confira os campos da operação.");
      throw falha;
    }
    await enviar(comando);
  }

  const somenteLeitura = !dados.habilitada || estado === "concluida";
  const adaptarLinha = ({
    itemId,
    descricao,
    quantidade,
    unidade,
    trechosOriginais,
  }: ItemMaterial) => ({ itemId, descricao, quantidade, unidade, trechosOriginais });
  const inicial: EdicaoMateriais = { textoOriginal, linhas: dados.itens.map(adaptarLinha) };

  return (
    <>
      {dados.adotada && (
        <section aria-label="Situação por item">
          <h3>Situação por item</h3>
          {dados.itens.length === 0 && <p>Nenhum item vigente.</p>}
          <ul>
            {dados.itens.map((item) => (
              <li key={item.itemId}>
                <strong>{item.descricao}</strong> · {rotuloEstadoListaMaterial(item.estado)}
                {item.informacao && (
                  <>
                    {" "}
                    · Informação {responsavel === "cliente" ? "do Cliente" : "da Sinérgica"}:{" "}
                    {rotuloEstadoListaMaterial(item.informacao)}
                  </>
                )}
                {item.campo && <> · Conferência em campo: {rotulosCampo[item.campo]}</>}
                {item.solicitada !== undefined && (
                  <>
                    {" "}
                    · Fornecimento solicitado pelo Cliente
                    {item.solicitada ? `: ${item.solicitada}` : ""}
                  </>
                )}
                {item.adquirida !== null && (
                  <>
                    {" "}
                    · Adquirida: {item.adquirida} de {item.requerida} · Pendente: {item.saldo}{" "}
                    {item.unidade}
                  </>
                )}
              </li>
            ))}
          </ul>
          {!dados.habilitada && <p>Alterações por item estão temporariamente indisponíveis.</p>}
          {!somenteLeitura && (
            <>
              {estado !== "dispensada" && (
                <button type="button" onClick={() => setEditando(!editando)}>
                  {editando ? "Fechar editor de itens" : "Editar itens"}
                </button>
              )}
              {editando ? (
                <>
                  <label>
                    Motivo da edição para retirar ou substituir itens com situação registrada
                    <textarea
                      value={motivoEdicao}
                      maxLength={4000}
                      onChange={(e) => setMotivoEdicao(e.target.value)}
                    />
                  </label>
                  <EditorMateriais
                    contexto={JSON.stringify([contexto.listaId, dados.revisao])}
                    textoOriginal={textoOriginal}
                    edicaoInicial={inicial}
                    salvar={(edicao) =>
                      iniciar({
                        operacao: "editar",
                        dados: {
                          motivo: motivoEdicao.trim() || undefined,
                          linhas: edicao.linhas.map((linha) => ({
                            ...linha,
                            trechosOriginais: [...linha.trechosOriginais],
                            origens: linha.origens ? [...linha.origens] : undefined,
                          })),
                        },
                      })
                    }
                  />
                </>
              ) : (
                <FormularioItens
                  key={dados.revisao}
                  itens={dados.itens}
                  responsavel={responsavel}
                  dispensada={estado === "dispensada"}
                  bloqueada={pendente !== null}
                  registrar={iniciar}
                />
              )}
            </>
          )}
        </section>
      )}
      {erro && <p role="alert">{erro}</p>}
      {pendente && !operacao.isPending && (
        <button
          type="button"
          disabled={operacao.isPending}
          onClick={() => void enviar(pendente).catch(() => {})}
        >
          Repetir a confirmação
        </button>
      )}
      {!dados.adotada && !somenteLeitura && estado !== "dispensada" && !pendente && (
        <section aria-label="Ativação por item">
          <p>
            Organize e salve as linhas antes de ativar. O resumo volta para Levantada e os itens
            começam sem situação registrada. As informações anteriores ficam no histórico.
          </p>
          <button
            type="button"
            onClick={() => void iniciar({ operacao: "adotar", dados: {} }).catch(() => {})}
          >
            Ativar situação por item
          </button>
        </section>
      )}
      {children(
        dados.adotada,
        dados.adotada && dados.habilitada ? dados.itens : undefined,
        dados.revisao,
      )}
    </>
  );
}

function FormularioItens({
  itens,
  responsavel,
  dispensada,
  bloqueada,
  registrar,
}: {
  itens: ItemMaterial[];
  responsavel: Props["responsavel"];
  dispensada: boolean;
  bloqueada: boolean;
  registrar: (acao: Acao) => Promise<void>;
}) {
  const [tipo, setTipo] = useState<Operacao>(dispensada ? "excecao" : "disponibilidade");
  const [selecionados, setSelecionados] = useState<string[]>([]);
  const [situacao, setSituacao] =
    useState<(typeof situacaoInformada.options)[number]>("informada_disponivel");
  const [motivo, setMotivo] = useState<(typeof motivoExcecao.options)[number]>(
    dispensada ? "novo_levantamento" : "faltante",
  );
  const [texto, setTexto] = useState("");
  const [adquirida, setAdquirida] = useState("");
  const [enviando, setEnviando] = useState(false);
  const itensAtivos = itens.filter(
    (i) =>
      i.estado !== "concluida" &&
      (i.estado !== "dispensada" || (tipo === "excecao" && motivo === "novo_levantamento")),
  );
  const alvos = itensAtivos.filter((i) => selecionados.includes(i.itemId));
  const mostraQuantidade =
    tipo === "aquisicao" && alvos.length === 1 && alvos[0]?.requerida != null;
  if (itens.length === 0) return null;

  async function enviar(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    if (enviando || !alvos.length) return;
    const itens = alvos.map((i) => i.itemId);
    const observacao = texto.trim() || undefined;
    setEnviando(true);
    try {
      switch (tipo) {
        case "disponibilidade":
          await registrar({ operacao: tipo, dados: { itens, situacao } });
          break;
        case "excecao":
          await registrar({ operacao: tipo, dados: { itens, motivo, descricao: texto } });
          break;
        case "aquisicao":
          await registrar({
            operacao: tipo,
            dados: {
              itens,
              observacao,
              adquirida: mostraQuantidade ? adquirida.trim() || undefined : undefined,
            },
          });
          break;
        case "dispensa":
          await registrar({ operacao: tipo, dados: { itens, motivo: texto } });
          break;
        default:
          await registrar({ operacao: tipo, dados: { itens, observacao } });
      }
    } catch {
      // O contêiner mantém a operação pendente ou apresenta a recusa.
    } finally {
      setEnviando(false);
    }
  }

  return (
    <form onSubmit={(e) => void enviar(e)}>
      <fieldset disabled={enviando || bloqueada}>
        <legend>Registrar situação por item</legend>
        <label>
          Operação de materiais
          <select
            value={tipo}
            disabled={dispensada}
            onChange={(e) => {
              setTipo(e.target.value as Operacao);
              setTexto("");
              setAdquirida("");
            }}
          >
            <option value="disponibilidade">Informar disponibilidade</option>
            <option value="conferencia">Conferência em campo: recebido</option>
            <option value="excecao">Exceção em campo</option>
            {responsavel === "sinergica" && (
              <option value="aquisicao">Aquisição pela Sinérgica</option>
            )}
            <option value="dispensa">Dispensar itens</option>
            <option value="conclusao">Concluir itens</option>
          </select>
        </label>
        <fieldset>
          <legend>Itens da operação</legend>
          <button type="button" onClick={() => setSelecionados(itensAtivos.map((i) => i.itemId))}>
            Selecionar todos
          </button>
          {itensAtivos.map((item) => (
            <label key={item.itemId}>
              <input
                type="checkbox"
                checked={selecionados.includes(item.itemId)}
                onChange={(e) => {
                  const marcado = e.target.checked;
                  setAdquirida("");
                  setSelecionados((ids) =>
                    marcado ? [...ids, item.itemId] : ids.filter((id) => id !== item.itemId),
                  );
                }}
              />
              {item.descricao}
            </label>
          ))}
        </fieldset>
        {tipo === "disponibilidade" && (
          <label>
            Situação informada
            <select
              value={situacao}
              onChange={(e) => setSituacao(situacaoInformada.parse(e.target.value))}
            >
              <option value="informada_disponivel">Disponível</option>
              <option value="parcial">Parcial</option>
              <option value="indisponivel">Indisponível</option>
            </select>
          </label>
        )}
        {tipo === "excecao" && (
          <label>
            Motivo da exceção
            <select
              value={motivo}
              disabled={dispensada}
              onChange={(e) => setMotivo(motivoExcecao.parse(e.target.value))}
            >
              <option value="faltante">Faltante</option>
              <option value="parcial">Parcial</option>
              <option value="errado">Errado</option>
              <option value="novo_levantamento">Novo levantamento</option>
            </select>
          </label>
        )}
        {tipo === "aquisicao" && !mostraQuantidade && (
          <p>Selecione um item com quantidade requerida para registrar o total adquirido.</p>
        )}
        {mostraQuantidade && (
          <label>
            Quantidade adquirida acumulada
            <input
              inputMode="decimal"
              maxLength={19}
              value={adquirida}
              onChange={(e) => setAdquirida(e.target.value)}
            />
          </label>
        )}
        {tipo !== "disponibilidade" && (
          <label>
            {tipo === "excecao"
              ? "Descrição da exceção"
              : tipo === "dispensa"
                ? "Motivo da dispensa"
                : "Observação"}
            <textarea
              required={tipo === "excecao" || tipo === "dispensa"}
              maxLength={4000}
              value={texto}
              onChange={(e) => setTexto(e.target.value)}
            />
          </label>
        )}
        <button type="submit" disabled={!alvos.length}>
          Registrar situação
        </button>
      </fieldset>
    </form>
  );
}
