#!/bin/bash
# Re-apply site-specific Composer packages onto the image codebase.
# The image composer.json/lock are restored first so a new image is never
# shadowed by an old persisted lock file. Extras live in
# web/sites/composer.local.json (sites volume).

set -euo pipefail
# Composer runs as root. In development the `developer` user (group www-data)
# edits the same tree, so new files should be group-writable (see
# group-writable.sh for the files that umask cannot fix).
umask 002

ROOT="/opt/drupal"
LOCAL_JSON="${ROOT}/web/sites/composer.local.json"
BAKED_JSON="${ROOT}/.wisski-composer.json"
BAKED_LOCK="${ROOT}/.wisski-composer.lock"

cd "${ROOT}"

# vendor/bin comes first in PATH, but an update can replace vendor's Composer
# while it runs. The image's own Composer is not affected.
composer() {
  /usr/bin/composer "$@"
}

if [ ! -f "${BAKED_JSON}" ]; then
  echo "Baked composer.json missing; skipping extra packages."
  exit 0
fi

# Stamp lives in the container layer (next to vendor), not on the sites volume.
# Recreating the container drops it so extras are applied onto a fresh image.
# Restarting the same container skips a ~8s composer require.
STAMP_FILE="${ROOT}/.wisski-composer-local.stamp"
image_ver="$(cat "${ROOT}/.wisski-packages-version" 2>/dev/null || echo unknown)"
baked_hash="$(md5sum "${BAKED_JSON}" | awk '{print $1}')"
if [ -f "${LOCAL_JSON}" ]; then
  local_hash="$(md5sum "${LOCAL_JSON}" | awk '{print $1}')"
else
  local_hash="none"
fi
wanted="${image_ver}:${baked_hash}:${local_hash}"
if [ -f "${STAMP_FILE}" ] && [ "$(cat "${STAMP_FILE}")" = "${wanted}" ]; then
  echo "Site Composer packages already applied; skipping."
  exit 0
fi

cp "${BAKED_JSON}" "${ROOT}/composer.json"
if [ -f "${BAKED_LOCK}" ]; then
  cp "${BAKED_LOCK}" "${ROOT}/composer.lock"
else
  rm -f "${ROOT}/composer.lock"
fi

write_stamp() {
  printf '%s\n' "${wanted}" > "${STAMP_FILE}"
}

# Newest stable x.y.z on Packagist for one minor (11.4.14, not 11.4.x-dev).
latest_stable_release() {
  local name="$1" major="$2" minor="$3"
  curl -fsSL "https://repo.packagist.org/p2/${name}.json" | php -r '
    $payload = json_decode(stream_get_contents(STDIN), true);
    $name = $argv[1];
    $pattern = "/^" . preg_quote($argv[2] . "." . $argv[3], "/") . "\\.\\d+$/";
    $best = "";
    foreach ($payload["packages"][$name] ?? [] as $package) {
      $version = $package["version"] ?? "";
      if (!preg_match($pattern, $version)) {
        continue;
      }
      if ($best === "" || version_compare($version, $best, ">")) {
        $best = $version;
      }
    }
    if ($best === "") {
      fwrite(STDERR, "No stable release found for ${name}\n");
      exit(1);
    }
    echo $best;
  ' "${name}" "${major}" "${minor}"
}

locked_package_version() {
  php -r '
    $lock = json_decode((string) file_get_contents($argv[1]), true);
    $name = $argv[2];
    foreach ([...($lock["packages"] ?? []), ...($lock["packages-dev"] ?? [])] as $package) {
      if (($package["name"] ?? "") === $name) {
        echo $package["version"];
        exit(0);
      }
    }
    exit(1);
  ' "${ROOT}/composer.lock" "$1"
}

composer_json_has() {
  php -r '
    $json = json_decode((string) file_get_contents($argv[1]), true);
    $section = $argv[2];
    $name = $argv[3];
    exit(isset($json[$section][$name]) ? 0 : 1);
  ' "${ROOT}/composer.json" "$1" "$2"
}

set_constraint() {
  php -r '
    [, $file, $section, $name, $constraint] = $argv;
    $json = json_decode((string) file_get_contents($file), true);
    $json[$section][$name] = $constraint;
    file_put_contents(
      $file,
      json_encode($json, JSON_PRETTY_PRINT | JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE) . "\n"
    );
  ' "${ROOT}/composer.json" "$1" "$2" "$3"
}

# Composer 2.11 drops locked releases that have a security advisory, so
# `composer require` of site extras cannot see the image pin (Drupal 11.4.11
# and masterminds/html5). Move the core metapackages to the newest stable
# release on the same minor. The manifest may pin them exactly (11.5.0), and
# `composer update name:version` only accepts a subset of that constraint, so
# composer.json is changed first. core-dev needs --with-dependencies too: a
# patch release can require newer Symfony test packages than the lock has.
bump_core_for_advisories() {
  local locked major minor latest pkg args=()

  if ! locked="$(locked_package_version drupal/core)"; then
    echo "No drupal/core in the lock; skipping the security bump."
    return 0
  fi
  if [[ ! "${locked}" =~ ^([0-9]+)\.([0-9]+)\.[0-9]+$ ]]; then
    echo "drupal/core ${locked} is not a stable release; skipping the security bump."
    return 0
  fi
  major="${BASH_REMATCH[1]}"
  minor="${BASH_REMATCH[2]}"

  if ! latest="$(latest_stable_release drupal/core-recommended "${major}" "${minor}")"; then
    echo "Could not look up drupal/core-recommended ${major}.${minor}; keeping ${locked}."
    return 0
  fi
  if ! php -r 'exit(version_compare($argv[1], $argv[2], ">") ? 0 : 1);' "${latest}" "${locked}"; then
    echo "drupal/core ${locked} is current for ${major}.${minor}."
    return 0
  fi

  echo "Updating Drupal core ${locked} -> ${latest} so Composer can apply site packages."
  for pkg in drupal/core-recommended drupal/core-composer-scaffold drupal/core-project-message; do
    if composer_json_has require "${pkg}"; then
      set_constraint require "${pkg}" "${latest}"
      args+=("${pkg}")
    fi
  done
  if [ "${#args[@]}" -gt 0 ]; then
    composer update --prefer-stable --no-interaction --no-progress --with-dependencies "${args[@]}"
  fi

  if composer_json_has require-dev drupal/core-dev; then
    set_constraint require-dev drupal/core-dev "${latest}"
    composer update --prefer-stable --no-interaction --no-progress --with-dependencies drupal/core-dev
  fi

  if [ -f "${ROOT}/web/sites/default/settings.php" ] && [ -x "${ROOT}/vendor/bin/drush" ]; then
    echo "Running database updates for Drupal core ${latest}."
    "${ROOT}/vendor/bin/drush" updatedb -y
    "${ROOT}/vendor/bin/drush" cr
  fi
}

bump_core_for_advisories

if [ ! -f "${LOCAL_JSON}" ]; then
  echo "No composer.local.json; using image packages only."
  write_stamp
  exit 0
fi

if ! php -r 'exit(@json_decode(file_get_contents($argv[1])) ? 0 : 1);' "${LOCAL_JSON}"; then
  echo "ERROR: ${LOCAL_JSON} is not valid JSON." >&2
  exit 1
fi

mapfile -t packages < <(php -r '
$j = json_decode(file_get_contents($argv[1]), true) ?: [];
foreach ($j["require"] ?? [] as $name => $constraint) {
  if ($name === "php" || str_starts_with($name, "ext-")) {
    continue;
  }
  echo $name . ":" . $constraint, PHP_EOL;
}
' "${LOCAL_JSON}")

if [ "${#packages[@]}" -eq 0 ]; then
  echo "composer.local.json has no extra require entries."
  write_stamp
  exit 0
fi

echo "Applying extra Composer packages from composer.local.json:"
printf '  - %s\n' "${packages[@]}"

# --update-no-dev uninstalls require-dev (phpcs, phpstan, …). The development
# image bakes those into .wisski-composer.json; keep them when present.
composer_args=(
  --no-interaction
  --no-progress
  --update-with-dependencies
)
if ! php -r 'exit(!empty(json_decode(file_get_contents($argv[1]), true)["require-dev"] ?? []) ? 0 : 1);' "${BAKED_JSON}"; then
  composer_args+=(--update-no-dev)
fi

composer require \
  "${composer_args[@]}" \
  "${packages[@]}"

write_stamp
