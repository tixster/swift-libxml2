#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift package dump-symbol-graph --skip-synthesized-members
catalog=Sources/XML2/XML2.docc
graph=$(find .build -path '*/symbolgraph/XML2.symbols.json' -print -quit)
test -n "$graph"
docc convert "$catalog" --additional-symbol-graph-dir "$(dirname "$graph")" \
    --fallback-bundle-identifier org.swift-libxml2.XML2 --warnings-as-errors \
    --output-dir .build/XML2.doccarchive

python3 Scripts/check-docs.py "$graph" .build/XML2.doccarchive/data/documentation/xml2

# Compile the article examples as an ordinary client, without library flags.
example=.build/DocExamples
mkdir -p "$example/Sources/Example"
cat > "$example/Package.swift" <<'MANIFEST'
// swift-tools-version: 6.4
import PackageDescription
let package = Package(
    name: "Example",
    platforms: [.macOS(.v13)],
    dependencies: [.package(name: "XML2", path: "../..")],
    targets: [.executableTarget(name: "Example", dependencies: [.product(name: "XML2", package: "XML2")])]
)
MANIFEST
python3 Scripts/doc-examples.py "$catalog" "$example/Sources/Example"
swift run --package-path "$example" Example | tee "$example/output.log"
grep -qx "2 books" "$example/output.log"
