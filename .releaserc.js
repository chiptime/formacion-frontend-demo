/* global module, process, URL, fetch */
// semantic-release configuration, selected by the forge that hosts the repository.
//
//   SCM_PROVIDER=gitea  (default) local flow of the course: Gitea. The tag is pushed with the CI
//                       credential (GIT_CREDENTIALS) and the release is published through the
//                       Gitea API by the small plugin below.
//   SCM_PROVIDER=github reference repository: @semantic-release/github (GITHUB_TOKEN).
//
// Branch model: "pro" publishes final versions (v1.2.0) and "pre" publishes release candidates
// (v1.2.0-rc.N). Nothing is committed back (no @semantic-release/git): the tag points at the
// deployed commit and package.json keeps its version.
//
// .releaserc.json only points at this file ({ "extends": "./.releaserc.js" }) so that the JSON
// file, which semantic-release reads first, does not hide this one.

const provider = (process.env.SCM_PROVIDER || "gitea").toLowerCase();

/**
 * Publishes the release on Gitea. semantic-release has already pushed the tag when "publish"
 * runs, so this step only creates the release object (notes and prerelease flag) for it.
 * Environment: GITEA_TOKEN (required); GITEA_URL (optional, defaults to the origin of the
 * repository URL, i.e. the same host the tag was pushed to).
 */
const giteaRelease = {
  async verifyConditions() {
    if (!process.env.GITEA_TOKEN) {
      throw new Error(
        "GITEA_TOKEN is not set: cannot publish the Gitea release.",
      );
    }
  },

  async publish(_pluginConfig, { nextRelease, options, logger }) {
    const repository = new URL(options.repositoryUrl);
    const [owner, name] = repository.pathname
      .replace(/^\/|\.git$/g, "")
      .split("/");
    const baseUrl = (process.env.GITEA_URL || repository.origin).replace(
      /\/$/,
      "",
    );
    const url = `${baseUrl}/api/v1/repos/${owner}/${name}/releases`;

    const response = await fetch(url, {
      method: "POST",
      headers: {
        Authorization: `token ${process.env.GITEA_TOKEN}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        tag_name: nextRelease.gitTag,
        target_commitish: nextRelease.gitHead,
        name: nextRelease.gitTag,
        body: nextRelease.notes,
        prerelease: nextRelease.version.includes("-"),
      }),
    });
    if (!response.ok) {
      throw new Error(
        `Gitea release failed (HTTP ${response.status}): ${await response.text()}`,
      );
    }
    const release = await response.json();
    logger.log("Published Gitea release %s", release.html_url);
    return { name: "Gitea release", url: release.html_url };
  },
};

const config = {
  branches: ["pro", { name: "pre", prerelease: "rc" }],
  tagFormat: "v${version}",
  plugins: [
    "@semantic-release/commit-analyzer",
    "@semantic-release/release-notes-generator",
  ],
};

if (provider === "github") {
  config.plugins.push([
    "@semantic-release/github",
    { successComment: false, failComment: false, releasedLabels: false },
  ]);
} else {
  config.plugins.push(giteaRelease);
  // package.json points at the GitHub repository; the tag must go to the forge that Jenkins
  // checked out. The Jenkinsfile exports its origin URL here.
  if (process.env.RELEASE_REPOSITORY_URL) {
    config.repositoryUrl = process.env.RELEASE_REPOSITORY_URL;
  }
}

module.exports = config;
