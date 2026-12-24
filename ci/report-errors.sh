#!/bin/bash
# Turns compiler and test failures in build/logs into one GitHub annotation, readable without a login.
found=$(grep -hE '(error|fatal error): |^\*\* .* FAILED|Testing failed|Fatal error' build/logs/*.log 2>/dev/null |
  sed "s#$GITHUB_WORKSPACE/##g" | awk '!seen[$0]++' | head -40)
[ -n "$found" ] || found=$(tail -n 25 build/logs/*.log 2>/dev/null)
found=${found//'%'/%25}
found=${found//$'\r'/}
echo "::error title=Build errors::${found//$'\n'/%0A}"
