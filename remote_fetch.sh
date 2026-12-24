#!/usr/bin/env bash
# Bash entry point for remote_fetch.py; keep command generation in one place.
set -euo pipefail

# Resolve symlinks so an entry point in /usr/local/bin can find its companion.
script_path="${BASH_SOURCE[0]}"
while [[ -L "$script_path" ]]; do
  script_dir="$(cd -P -- "$(dirname -- "$script_path")" && pwd)"
  script_path="$(readlink -- "$script_path")"
  if [[ "$script_path" != /* ]]; then
    script_path="$script_dir/$script_path"
  fi
done
script_dir="$(cd -P -- "$(dirname -- "$script_path")" && pwd)"
python_script="$script_dir/remote_fetch.py"

if [[ ! -r "$python_script" ]]; then
  printf 'Error: remote_fetch.py must be readable next to remote_fetch.sh: %s\n' "$python_script" >&2
  exit 1
fi

for python_cmd in python3 python; do
  if command -v "$python_cmd" >/dev/null 2>&1 &&
     "$python_cmd" -c 'import sys; sys.exit(sys.version_info < (3, 9))' >/dev/null 2>&1; then
    exec "$python_cmd" "$python_script" "$@"
  fi
done

printf 'Error: Python 3.9 or newer is required (python3 or python on PATH).\n' >&2
exit 1
