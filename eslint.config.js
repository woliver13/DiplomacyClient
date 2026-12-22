import js from "@eslint/js";
import tseslint from "typescript-eslint";

export default tseslint.config(
  { ignores: ["dist/", "dist-lib/", "dist-server/", "node_modules/", "coverage/", ".verify/"] },
  js.configs.recommended,
  ...tseslint.configs.recommended,
);
