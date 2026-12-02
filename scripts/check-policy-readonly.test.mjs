// E00-S43 — contraprova do lint: o caso de 12/11 (076cbdba) é pego; o que não roda em GET, não.
import assert from "node:assert/strict";
import test from "node:test";
import { aplicarMigration, analisar, avaliadaEmLeitura } from "./check-policy-readonly.mjs";

const estado = () => ({ funcoes: new Map(), policies: new Map() });
const rodar = (...migrations) => {
  const e = estado();
  migrations.forEach((sql, i) => aplicarMigration(e, sql, `m${i}.sql`));
  return analisar(e);
};

const GATE_COM_TRAVA = `create function config.gate_ativo() returns boolean language plpgsql volatile as $$
declare v boolean; begin select habilitado into v from config.gate where id for share nowait; return v; end $$;`;
const PERMITE = `create function config.permite(p uuid) returns boolean language plpgsql as $$
begin if not config.gate_ativo() then return true; end if; return p is not null; end $$;`;
const POLICY = `create policy "eq_select" on pcm.equipamentos as restrictive for select to authenticated using (config.permite(client_id));`;

test("o caso 1809: policy de SELECT → função → gate com FOR SHARE é pego, com a cadeia", () => {
  const a = rodar(GATE_COM_TRAVA + PERMITE + POLICY);
  assert.equal(a.length, 1);
  assert.deepEqual(a[0].cadeia, ["config.permite", "config.gate_ativo"]);
});

test("a correção de 076cbdba (create or replace sem FOR SHARE numa migration posterior) limpa o achado", () => {
  const corrigido = `create or replace function config.gate_ativo() returns boolean language plpgsql stable as $$
  begin return (select habilitado from config.gate where id); end $$;`;
  assert.deepEqual(rodar(GATE_COM_TRAVA + PERMITE + POLICY, corrigido), []);
});

test("policy removida depois (drop policy) não conta; policy de INSERT não roda em GET", () => {
  assert.deepEqual(rodar(GATE_COM_TRAVA + PERMITE + POLICY, 'drop policy if exists "eq_select" on pcm.equipamentos;'), []);
  const insert = `create policy up on storage.objects for insert to authenticated with check (config.permite(null));`;
  assert.deepEqual(rodar(GATE_COM_TRAVA + PERMITE + insert), []);
});

test("policy sem FOR (= ALL) e FOR ALL rodam em GET; FOR UPDATE do comando não é confundido com trava", () => {
  assert.equal(avaliadaEmLeitura(" to authenticated using (x())"), true);
  assert.equal(avaliadaEmLeitura(" for all using (x())"), true);
  assert.equal(avaliadaEmLeitura(" for update using (x())"), false);
});

test("FOR UPDATE só em comentário ou em função que a policy não chama não é achado", () => {
  const comentada = `create function config.g() returns boolean language sql as $$ select true -- for update
  $$;`;
  const solta = `create function config.h() returns void language plpgsql as $$ begin perform 1 from t for update; end $$;`;
  const pol = `create policy p on pcm.t for select using (config.g());`;
  assert.deepEqual(rodar(comentada + solta + pol), []);
});
