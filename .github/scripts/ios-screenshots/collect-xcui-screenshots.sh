#!/usr/bin/env bash
set -euo pipefail

mkdir -p screenshots diagnostics artifacts

# Preserve captured files even when another pose or XCTest itself has failed.
for orientation in portrait landscape; do
  if [[ -d "screenshots/$orientation" ]]; then
    cp -R "screenshots/$orientation/." artifacts/
  fi
done
find screenshots -type f -name '*.png' | sort | tee diagnostics/captured-files.txt
