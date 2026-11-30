sap.ui.define([], function () {
  "use strict";

  // Order status code -> display text and sap.ui.core.ValueState name.
  const STATUS = {
    N: { text: "Nuevo", state: "None" },
    P: { text: "En preparación", state: "Warning" },
    S: { text: "Enviado", state: "Information" },
    D: { text: "Entregado", state: "Success" },
    C: { text: "Cancelado", state: "Error" },
  };

  return {
    /**
     * Translates an order status code into its display text.
     * @param {string} [code] Status code (N, P, S, D or C).
     * @returns {string} The text, the raw code if unknown, or "" if empty.
     */
    statusText(code) {
      if (code === undefined || code === null) {
        return "";
      }
      return STATUS[code] ? STATUS[code].text : String(code);
    },

    /**
     * Maps an order status code to a sap.ui.core.ValueState name.
     * @param {string} [code] Status code (N, P, S, D or C).
     * @returns {string} "None", "Warning", "Information", "Success" or "Error".
     */
    statusState(code) {
      return STATUS[code] ? STATUS[code].state : "None";
    },

    /**
     * Formats an amount as currency using Spanish conventions.
     * @param {number} amount Amount to format.
     * @param {string} [currency="EUR"] ISO 4217 currency code.
     * @returns {string} The formatted amount, or "" if it is not a finite number.
     */
    formatAmount(amount, currency = "EUR") {
      if (typeof amount !== "number" || !Number.isFinite(amount)) {
        return "";
      }
      return new Intl.NumberFormat("es-ES", {
        style: "currency",
        currency,
      }).format(amount);
    },

    /**
     * Builds the one-line text shown in the version banner.
     * @param {{version?: string, commit?: string, build?: string, env?: string}} [info]
     *   Content of version.json.
     * @returns {string} Fields joined with " · ", or "" if there is nothing to show.
     */
    buildLabel(info) {
      if (!info) {
        return "";
      }
      return [
        info.version,
        info.commit,
        info.build ? `build ${info.build}` : "",
        info.env,
      ]
        .filter(Boolean)
        .join(" · ");
    },
  };
});
