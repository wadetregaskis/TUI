#!/bin/sh
#
# validate-test-boundaries.sh: each test target stays within its layer, and support code within its guard. What it
# checks, and why, is in validate-test-boundaries.py beside it.
exec python3 "$(dirname "$0")/validate-test-boundaries.py" "$@"
