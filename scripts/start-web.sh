#!/usr/bin/env bash
set -euo pipefail

if (( $# > 1 )) || [[ -n "${1-}" && "$1" != "--setup" ]]; then
  printf 'Uso: bash scripts/start-web.sh [--setup]\n' >&2
  exit 2
fi

repo_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"

if [[ ! -r "$repo_dir/backend/.env.supabase" ]]; then
  printf 'Prepara backend/.env.supabase según la guía B17 antes de arrancar.\n' >&2
  exit 1
fi

cd -- "$repo_dir/mobile"
flutter build web --no-web-resources-cdn --no-wasm-dry-run

cd -- "$repo_dir/backend"
if [[ "${1-}" == "--setup" ]]; then
  npm ci
fi

exec npm run start:web
