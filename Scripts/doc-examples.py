"""Run each article snippet in its own scope, with only its declared imports."""
import re
import sys
from pathlib import Path

catalog, output = map(Path, sys.argv[1:])
calls = []
for article in sorted(catalog.glob("*.md")):
    snippets = re.findall(r"^```swift\n(.*?)^```", article.read_text(), re.M | re.S)
    for index, code in enumerate(snippets, start=1):
        name = f"example{article.stem}{index}"
        imports, body = [], []
        for line in code.splitlines():
            if line.lstrip().startswith(("import ", "#if ", "#else", "#endif")):
                imports.append(line)
            else:
                body.append(line)
        source = "\n".join(imports + [f"func {name}() async throws {{"] + body + ["}"])
        (output / f"{name}.swift").write_text(source + "\n")
        calls.append(f"try await {name}()")
(output / "main.swift").write_text("\n".join(calls) + "\n")
print(f"Extracted {len(calls)} Swift examples")
