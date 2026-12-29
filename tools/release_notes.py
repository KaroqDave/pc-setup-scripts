"""Publish only the changelog section for the version being packaged."""
from pathlib import Path
import re
import sys


def notes_for(text, version):
    if not re.fullmatch(r"v\d+\.\d+\.\d+", version):
        raise ValueError("Expected a release tag such as v1.9.0")
    sections = re.split(r"^##[ \t]+(.+?)\s*$", text, flags=re.MULTILINE)
    matches = [body.strip() for title, body in zip(sections[1::2], sections[2::2])
               if title == version]
    if len(matches) != 1:
        raise ValueError(f"Expected exactly one ## {version} section in CHANGELOG.md")
    body = matches[0]
    if not re.search(r"^-\s+\S", body, re.MULTILINE) or re.search(r"\b(TODO|TBD|FIXME)\b", body):
        raise ValueError(f"Write release notes for {version} as completed bullet points")
    return body


if __name__ == "__main__":
    print(notes_for(Path("CHANGELOG.md").read_text(encoding="utf-8"), sys.argv[1]))
