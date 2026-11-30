"use strict";

const path = require("node:path");
const { loadUi5Module } = require("./helpers/ui5-define-shim");

const formatter = loadUi5Module(
  path.join(__dirname, "../webapp/model/formatter.js"),
);

describe("formatter.statusText", () => {
  test.each([
    ["N", "Nuevo"],
    ["P", "En preparación"],
    ["S", "Enviado"],
    ["D", "Entregado"],
    ["C", "Cancelado"],
  ])("maps code %s to %s", (code, text) => {
    expect(formatter.statusText(code)).toBe(text);
  });

  test("falls back to the raw code for unknown codes", () => {
    expect(formatter.statusText("X")).toBe("X");
  });

  test("returns an empty string when there is no code", () => {
    expect(formatter.statusText(undefined)).toBe("");
    expect(formatter.statusText(null)).toBe("");
  });
});

describe("formatter.statusState", () => {
  test.each([
    ["N", "None"],
    ["P", "Warning"],
    ["S", "Information"],
    ["D", "Success"],
    ["C", "Error"],
  ])("maps code %s to ValueState %s", (code, state) => {
    expect(formatter.statusState(code)).toBe(state);
  });

  test("uses None for unknown or missing codes", () => {
    expect(formatter.statusState("X")).toBe("None");
    expect(formatter.statusState(undefined)).toBe("None");
  });
});

describe("formatter.formatAmount", () => {
  test("formats an amount in euros with Spanish separators", () => {
    // es-ES only groups thousands from 5 digits (CLDR minimumGroupingDigits = 2).
    expect(formatter.formatAmount(12345.5)).toMatch(/^12\.345,50\s€$/);
    expect(formatter.formatAmount(1234.5)).toMatch(/^1234,50\s€$/);
  });

  test("accepts another currency", () => {
    expect(formatter.formatAmount(10, "USD")).toMatch(/10,00\s(US\$|USD)/);
  });

  test("returns an empty string for non-numeric values", () => {
    expect(formatter.formatAmount(undefined)).toBe("");
    expect(formatter.formatAmount("abc")).toBe("");
    expect(formatter.formatAmount(NaN)).toBe("");
  });
});

describe("formatter.buildLabel", () => {
  test("composes version, build and environment", () => {
    expect(
      formatter.buildLabel({
        version: "v1.2.0-rc.1",
        commit: "abc1234",
        build: "42",
        date: "2026-01-01T10:00:00Z",
        env: "pre",
      }),
    ).toBe("v1.2.0-rc.1 · abc1234 · build 42 · pre");
  });

  test("skips missing fields", () => {
    expect(formatter.buildLabel({ version: "v1.0.0", env: "dev" })).toBe(
      "v1.0.0 · dev",
    );
  });

  test("returns an empty string without info", () => {
    expect(formatter.buildLabel(undefined)).toBe("");
    expect(formatter.buildLabel({})).toBe("");
  });
});
