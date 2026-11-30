"use strict";

const path = require("node:path");
const { loadUi5Module } = require("./helpers/ui5-define-shim");

const versionInfo = loadUi5Module(
  path.join(__dirname, "../webapp/model/versionInfo.js"),
);

describe("versionInfo.load", () => {
  test("returns the parsed version.json when it exists", async () => {
    const info = { version: "v1.0.0", env: "dev" };
    const fetchFn = jest
      .fn()
      .mockResolvedValue({ ok: true, json: async () => info });

    await expect(versionInfo.load(fetchFn, "version.json")).resolves.toEqual(
      info,
    );
    expect(fetchFn).toHaveBeenCalledWith("version.json", {
      cache: "no-store",
    });
  });

  test("returns null when the file is absent (HTTP 404)", async () => {
    const fetchFn = jest.fn().mockResolvedValue({ ok: false });
    await expect(versionInfo.load(fetchFn, "version.json")).resolves.toBeNull();
  });

  test("returns null when the request fails", async () => {
    const fetchFn = jest.fn().mockRejectedValue(new Error("network"));
    await expect(versionInfo.load(fetchFn, "version.json")).resolves.toBeNull();
  });

  test("returns null when the body is not valid JSON", async () => {
    const fetchFn = jest.fn().mockResolvedValue({
      ok: true,
      json: async () => {
        throw new SyntaxError("bad json");
      },
    });
    await expect(versionInfo.load(fetchFn, "version.json")).resolves.toBeNull();
  });
});
