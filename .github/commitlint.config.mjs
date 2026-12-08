export default {
  extends: ["@commitlint/config-conventional"],
  // El commit de squash de la release v1.2.0 ya vive en main con un espacio al
  // final del titulo; no se puede reescribir, asi que se ignora ese solo commit.
  ignores: [(message) => message.startsWith("chore: release v1.2.0 (#13)")],
  rules: {
    "type-enum": [
      2,
      "always",
      ["feat", "fix", "docs", "chore", "refactor", "test", "ci", "style", "perf"],
    ],
    "subject-case": [0],
  },
};
