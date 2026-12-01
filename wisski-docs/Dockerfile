# MkDocs for the WissKI module documentation (development only).
# The packages match what the module's GitLab pages job installs.
FROM python:3.13-slim

ARG MKDOCS_MATERIAL_VERSION=9.8.2
ARG MKDOCS_AWESOME_NAV_VERSION=3.3.0

RUN pip install --no-cache-dir --root-user-action=ignore \
      "mkdocs-material==${MKDOCS_MATERIAL_VERSION}" \
      "mkdocs-awesome-nav==${MKDOCS_AWESOME_NAV_VERSION}"

COPY mkdocs.yml /etc/wisski-docs/mkdocs.yml
COPY --chmod=755 entrypoint.sh /usr/local/bin/wisski-docs-entrypoint

ENV NO_MKDOCS_2_WARNING=1
USER nobody
EXPOSE 8000

# The module's mkdocs.yml is not in the watched config, so the entrypoint
# watches it and any theme overrides explicitly; serve reloads the config on
# every rebuild.
ENTRYPOINT ["wisski-docs-entrypoint"]
