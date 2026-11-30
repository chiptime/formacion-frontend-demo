const js = require("@eslint/js");
const globals = require("globals");

module.exports = [
  { ignores: ["node_modules/", "dist/", "coverage/", "reports/", "infra/"] },
  js.configs.recommended,
  {
    // Application code: browser, loaded by the UI5 runtime through sap.ui.define.
    files: ["webapp/**/*.js"],
    languageOptions: {
      ecmaVersion: 2022,
      sourceType: "script",
      globals: { ...globals.browser, sap: "readonly" },
    },
    rules: { "no-console": "error" },
  },
  {
    // Tests and tooling: CommonJS running on Node.
    files: ["test/**/*.js", "*.config.js"],
    languageOptions: {
      ecmaVersion: 2022,
      sourceType: "commonjs",
      globals: { ...globals.node, ...globals.jest },
    },
  },
];
