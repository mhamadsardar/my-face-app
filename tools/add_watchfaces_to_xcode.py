#!/usr/bin/env python3
"""Bundle every ios/WatchFaces/*.watchface file into the Runner app.

Run from the project root (Codemagic does this automatically after restoring
binary assets). Idempotent: running it again adds nothing twice.

Why this exists: the ClockKit bridge looks up `<face-id>.watchface` in the
app bundle, so each file must be a Copy Bundle Resources entry in the Xcode
project. Adding that by hand in Xcode for every face is error-prone, so this
script patches project.pbxproj deterministically instead.

File names must match the face ids in lib/main.dart, e.g. `neon.watchface`,
`erbil-citadel.watchface`.
"""

import hashlib
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WATCHFACES_DIR = os.path.join(ROOT, "ios", "WatchFaces")
PBXPROJ = os.path.join(ROOT, "ios", "Runner.xcodeproj", "project.pbxproj")

# Runner target's Resources build phase in the stock Flutter template.
RESOURCES_PHASE_ID = "97C146EC1CF9000F007C117D"
# Runner group (path = Runner), so file paths are relative to ios/Runner/.
RUNNER_GROUP_ID = "97C146F01CF9000F007C117D"


def make_id(seed: str) -> str:
    """Deterministic 24-char uppercase hex id, like Xcode's."""
    return hashlib.md5(seed.encode()).hexdigest()[:24].upper()


def main() -> int:
    if not os.path.isdir(WATCHFACES_DIR):
        print("No ios/WatchFaces folder; nothing to bundle.")
        return 0

    faces = sorted(
        f for f in os.listdir(WATCHFACES_DIR) if f.endswith(".watchface")
    )
    if not faces:
        print("No .watchface files in ios/WatchFaces yet; nothing to bundle.")
        return 0

    with open(PBXPROJ) as fh:
        proj = fh.read()

    added = []
    for filename in faces:
        if not re.fullmatch(r"[A-Za-z0-9_-]+\.watchface", filename):
            print(f"Skipping {filename}: name must match a face id "
                  "(letters, digits, '-' and '_' only).")
            continue
        if f"/* {filename} in Resources */" in proj:
            print(f"{filename}: already bundled.")
            continue

        build_id = make_id(f"build:{filename}")
        ref_id = make_id(f"ref:{filename}")
        rel_path = f"../WatchFaces/{filename}"

        # PBXBuildFile entry
        proj = proj.replace(
            "/* End PBXBuildFile section */",
            f"\t\t{build_id} /* {filename} in Resources */ = "
            f"{{isa = PBXBuildFile; fileRef = {ref_id} /* {filename} */; }};\n"
            "/* End PBXBuildFile section */",
            1,
        )
        # PBXFileReference entry
        proj = proj.replace(
            "/* End PBXFileReference section */",
            f"\t\t{ref_id} /* {filename} */ = "
            f"{{isa = PBXFileReference; lastKnownFileType = file; "
            f"name = {filename}; path = \"{rel_path}\"; "
            f"sourceTree = \"<group>\"; }};\n"
            "/* End PBXFileReference section */",
            1,
        )
        # Runner group child
        group_pattern = re.compile(
            r"(" + RUNNER_GROUP_ID + r" /\* Runner \*/ = \{\n"
            r"\t\t\tisa = PBXGroup;\n\t\t\tchildren = \(\n)"
        )
        proj, n = group_pattern.subn(
            r"\g<1>" + f"\t\t\t\t{ref_id} /* {filename} */,\n", proj, count=1
        )
        if n == 0:
            print(f"ERROR: Runner group not found; cannot add {filename}.")
            return 1
        # Resources build phase file
        phase_pattern = re.compile(
            r"(" + RESOURCES_PHASE_ID + r" /\* Resources \*/ = \{\n"
            r"\t\t\tisa = PBXResourcesBuildPhase;\n"
            r"\t\t\tbuildActionMask = \d+;\n\t\t\tfiles = \(\n)"
        )
        proj, n = phase_pattern.subn(
            r"\g<1>" + f"\t\t\t\t{build_id} /* {filename} in Resources */,\n",
            proj,
            count=1,
        )
        if n == 0:
            print(f"ERROR: Resources phase not found; cannot add {filename}.")
            return 1
        added.append(filename)

    if added:
        with open(PBXPROJ, "w") as fh:
            fh.write(proj)
    print(f"Watch faces bundled: {', '.join(faces)}")
    if added:
        print(f"Newly added to Xcode project: {', '.join(added)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
