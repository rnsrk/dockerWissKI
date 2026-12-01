# MkDocs for the WissKI module documentation (development only).
# The packages match what the module's GitLab pages job installs.
FROM python:3.13-slim

ARG MKDOCS_MATERIAL_VERSION=9.8.2
ARG MKDOCS_AWESOME_NAV_VERSION=3.3.0

RUN pip install --no-cache-dir --root-user-action=ignore \
      "mkdocs-material==${MKDOCS_MATERIAL_VERSION}" \
      "mkdocs-awesome-nav==${MKDOCS_AWESOME_NAV_VERSION}"

COPY mkdocs.yml /etc/wisski-docs/mkdocs.yml

ENV NO_MKDOCS_2_WARNING=1
USER nobody
EXPOSE 8000

# The module's mkdocs.yml is not in the watched config, so watch it and the
# theme overrides explicitly; serve reloads the config on every rebuild.
CMD ["mkdocs", "serve", \
     "--config-file", "/etc/wisski-docs/mkdocs.yml", \
     "--dev-addr", "0.0.0.0:8000", \
     "--watch", "/docs/mkdocs.yml", \
     "--watch", "/docs/overrides"]
