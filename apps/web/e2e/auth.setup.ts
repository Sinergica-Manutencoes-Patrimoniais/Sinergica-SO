import { expect, test as setup } from "@playwright/test";

const authFile = "e2e/.auth/user.json";

setup("autentica e salva sessão", async ({ page }) => {
  const email = process.env.SUPABASE_TEST_EMAIL;
  const password = process.env.SUPABASE_TEST_PASSWORD;
  if (!email || !password) {
    throw new Error(
      "SUPABASE_TEST_EMAIL/SUPABASE_TEST_PASSWORD ausentes (ver e2e-infra/README.md)",
    );
  }
  // E00-S31: confere no navegador que o login vai ao Supabase local da trava, não a outro.
  const supabaseUrl = process.env.VITE_SUPABASE_URL as string;
  const loginLocal = page.waitForRequest((r) => r.url().startsWith(`${supabaseUrl}/auth/v1/token`));

  await page.goto("/login");
  await page.locator("#email").fill(email);
  await page.locator("#password").fill(password);
  await page.getByRole("button", { name: "Entrar" }).click();
  await loginLocal;

  await expect(page.getByText("Carregando sessão...")).not.toBeVisible({ timeout: 15_000 });
  await expect(page).not.toHaveURL(/\/login/);

  await page.context().storageState({ path: authFile });

  // E00-S32: o dev server do Vite compila cada módulo na 1ª requisição. A Visão 360 puxa dezenas
  // deles; com a VM carregada, a 1ª abertura passava dos 10–15 s que os testes esperam pela
  // navegação da 360 e o teste falhava antes de chegar ao que prova. Importar a página aqui
  // compila o grafo uma vez, antes da suíte, sem mudar prazo nem asserção de teste algum.
  setup.setTimeout(180_000);
  const visao360 = "/src/features/pcm/pages/VisaoClientePage.tsx";
  await page.evaluate((caminho) => import(caminho), visao360);
});
