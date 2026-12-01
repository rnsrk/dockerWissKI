#!/bin/sh
set -eu

# Older module branches ship theme overrides in /docs/overrides, newer ones
# do not; mkdocs rejects a custom_dir or --watch path that does not exist.
config=/tmp/mkdocs.yml
cp /etc/wisski-docs/mkdocs.yml "$config"
set -- --watch /docs/mkdocs.yml
if [ -d /docs/overrides ]; then
  printf 'theme:\n  custom_dir: /docs/overrides\n' >> "$config"
  set -- "$@" --watch /docs/overrides
fi

exec mkdocs serve --config-file "$config" --dev-addr 0.0.0.0:8000 "$@"
