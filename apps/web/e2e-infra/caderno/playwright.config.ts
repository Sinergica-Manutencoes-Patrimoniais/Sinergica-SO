import { defineConfig } from "@playwright/test";

const app = new URL(process.env.CADERNO_APP ?? "http://127.0.0.1:5181");
const api = new URL(process.env.CADERNO_API ?? "http://127.0.0.1:57421");
for (const url of [app, api]) {
  if (url.protocol !== "http:" || url.hostname !== "127.0.0.1") {
    throw new Error("O teste INS-01 exige a pilha local do caderno.");
  }
}

export default defineConfig({
  testDir: ".",
  testMatch: "ins01.e2e.ts",
  outputDir: "../../test-results/caderno",
  timeout: 180_000,
  expect: { timeout: 30_000 },
  use: {
    baseURL: app.origin,
    locale: "pt-BR",
    viewport: { width: 1440, height: 1000 },
    trace: "retain-on-failure",
  },
});
