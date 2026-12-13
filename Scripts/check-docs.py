"""Check the generated reference, including initializers synthesized by Swift."""
import json
import sys
from pathlib import Path

graph = json.loads(Path(sys.argv[1]).read_text())
pages = {}
for path in Path(sys.argv[2]).rglob("*.json"):
    page = json.loads(path.read_text())
    if identifier := page.get("metadata", {}).get("externalID"):
        pages[identifier] = page

errors = []
for symbol in graph["symbols"]:
    name = ".".join(symbol["pathComponents"])
    page = pages.get(symbol["identifier"]["precise"], {})
    if not page.get("abstract"):
        errors.append(f"{name} has no reference summary")
    documented = {
        parameter["name"]
        for section in page.get("primaryContentSections", [])
        for parameter in section.get("parameters", [])
    }
    for parameter in symbol.get("functionSignature", {}).get("parameters", []):
        argument = parameter.get("internalName", parameter["name"])
        if argument not in documented:
            errors.append(f"{name} needs documentation for {argument}")
if errors:
    sys.exit("\n".join(sorted(errors)))
print(f"Verified {len(graph['symbols'])} public symbols and their parameters")
