#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

check_sdk() {
    local sdk
    sdk=$(xcrun --sdk "$1" --show-sdk-path)
    echo "Checking $2"
    swiftc -typecheck -swift-version 6 -module-name XML2 -sdk "$sdk" -target "$2" \
        -enable-experimental-feature Lifetimes \
        -enable-upcoming-feature ApproachableConcurrency \
        -enable-upcoming-feature ExistentialAny \
        -enable-upcoming-feature MemberImportVisibility \
        -enable-upcoming-feature InternalImportsByDefault \
        -I Sources/CLibXML2 -Xcc -I"$sdk/usr/include/libxml2" Sources/XML2/*/*.swift
}

check_sdk iphoneos arm64-apple-ios13.0
check_sdk appletvos arm64-apple-tvos13.0
check_sdk watchos arm64_32-apple-watchos6.0
check_sdk xros arm64-apple-xros1.0
