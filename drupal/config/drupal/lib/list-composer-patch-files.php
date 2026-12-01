#!/usr/bin/env php
<?php

/**
 * Print the local patch files a composer.json references, one path per line.
 *
 * The drupal_packages manifest lists cweagans/composer-patches entries under
 * `extra.patches` with paths relative to the manifest (e.g.
 * `patches/foo.patch`). The image downloads only composer.json, so the build
 * fetches each of these paths from the manifest URL before Composer runs.
 * Remote patches (http/https URLs) are skipped: Composer downloads them itself.
 * Absolute paths and `..` segments are rejected so a manifest cannot write
 * outside the Drupal root.
 */
$file = $argv[1] ?? '';
if ($file === '' || !is_readable($file)) {
  fwrite(STDERR, "composer.json not readable: {$file}\n");
  exit(1);
}

$json = json_decode((string) file_get_contents($file), true);
if (!is_array($json)) {
  fwrite(STDERR, "composer.json is not valid JSON: {$file}\n");
  exit(1);
}

$patches = $json['extra']['patches'] ?? [];
if (!is_array($patches)) {
  fwrite(STDERR, "extra.patches must be an object of package => {description: path}.\n");
  exit(1);
}

$paths = [];
foreach ($patches as $package => $entries) {
  if (!is_array($entries)) {
    fwrite(STDERR, "extra.patches.{$package} must be an object of description => path.\n");
    exit(1);
  }
  foreach ($entries as $path) {
    if (!is_string($path) || preg_match('#^[a-z][a-z0-9+.-]*://#i', $path)) {
      continue;
    }
    if (str_starts_with($path, '/') || in_array('..', explode('/', $path), true)) {
      fwrite(STDERR, "Refusing patch path outside the Drupal root: {$path}\n");
      exit(1);
    }
    $paths[$path] = true;
  }
}

foreach (array_keys($paths) as $path) {
  echo $path, "\n";
}
