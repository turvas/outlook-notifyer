#!/bin/bash
# Build OutlookNotifier.app and package it as dist/OutlookNotifier-arm64.zip for distribution
set -euo pipefail
cd "$(dirname "$0")"
./build.sh
mkdir -p dist
rm -f dist/OutlookNotifier-arm64.zip
# ditto keeps the bundle structure and code signature intact (plain zip can break them)
ditto -c -k --keepParent OutlookNotifier.app dist/OutlookNotifier-arm64.zip
echo "Packaged dist/OutlookNotifier-arm64.zip"
