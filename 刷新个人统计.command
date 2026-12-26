#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
report=$(/usr/bin/python3 -B tools/personal_statistics.py)
printf '个人统计已更新至 %s\n' "$report"
open "$report"
