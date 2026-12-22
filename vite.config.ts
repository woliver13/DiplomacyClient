import { defineConfig } from "vitest/config";

const adjudicatorUrl = process.env.DIPLOMACY_ADJUDICATOR_URL ?? "http://localhost:5000";
const serverUrl = process.env.DIPLOMACY_SERVER_URL ?? "http://localhost:8080";

export default defineConfig({
  server: {
    proxy: {
      // Hot-seat mode: the browser calls the adjudicator through this proxy, so no CORS setup is needed in development.
      "/adjudicator": {
        target: adjudicatorUrl,
        changeOrigin: true,
        rewrite: (path) => path.replace(/^\/adjudicator/, ""),
      },
      // Online mode: the game server (server/) serves the API.
      "/api": { target: serverUrl, changeOrigin: true },
    },
  },
  build: {
    outDir: "dist",
    sourcemap: true,
  },
  test: {
    environment: "happy-dom",
    include: ["test/**/*.test.ts"],
  },
});
