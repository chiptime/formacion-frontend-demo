/** @type {import('jest').Config} */
module.exports = {
  testEnvironment: "node",
  testMatch: ["<rootDir>/test/**/*.test.js"],
  // Only the pure model modules are unit tested; the UI glue (Component,
  // controller, views) is excluded from coverage on purpose.
  collectCoverageFrom: ["webapp/model/**/*.js"],
  coverageDirectory: "coverage",
  coverageReporters: ["text-summary", "text", "lcov"],
  coverageThreshold: {
    global: { statements: 90, branches: 80, functions: 90, lines: 90 },
  },
  reporters: [
    "default",
    ["jest-junit", { outputDirectory: "reports", outputName: "junit.xml" }],
  ],
};
