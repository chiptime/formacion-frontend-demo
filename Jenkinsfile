// Declarative pipeline for the "Pedidos" demo app.
// Stages are ordered cheap-first: a lint error fails in seconds, before the
// slower steps (build, SonarQube analysis) even start.
pipeline {
  agent any

  options {
    timeout(time: 30, unit: 'MINUTES') // also bounds the wait for the PRO approval
    disableConcurrentBuilds()          // one build per branch at a time
    timestamps()
  }

  environment {
    CI = 'true'
    HUSKY = '0' // git hooks are for developers, not for the CI agent
  }

  stages {
    stage('Setup') {
      steps {
        // Exact versions from package-lock.json; fails if it is out of sync.
        sh 'npm ci'
        // The checkout is detached and may not include tags: fetch them, since
        // version.json (git describe) and the PRO check below depend on them.
        sh 'git fetch --tags --force origin'
      }
    }

    stage('Lint & Test') {
      steps {
        sh 'npm run lint'
        // Writes coverage/lcov.info (for Sonar) and reports/junit.xml (for Jenkins).
        sh 'npm test'
      }
    }

    stage('Build') {
      steps {
        sh 'npm run build'
        archiveArtifacts artifacts: 'dist/**', fingerprint: true
      }
    }

    stage('SonarQube') {
      steps {
        script {
          // Last published tag: SonarQube's "New Code = previous version" moves
          // forward on every release (package.json is never bumped, see D7).
          env.APP_VERSION = sh(
            script: 'git describe --tags --abbrev=0 2>/dev/null || echo 0.0.0',
            returnStdout: true
          ).trim()
        }
        // 'sonar' is the server configured in Jenkins; it injects URL and token.
        withSonarQubeEnv('sonar') {
          sh 'npx --yes sonar-scanner -Dsonar.projectVersion="$APP_VERSION"'
        }
      }
    }

    stage('Quality Gate') {
      steps {
        // SonarQube calls back through its webhook; a failed gate stops the build.
        timeout(time: 5, unit: 'MINUTES') {
          waitForQualityGate abortPipeline: true
        }
      }
    }

    // From here on only the environment branches run; PR-* builds stop above.
    stage('Aprobación PRO') {
      // beforeInput makes Jenkins evaluate "when" before "input"; without it,
      // every branch would stop and ask for approval.
      when {
        branch 'pro'
        beforeInput true
      }
      input {
        message '¿Desplegar en PRO?'
        ok 'Desplegar'
      }
      steps {
        // "What was validated in PRE is what ships": the tree about to go to PRO
        // must be identical to the latest release candidate tag.
        // Exception: a hotfix/* merged into pro is a PATCH built from pro itself,
        // so there is no rc to compare with (it is back-merged to pre afterwards).
        sh '''
          if git log -1 --format=%B HEAD | grep -q 'hotfix/'; then
            echo "Hotfix: se despliega como PATCH sin rc previo; recuerda el back-merge a pre, qua y dev."
            exit 0
          fi
          RC_TAG=$(git tag --list 'v*-rc.*' --sort=-v:refname | head -n 1)
          if [ -z "$RC_TAG" ]; then
            echo "No hay ningún tag rc (v*-rc.*): primero hay que validar en PRE." >&2
            exit 1
          fi
          if ! git diff --quiet "$RC_TAG" HEAD; then
            echo "El código de PRO no coincide con el último rc validado en PRE ($RC_TAG)." >&2
            echo "Promociona pre -> pro sin cambios adicionales y vuelve a lanzar." >&2
            exit 1
          fi
          echo "PRO coincide con $RC_TAG"
        '''
      }
    }

    // Tag before deploying, so version.json in each environment shows the
    // version actually released (rc in PRE, final version in PRO).
    stage('Tag & Release') {
      when {
        anyOf {
          branch 'pre'
          branch 'pro'
        }
      }
      steps {
        // semantic-release needs the branch checked out by name, not detached.
        sh 'git checkout -B "$BRANCH_NAME"'
        // pre -> v1.2.0-rc.N, pro -> v1.2.0 (see .releaserc.js). The CI credential is only
        // visible inside this block and Jenkins masks it in the log. SCM_PROVIDER (a global
        // Jenkins variable, "gitea" by default) selects the credential and how the release
        // is published: Gitea (local flow) or GitHub (reference repository).
        script {
          def credentialsId = (env.SCM_PROVIDER ?: 'gitea') == 'github' ? 'github-token' : 'gitea-token'
          withCredentials([usernamePassword(
            credentialsId: credentialsId,
            usernameVariable: 'CI_GIT_USER',
            passwordVariable: 'CI_GIT_TOKEN'
          )]) {
            // Single quotes: the shell expands the variables, so Groovy never sees the secret.
            sh '''
              # The tag is pushed over HTTP with the CI credential (user:token in the URL).
              export GIT_CREDENTIALS="$CI_GIT_USER:$CI_GIT_TOKEN"
              export RELEASE_REPOSITORY_URL="$(git remote get-url origin)"
              # The release itself is published with the provider API (see .releaserc.js).
              if [ "${SCM_PROVIDER:-gitea}" = github ]; then
                export GITHUB_TOKEN="$CI_GIT_TOKEN"
              else
                export GITEA_TOKEN="$CI_GIT_TOKEN"
              fi
              npx semantic-release
            '''
          }
        }
      }
    }

    stage('Deploy') {
      when {
        anyOf {
          branch 'dev'
          branch 'qua'
          branch 'pre'
          branch 'pro'
        }
      }
      steps {
        // The branch name is the environment name.
        sh './scripts/deploy.sh "$BRANCH_NAME" dist'
      }
    }
  }

  post {
    always {
      junit allowEmptyResults: true, testResults: 'reports/junit.xml'
    }
  }
}
