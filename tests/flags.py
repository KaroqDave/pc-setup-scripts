"""Public options in the README tables, script headers and parsers must agree."""
from pathlib import Path
import re

root = Path(__file__).resolve().parents[1]
readme = (root / "README.md").read_text()


def flags(text):
    return set(re.findall(r"(?<![\w-])(--?[a-z][a-z0-9-]*)\b", text))


for platform in ("windows", "linux"):
    section = readme.split("\n## " + platform.capitalize() + "\n", 1)[1].split("\n## ", 1)[0]
    table = "\n".join(line.split("|")[1] for line in section.splitlines() if line.startswith("| "))
    documented = flags(table)
    if platform == "windows":
        source = (root / "windows/windows-setup.ps1").read_text()
        header, code = source.split("#>", 1)
        parameters = code.split("param(", 1)[1].split("\n)", 1)[0]
        parsed = {"-" + name for name in re.findall(r"\[(?:switch|string)\]\$(\w+)", parameters)}
        parsed -= {"-resume", "-elevated", "-notweaks"}
    else:
        entry = (root / "linux/linux-setup.sh").read_text()
        common = (root / "linux/lib/common.sh").read_text()
        header, entry_code = entry.split("set -euo pipefail", 1)
        parser = entry_code + "\n" + common.split("run_linux_setup()", 1)[1].split("if $ONLY_APPS && (( ! ${#selected_apps[@]} ));", 1)[0]
        parsed = flags("\n".join(re.findall(r"^\s*(--[a-z0-9|*=-]+)\)", parser, re.M)))
        parsed |= flags("\n".join(re.findall(r"\[\[ .*? == (--[a-z-]+) \]\]", parser)))
    assert parsed == documented, (platform, "README", parsed ^ documented)
    assert parsed <= flags(header), (platform, "help", parsed - flags(header))
    print(platform, len(parsed), "public flags checked")
