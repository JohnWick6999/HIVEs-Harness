#!/bin/bash
# 私有离线回放评测 Lab:不调用模型/付费 API。
# 用法: scripts/eval.sh capture <run-id> [name]
#       scripts/eval.sh run [--limit N]
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/toolchain.sh
exec swift run HiveHarnessEval "$@"
