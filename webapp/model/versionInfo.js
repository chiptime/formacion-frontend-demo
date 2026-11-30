sap.ui.define([], function () {
  "use strict";

  return {
    /**
     * Loads version.json, which the deploy script writes next to index.html.
     * Never throws: a missing or broken file simply means "no banner".
     * @param {function(string, object): Promise<Response>} fetchFn fetch-compatible function.
     * @param {string} url URL of version.json, relative to the page.
     * @returns {Promise<object|null>} The parsed content, or null when unavailable.
     */
    async load(fetchFn, url) {
      try {
        const response = await fetchFn(url, { cache: "no-store" });
        return response.ok ? await response.json() : null;
      } catch {
        return null;
      }
    },
  };
});
