#!/usr/bin/env bash
set -euo pipefail

# Resolves the pinned IronWarden Core engine checkout directory and prints its path to stdout.
# If IRONWARDEN_CORE_DIR is set and exists, uses it directly without network fetch.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
VERSION_FILE="${APP_ROOT}/.core-version"

if [ -n "${IRONWARDEN_CORE_DIR:-}" ] && [ -d "${IRONWARDEN_CORE_DIR}" ]; then
  echo "${IRONWARDEN_CORE_DIR}"
  exit 0
fi

if [ ! -f "${VERSION_FILE}" ]; then
  echo "ERROR: Missing ${VERSION_FILE}" >&2
  exit 1
fi

CORE_REPO=""
CORE_REF=""
while IFS='=' read -r key value; do
  key="$(echo "${key}" | tr -d '[:space:]')"
  value="$(echo "${value}" | tr -d '\r' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
  case "${key}" in
    CORE_REPO) CORE_REPO="${value}" ;;
    CORE_REF) CORE_REF="${value}" ;;
  esac
done < "${VERSION_FILE}"

if [ -z "${CORE_REPO}" ] || [ -z "${CORE_REF}" ]; then
  echo "ERROR: CORE_REPO or CORE_REF missing in ${VERSION_FILE}" >&2
  exit 1
fi

CACHE_DIR="${APP_ROOT}/.core-cache/IronWarden"
mkdir -p "$(dirname "${CACHE_DIR}")"

if [ ! -d "${CACHE_DIR}/.git" ]; then
  git init "${CACHE_DIR}" >&2
  git -C "${CACHE_DIR}" remote add origin "${CORE_REPO}" >&2
fi

CURRENT_HEAD="$(git -C "${CACHE_DIR}" rev-parse HEAD 2>/dev/null || echo "")"
if [ "${CURRENT_HEAD}" != "${CORE_REF}" ]; then
  git -C "${CACHE_DIR}" remote set-url origin "${CORE_REPO}" >&2
  git -C "${CACHE_DIR}" fetch --depth 1 origin "${CORE_REF}" >&2
  git -C "${CACHE_DIR}" checkout --force FETCH_HEAD >&2
fi

echo "${CACHE_DIR}"
