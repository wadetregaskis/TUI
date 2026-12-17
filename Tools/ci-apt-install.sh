#!/usr/bin/env sh
# Retry apt-get update + install to ride out transient Ubuntu mirror 404s
# caused by package index rotation between update and fetch.
set -eu

attempts=3
attempt=1
while :; do
    if apt-get -o Acquire::Retries=3 update && apt-get -o Acquire::Retries=3 install -y "$@"; then
        exit 0
    fi
    if [ "$attempt" -ge "$attempts" ]; then
        echo "ci-apt-install: failed after $attempts attempts: $*" >&2
        exit 1
    fi
    echo "ci-apt-install: attempt $attempt failed; refreshing apt lists and retrying..." >&2
    rm -rf /var/lib/apt/lists/*
    apt-get clean || true
    sleep $((attempt * 3))
    attempt=$((attempt + 1))
done
