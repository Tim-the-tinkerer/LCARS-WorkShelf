#!/bin/bash
cd "$(dirname "$0")" || exit 1
if ! ./build-app.sh "$@"; then
    if [[ -t 0 ]]; then
        read -r -p "Build failed. Press Return to close this window. " _
    fi
    exit 1
fi
