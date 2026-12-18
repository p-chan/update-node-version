# Resolves the Node.js version to update to and builds the outputs.
#
# Arguments:
#   $current  - the current version, e.g. "24.10.0" (without a leading "v")
#   $track    - "lts", "latest", or "" to stay on the current major version
#   $updateTypes - the update types to apply, e.g. ["major", "minor", "patch"]
#   $cooldown - days a non-security release must age before it is used
#   $now      - the current time in seconds since the epoch
#   $dismissed - versions not to update to, because their pull requests were closed
#   $path     - the path of the updated file, used in the pull request body
#   $index    - https://nodejs.org/dist/index.json
#   $schedule - https://github.com/nodejs/Release/blob/main/schedule.json
#   $vulns    - https://github.com/nodejs/security-wg/blob/main/vuln/core/index.json

include "dates";

def ver: ltrimstr("v") | split(".") | map(tonumber);
def vstr: map(tostring) | join(".");
# The part of the version that changes from $c, for a release with .v.
def updateType($c):
  if .v[0] != $c[0] then "major" elif .v[1] != $c[1] then "minor" else "patch" end;

# security-wg uses ranges such as "22.x || 24.x" and "^22.23.4 || ^24.22.1".
# Other forms are ignored, because the data is only used to describe the update.
def ranges: split("||") | map(gsub("^\\s+|\\s+$"; ""));
def affects($v): (.vulnerable // "") | tostring | ranges | any(.[]; . == "\($v[0]).x");
# Whether every range is understood, so that not matching a range is reliable.
def understood:
  ((.vulnerable // "") | tostring | ranges | all(.[]; test("^[0-9]+\\.x$")))
  and ((.patched // "") | tostring | ranges | all(.[]; . == "" or test("^\\^[0-9]+\\.[0-9]+\\.[0-9]+$")));
def patched($v):
  (.patched // "")
  | tostring
  | ranges
  | any(.[];
      test("^\\^[0-9]+\\.[0-9]+\\.[0-9]+$")
      and ((ltrimstr("^") | ver) as $p | $p[0] == $v[0] and $v >= $p));

def cell: tostring | gsub("[\r\n]+"; " ") | gsub("\\|"; "\\|");

($current | ver) as $cur
| ($now / 86400 | floor) as $today
| [$index[0][]
    | select(.version | test("^v[0-9]+\\.[0-9]+\\.[0-9]+$"))
    | . + {v: (.version | ver), security: (.security == true)}] as $stable
# Releases that are past the cooldown, or skip it as security releases.
| [$stable[] | select(.security or $today - (.date | days) >= $cooldown)] as $ready
| def trackMajor($releases):
    if $track == "" then $cur[0]
    elif $track == "lts" then [$releases[] | select(.lts != false) | .v[0]] | max
    else [$releases[] | .v[0]] | max
    end;
# The track moves only to a major version with a ready release. Releases of a
# newer major version that the track would move to after the cooldown are only
# reported as pending.
  trackMajor($ready) as $major
| trackMajor($stable) as $newestMajor
| (first($stable[] | select(.v == $cur) | .date) // null) as $currentDate
# Releases of the current major version are always candidates, for when major
# updates are not in update-types, and when the current major version is newer
# than the track.
# When the major version changes, releases of the new major version up to the
# release date of the current version are not newer than the current one. Their
# fixes are usually in the current version too, released on the same day, so
# they are not reported as security releases. They still skip the cooldown, so
# the update does not go back to a release without those fixes.
| [$stable[]
   | . + {pendingOnly: (.v[0] == $newestMajor and .v[0] != $major and .v[0] != $cur[0])}
   | select((.v[0] == $major or .v[0] == $cur[0]
             or (.pendingOnly and ($track != "lts" or .lts != false)))
            and .v > $cur)
   | . + {
       type: updateType($cur),
       ready: (.security or $today - (.date | days) >= $cooldown),
       later: (.v[0] == $cur[0] or $currentDate == null or .date > $currentDate)
     }
   | . + {allowed: (.type as $t | any($updateTypes[]; . == $t))}] as $newer
| ([$newer[] | select(.allowed and .ready and (.pendingOnly | not))] | max_by(.v)) as $candidate
# A dismissed version is not updated to, and older releases are not used
# instead, like Dependabot does for a closed pull request.
| ($candidate != null and any($dismissed[]; . == ($candidate.v | vstr))) as $isDismissed
| (if $isDismissed then null else $candidate end) as $target
| (if $target then $target.v else $cur end) as $new
| (if $candidate then $candidate.v else $cur end) as $chosen
| ([$newer[] | select(.v[0] == $new[0] and .v <= $new and (.later or .v == $new))] | sort_by(.v)) as $releases
| ([$newer[] | select(.allowed and (.ready | not) and .v > $chosen)] | sort_by(.v) | map(.version)) as $pending
# The newest ready release that is not applied because of its update type.
| ([$newer[] | select((.allowed | not) and .ready and (.pendingOnly | not) and .v > $chosen)] | max_by(.v)) as $skipped
| ($target != null and $target.security and $today - ($target.date | days) < $cooldown) as $skippedCooldown
# The schedule and the vulnerability data are optional, so unexpected contents
# are ignored. Type checks are used instead of try, which catches errors from
# later in the program in jq 1.6.
| ($schedule[0]["v\($new[0])"]
   | if type == "object" then .end else null end
   | if type == "string" and test("^[0-9]{4}-[0-9]{2}-[0-9]{2}$") then . else null end) as $eolDate
| ($eolDate != null and ($eolDate | days) <= $today) as $eol
| (if $target then
     [$vulns[0] | to_entries[]
       | .key as $key
       | .value
       | select(type == "object")
       # Moving to a major version that is not affected also fixes a vulnerability.
       | select(understood and affects($cur) and (patched($cur) | not) and ((affects($new) | not) or patched($new)))
       | {
           ids: ([.cve[]? | strings] | if length > 0 then . else ["NSWG-COR-\($key)"] end),
           severity: (.severity // "unknown" | tostring),
           # Some entries have only an overview, whose first line works as a summary.
           description: (
             if (.description // "") != "" then .description | tostring
             else .overview // "" | tostring | split("\n") | map(select(. != "")) | first // ""
             end
           ),
           url: ((.ref | strings) // null)
         }]
   else [] end) as $cves
| (any($releases[]; .security and .later) or ($cves | length) > 0) as $security
| ($new | vstr) as $newVersion
| {
    updated: ($target != null),
    dismissed: (if $isDismissed then $candidate.v | vstr else null end),
    known: any($stable[]; .v == $cur),
    current: $current,
    new: $newVersion,
    updateType: (if $target then $target.type else "" end),
    skipped: (if $skipped then {version: ($skipped.v | vstr), type: $skipped.type} else null end),
    major: $new[0],
    security: $security,
    pending: $pending,
    cves: $cves,
    eol: $eol,
    eolDate: $eolDate,
    title: (if $target then "chore(deps): \(if $security then "[security] " else "" end)bump Node.js from \($current) to \($newVersion)" else "" end),
    body: (if $target then
      [
        "Update Node.js in `\($path)` from `\($current)` to `\($newVersion)`.",
        (if $security then
          "> [!IMPORTANT]\n> This update includes security fixes."
          + (if $skippedCooldown then " It is applied without waiting for the \($cooldown)-day cooldown." else "" end)
        elif $skippedCooldown then
          "> [!NOTE]\n> `\($newVersion)` is a security release, so it is applied without waiting for the \($cooldown)-day cooldown."
        else empty end),
        (if $eol then
          "> [!WARNING]\n> Node.js \($new[0]) reached end-of-life on \($eolDate) and no longer receives security updates. Consider upgrading to a supported major version."
        else empty end),
        ([
          "## Releases",
          "",
          "| Version | Date | Security release |",
          "| --- | --- | --- |",
          ($releases[]
            | "| [\(.version)](https://nodejs.org/en/blog/release/\(.version)) | \(.date) | \(if .security then "Yes" else "No" end) |")
        ] | join("\n")),
        (if ($cves | length) > 0 then
          [
            "## Fixed vulnerabilities",
            "",
            "| ID | Severity | Description |",
            "| --- | --- | --- |",
            ($cves[] as $c
              | ($c.ids | map(if $c.url then "[\(.)](\($c.url))" else . end) | join(", ")) as $ids
              | "| \($ids) | \($c.severity | cell) | \($c.description | cell) |")
          ] | join("\n")
        else empty end),
        "---\n\n<sub>Generated by [update-node-version](https://github.com/p-chan/update-node-version).</sub>",
        # Read back to find the version of a closed pull request.
        "<!-- update-node-version: \({path: $path, version: $newVersion} | tojson) -->"
      ] | join("\n\n")
    else "" end)
  }
