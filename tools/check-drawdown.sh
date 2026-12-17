#!/bin/sh
set -eu
cd "$(dirname "$0")/.."

binary=$(mktemp "${TMPDIR:-/tmp}/stocksage-drawdown.XXXXXX")
trap 'rm "$binary"' EXIT
trap 'exit 1' HUP INT TERM

swiftc -swift-version 6 StockSage/Sources/StockSage/StockSageDrawdown.swift \
    tools/CheckDrawdown.swift -o "$binary"
"$binary"
