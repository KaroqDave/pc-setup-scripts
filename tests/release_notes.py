"""Exercise the same note selection used before publication."""
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from release_notes import notes_for

version = "v1.9.0"
heading = "## " + version + "\n"
good = heading + "\n### Changes\n\n- Updated setup.\n"
assert notes_for(good + "## v1.8.0\n- Older.\n", version) == "### Changes\n\n- Updated setup."
for invalid in (heading, heading + "### Changes", heading + "- TBD", good + good,
                "## v1.9.01\n- Different version.", "## v1.8.0\n- Old."):
    try:
        notes_for(invalid, version)
    except ValueError:
        continue
    raise AssertionError(invalid)
print("Release note checks passed")
