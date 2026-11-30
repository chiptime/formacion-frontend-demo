"use strict";

/**
 * Loads a module written with `sap.ui.define` and returns what its factory
 * exports, so it can be unit tested in plain Node without the UI5 runtime.
 *
 * The module is loaded through `require`, so Jest still instruments it for
 * coverage. Dependencies are injected by name through `deps`.
 *
 * @param {string} modulePath Absolute or relative path, as accepted by `require`.
 * @param {Object<string, *>} [deps] Map of UI5 module names to the values to inject.
 * @returns {*} The value returned by the module factory.
 */
function loadUi5Module(modulePath, deps = {}) {
  let exported;

  global.sap = {
    ui: {
      define(depNames, factory) {
        // Support both define(deps, factory) and define(factory).
        const names = Array.isArray(depNames) ? depNames : [];
        const fn = Array.isArray(depNames) ? factory : depNames;
        exported = fn(...names.map((name) => deps[name]));
      },
    },
  };

  try {
    jest.isolateModules(() => {
      require(modulePath);
    });
  } finally {
    delete global.sap;
  }
  return exported;
}

module.exports = { loadUi5Module };
