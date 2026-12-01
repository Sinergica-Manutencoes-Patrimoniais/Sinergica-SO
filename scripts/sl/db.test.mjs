// E00-S37 — decisões do nível b sem Docker: o que é migration nova, quando a referência pode ser
// reaproveitada, que pgTAP roda. A contraprova com banco de verdade está no PR (view sem coluna,
// ação fora do front, GRANT que quebra pgTAP).
import assert from "node:assert/strict";
import test from "node:test";
import { chaveReferencia, classificarMigrations, escolherBase, isolarConfig, lerLsTree, objetosTocados, selecionarTestes } from "./db.mjs";

const mapa = (...pares) => new Map(pares);

test("lerLsTree lê só as .sql", () => {
  const m = lerLsTree("100644 blob aaa\t0001_E00-S01_x.sql\n100644 blob bbb\tLEIAME.md\n");
  assert.deepEqual([...m], [["0001_E00-S01_x.sql", "aaa"]]);
});

test("classificarMigrations separa nova, alterada (editou migration aplicada) e removida (renumerou)", () => {
  const main = mapa(["0001_a.sql", "h1"], ["0002_b.sql", "h2"], ["0003_c.sql", "h3"]);
  const mesclada = mapa(["0001_a.sql", "h1"], ["0002_b.sql", "EDITADA"], ["0004_d.sql", "h4"]);
  assert.deepEqual(classificarMigrations(main, mesclada), { novas: ["0004_d.sql"], alteradas: ["0002_b.sql"], removidas: ["0003_c.sql"] });
});

test("chave da referência muda com o conteúdo de qualquer migration, a CLI ou a imagem", () => {
  const m = mapa(["0001_a.sql", "h1"]);
  const k = chaveReferencia(m, "2.114.0", "17.6.1.141");
  assert.equal(k, chaveReferencia(mapa(["0001_a.sql", "h1"]), "2.114.0", "17.6.1.141"));
  assert.notEqual(k, chaveReferencia(mapa(["0001_a.sql", "h2"]), "2.114.0", "17.6.1.141"));
  assert.notEqual(k, chaveReferencia(m, "2.115.0", "17.6.1.141"));
  assert.notEqual(k, chaveReferencia(m, "2.114.0", "17.6.1.158"));
});

test("escolherBase: a main só acrescentou migrations → parte da referência anterior mais completa", () => {
  const alvo = { cli: "c", imagem: "i", migrations: mapa(["0001_a.sql", "h1"], ["0002_b.sql", "h2"], ["0003_c.sql", "h3"]) };
  const velha = { chave: "v", cli: "c", imagem: "i", migrations: [["0001_a.sql", "h1"]] };
  const media = { chave: "m", cli: "c", imagem: "i", migrations: [["0001_a.sql", "h1"], ["0002_b.sql", "h2"]] };
  assert.equal(escolherBase(alvo, [velha, media]).chave, "m");
});

test("escolherBase recusa referência com migration editada, com buraco preenchido depois, ou de outra CLI", () => {
  const alvo = { cli: "c", imagem: "i", migrations: mapa(["0001_a.sql", "h1"], ["0002_b.sql", "h2"], ["0003_c.sql", "h3"]) };
  assert.equal(escolherBase(alvo, [{ cli: "c", imagem: "i", migrations: [["0001_a.sql", "OUTRO"]] }]), null);
  // a referência tem 0001 e 0003; a main ganhou 0002 ANTES da última dela → não dá para aplicar só o delta
  assert.equal(escolherBase(alvo, [{ cli: "c", imagem: "i", migrations: [["0001_a.sql", "h1"], ["0003_c.sql", "h3"]] }]), null);
  assert.equal(escolherBase(alvo, [{ cli: "OUTRA", imagem: "i", migrations: [["0001_a.sql", "h1"]] }]), null);
});

test("objetosTocados pega view, função, tabela alterada, policy e GRANT/REVOKE, ignora comentário", () => {
  const sql = `-- create table public.nao_conta (id int);
create or replace view comercial.portal_propostas as select 1;
create or replace function config.sso_autorizar_acao(text) returns boolean language sql as $$ select true $$;
alter table if exists pcm.ordens_servico add column x int;
create policy "p_leitura" on financeiro.lancamentos for select using (true);
grant execute on function pcm.sso_classificar_retorno_campo_manual(uuid) to authenticated;
revoke all on all tables in schema pcm from anon;`;
  assert.deepEqual(objetosTocados(sql), ["lancamentos", "ordens_servico", "portal_propostas", "sso_autorizar_acao", "sso_classificar_retorno_campo_manual"]);
});

test("selecionarTestes: tocados pela branch + os que citam um objeto tocado (palavra inteira)", () => {
  const testes = mapa(
    ["a.test.sql", "select has_function('config','sso_autorizar_acao');"],
    ["b.test.sql", "select ok(true); -- sso_autorizar_acao_v2 não conta"],
    ["c.test.sql", "select 1;"],
  );
  assert.deepEqual(selecionarTestes(testes, { tocados: ["c.test.sql", "sumiu.test.sql"], objetos: ["sso_autorizar_acao"] }), ["a.test.sql", "c.test.sql"]);
  assert.deepEqual(selecionarTestes(testes, { tocados: [], objetos: [] }), []);
});

test("isolarConfig troca project_id e desloca as portas (não briga com a pilha padrão)", () => {
  const toml = 'project_id = "Sinergica-SO"\n[api]\nport = 55321\n[db]\nport = 55322\nshadow_port = 55320\n[edge_runtime]\ninspector_port = 8083\n';
  const r = isolarConfig(toml, "sl-b-sinergica");
  assert.match(r, /project_id = "sl-b-sinergica"/);
  assert.match(r, /port = 57322/);
  assert.match(r, /shadow_port = 57320/);
  assert.match(r, /inspector_port = 10083/);
});
