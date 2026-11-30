# Jenkins controller para la demo. Los pipelines corren en el nodo integrado, así que la
# imagen lleva Node.js LTS y git para que los builds (npm ci, tests, npx sonar-scanner,
# npx semantic-release) se ejecuten en este mismo contenedor.
#
# Construido desde infra/:  docker-compose -f infra/compose.yaml build jenkins
# Jenkins LTS 2.541.3 sobre JDK 21. Hace falta Java 21 (no 17): el paquete npm "sonar-scanner"
# que ejecuta `npx sonar-scanner` rechaza Java 17 ("Java 17 is not supported").
ARG JENKINS_IMAGE=docker.io/jenkins/jenkins:2.541.3-lts-jdk21
FROM ${JENKINS_IMAGE}

# Node.js 22 LTS, igual que .nvmrc (Node 20 está fuera de soporte desde 2026-04-30).
ARG NODE_VERSION=22.23.5
# sha256 de node-v${NODE_VERSION}-linux-x64.tar.gz según https://nodejs.org/dist/v${NODE_VERSION}/SHASUMS256.txt
ARG NODE_SHA256=c54118104acc524633b5abe106bbf44a53126ec8b4e5fa105cb92b5d7de8a1a1

USER root

# Node.js desde el tarball oficial (el paquete nodejs de Debian es demasiado antiguo).
# Se descomprime en /usr/local: node, npm, npx y corepack quedan en el PATH.
RUN set -eux; \
    curl -fsSL "https://nodejs.org/dist/v${NODE_VERSION}/node-v${NODE_VERSION}-linux-x64.tar.gz" -o /tmp/node.tar.gz; \
    echo "${NODE_SHA256}  /tmp/node.tar.gz" | sha256sum -c -; \
    tar -xzf /tmp/node.tar.gz -C /usr/local --strip-components=1 --no-same-owner; \
    rm -f /tmp/node.tar.gz; \
    node --version; \
    npm --version; \
    git --version

# Plugins con versión fija (lista en plugins.txt). jenkins-plugin-cli descarga también las
# dependencias transitivas en /usr/share/jenkins/ref/plugins; el entry point de la imagen los
# copia a JENKINS_HOME/plugins en el primer arranque.
COPY plugins.txt /usr/share/jenkins/ref/plugins.txt
RUN jenkins-plugin-cli \
      --plugin-download-directory /usr/share/jenkins/ref/plugins \
      --plugin-file /usr/share/jenkins/ref/plugins.txt

# Árbol de despliegue compartido con los nginx de los entornos. Se crea en la imagen con el
# propietario correcto para que, al montar el volumen "deploy" por primera vez, se copie con
# ese propietario (jenkins) y los pipelines puedan escribir en él.
RUN mkdir -p /deploy/dev /deploy/qua /deploy/pre /deploy/pro \
    && chown -R jenkins:jenkins /deploy \
    && chmod 755 /deploy /deploy/dev /deploy/qua /deploy/pre /deploy/pro

# Sin asistente de instalación: toda la configuración llega por Configuration as Code
# (CASC_JENKINS_CONFIG se define en compose.yaml).
ENV JAVA_OPTS="-Djenkins.install.runSetupWizard=false"

USER jenkins
