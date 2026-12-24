#!/usr/bin/env bash
# GitHub gives up on a job after 15 minutes if it has no Mac free, and reports the whole run as
# failed, which emails a "Run failed" even though nothing was tested. This watches the run and,
# shortly before that, cancels it instead. A cancelled run sends no email and is not a pass.
#
# It only cancels when every other job passed, so a real failure is still reported as one.
# It always exits 0: a problem in here must never turn a run red.
#
# Needs GH_TOKEN (actions: write), GITHUB_REPOSITORY, GITHUB_RUN_ID, GITHUB_RUN_ATTEMPT,
# and WATCH_JOB, the display name of the job running this script.
set -uo pipefail

MAX_WAIT="${MAX_WAIT:-800}"   # seconds a Mac job may wait; GitHub gives up at 900
GIVE_UP="${GIVE_UP:-1080}"    # stop watching after this long whatever happens
POLL="${POLL:-20}"
RUN="repos/$GITHUB_REPOSITORY/actions/runs/$GITHUB_RUN_ID"

# Prints one word: started, waiting, stuck (waited too long, all else passed) or unknown.
mac_state() {
  gh api "$RUN/attempts/$GITHUB_RUN_ATTEMPT/jobs?per_page=100" 2>/dev/null |
    jq -r --arg me "$WATCH_JOB" --argjson max "$MAX_WAIT" '
      [.jobs[] | select(.name != $me)] as $jobs
      | [$jobs[] | select(any(.labels[]; startswith("macos")))] as $macs
      | [$macs[] | select(.status != "in_progress" and .status != "completed")] as $waiting
      | if ($macs | length) == 0 then "unknown"
        elif ($waiting | length) == 0 then "started"
        elif any($waiting[]; now - (.created_at | fromdateiso8601) >= $max)
          and all(($jobs - $waiting)[]; .conclusion == "success") then "stuck"
        else "waiting" end' 2>/dev/null || echo unknown
}

while [ "$SECONDS" -lt "$GIVE_UP" ]; do
  STATE=$(mac_state)
  case "$STATE" in
    started)
      echo "A Mac picked up the job."
      exit 0 ;;
    stuck)
      echo "::warning title=iPhone test did not run::GitHub had no Mac free, so nothing was tested. Re-run this workflow to try again."
      echo "GitHub had no Mac free, so the iPhone test **did not run**. This is not a pass. Re-run to try again." >> "${GITHUB_STEP_SUMMARY:-/dev/null}"
      if gh api -X POST "$RUN/cancel" >/dev/null; then
        sleep 60   # GitHub stops this job as part of the cancel
        exit 0
      fi ;;
  esac
  sleep "$POLL"
done
echo "Stopped watching without a Mac picking up the job."
exit 0
