"use strict";

const { spawnSync } = require("node:child_process");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");

const script = path.join(__dirname, "../scripts/deploy.sh");

/** Runs deploy.sh against a throwaway DEPLOY_ROOT and artifact directory. */
function runDeploy(args, { root, build = "7" } = {}) {
  return spawnSync(script, args, {
    encoding: "utf8",
    env: { ...process.env, DEPLOY_ROOT: root, BUILD_NUMBER: build },
  });
}

let tmp;
let root;
let artifact;

beforeEach(() => {
  tmp = fs.mkdtempSync(path.join(os.tmpdir(), "deploy-test-"));
  root = path.join(tmp, "deploy");
  artifact = path.join(tmp, "dist");
  fs.mkdirSync(artifact, { recursive: true });
  fs.writeFileSync(path.join(artifact, "index.html"), "<h1>new</h1>");
});

afterEach(() => {
  fs.rmSync(tmp, { recursive: true, force: true });
});

describe("scripts/deploy.sh", () => {
  test("copies the artifact and writes version.json", () => {
    const result = runDeploy(["dev", artifact], { root });

    expect(result.status).toBe(0);
    expect(fs.readFileSync(path.join(root, "dev/index.html"), "utf8")).toBe(
      "<h1>new</h1>",
    );
    const info = JSON.parse(
      fs.readFileSync(path.join(root, "dev/version.json"), "utf8"),
    );
    expect(info).toMatchObject({ build: "7", env: "dev" });
    expect(info.version).toEqual(expect.any(String));
    expect(info.commit).toEqual(expect.any(String));
    expect(info.date).toMatch(/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$/);
  });

  test("replaces the previous content and keeps the directory itself", () => {
    fs.mkdirSync(path.join(root, "qua"), { recursive: true });
    fs.writeFileSync(path.join(root, "qua/old.txt"), "old");
    const inode = fs.statSync(path.join(root, "qua")).ino;

    const result = runDeploy(["qua", artifact], { root });

    expect(result.status).toBe(0);
    expect(fs.existsSync(path.join(root, "qua/old.txt"))).toBe(false);
    expect(fs.existsSync(path.join(root, "qua/index.html"))).toBe(true);
    expect(fs.statSync(path.join(root, "qua")).ino).toBe(inode);
  });

  test("leaves no temporary files behind", () => {
    runDeploy(["pre", artifact], { root });
    expect(fs.readdirSync(root)).toEqual(["pre"]);
  });

  test("rejects an unknown environment", () => {
    const result = runDeploy(["foo", artifact], { root });
    expect(result.status).not.toBe(0);
    expect(result.stderr).toMatch(/dev\|qua\|pre\|pro/);
    expect(fs.existsSync(path.join(root, "foo"))).toBe(false);
  });

  test("fails when the artifact directory does not exist", () => {
    const result = runDeploy(["dev", path.join(tmp, "missing")], { root });
    expect(result.status).not.toBe(0);
  });

  test("fails without arguments", () => {
    const result = runDeploy([], { root });
    expect(result.status).not.toBe(0);
  });
});
