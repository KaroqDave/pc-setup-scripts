"""Public options in the README tables, script headers and parsers must agree."""
from pathlib import Path
import re

root = Path(__file__).resolve().parents[1]
readme = (root / "README.md").read_text()


def flags(text):
    return set(re.findall(r"(?<![\w-])(--?[a-z][a-z0-9-]*)\b", text))


for os in ("windows", "fedora", "cachyos"):
    section = readme.split("## " + ("CachyOS" if os == "cachyos" else os.capitalize()), 1)[1].split("\n## ", 1)[0]
    table = "\n".join(line.split("|")[1] for line in section.splitlines() if line.startswith("| "))
    documented = flags(table)
    if os == "windows":
        source = (root / "windows/windows-setup.ps1").read_text()
        header, code = source.split("#>", 1)
        parameters = code.split("param(", 1)[1].split("\n)", 1)[0]
        parsed = {"-" + name for name in re.findall(r"\[(?:switch|string)\]\$(\w+)", parameters)}
        parsed -= {"-resume", "-elevated", "-notweaks"}
    else:
        source = (root / os / f"{os}-setup.sh").read_text()
        header, code = source.split("set -euo pipefail", 1)
        parser = code.split("if ! $GAMING && $X3D;", 1)[0]
        parsed = flags("\n".join(re.findall(r"^\s*(--[a-z0-9|*=-]+)\)", parser, re.M)))
        parsed |= flags("\n".join(re.findall(r"\[\[ .*? == (--[a-z-]+) \]\]", parser)))
    assert parsed == documented, (os, "README", parsed ^ documented)
    assert parsed <= flags(header), (os, "help", parsed - flags(header))
    print(os, len(parsed), "public flags checked")
