#!/usr/bin/env bash
set -euo pipefail

project_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
source_dir="$project_dir/rps"
build_dir="$project_dir/build/quartus"

mkdir -p -- "$build_dir"
cp -- "$source_dir/rps.qpf" "$build_dir/rps.qpf"

# Resolve design and constraint files relative to the build-local project.
sed -E 's@^set_global_assignment -name (VERILOG_FILE|SDC_FILE) @&../../rps/@' \
    "$source_dir/rps.qsf" > "$build_dir/rps.qsf"

cd -- "$build_dir"
exec quartus_sh --flow compile rps
