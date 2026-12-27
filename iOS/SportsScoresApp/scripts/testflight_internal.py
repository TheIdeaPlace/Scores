"""Wait until internal TestFlight testers have an uploaded iOS build, and say so.

An upload reaches internal testers without review as soon as Apple has processed it, when
their group gets every build. This waits for the processing, sets "What to Test" if it was
given a file, adds the build to an internal group that doesn't get every build, and prints
where the build stands. It never touches external testers.

Environment:
  ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8   App Store Connect API key
  BUNDLE_ID                               e.g. com.sportsscores.app
  APP_VERSION, BUILD_NUMBER               which build
  NOTES_FILE                              optional, plain text for What to Test
"""

import os
import sys

from testflight_external import WHAT_TO_TEST_LIMIT, call, find_build, set_what_to_test


def main():
    version, number = os.environ["APP_VERSION"], os.environ["BUILD_NUMBER"]
    apps = call("GET", "/apps", params={"filter[bundleId]": os.environ["BUNDLE_ID"]})["data"]
    if not apps:
        sys.exit(f"::error::No app with bundle id {os.environ['BUNDLE_ID']}.")
    app_id = apps[0]["id"]
    build_id = find_build(app_id, version, number)

    notes = os.environ.get("NOTES_FILE", "").strip()
    if notes:
        with open(notes, encoding="utf-8") as f:
            set_what_to_test(build_id, f.read().strip()[:WHAT_TO_TEST_LIMIT])
        print(f"Set What to Test from {notes}.")

    groups = call("GET", f"/apps/{app_id}/betaGroups", params={"limit": 200})["data"]
    internal = [g for g in groups if g["attributes"].get("isInternalGroup")]
    if not internal:
        sys.exit("::error::The app has no internal TestFlight group.")
    for group in internal:
        name = group["attributes"]["name"]
        if group["attributes"].get("hasAccessToAllBuilds"):
            print(f"Internal group {name}: gets every build")
        else:
            call("POST", f"/betaGroups/{group['id']}/relationships/builds",
                 json={"data": [{"type": "builds", "id": build_id}]})
            print(f"Internal group {name}: added the build")

    detail = call("GET", f"/builds/{build_id}/buildBetaDetail")["data"]["attributes"]
    state = detail.get("internalBuildState")
    print(f"Build {version} ({number}) for internal testers: {state}")
    if state not in ("IN_BETA_TESTING", "READY_FOR_BETA_TESTING"):
        sys.exit(f"::error::Internal testers don't have build {version} ({number}): {state}")


if __name__ == "__main__":
    main()
