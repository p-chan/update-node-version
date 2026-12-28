#!/usr/bin/env bats

setup() {
  fixtures="$BATS_TEST_DIRNAME/fixtures"
  main="$BATS_TEST_DIRNAME/../src/main.sh"

  cd "$BATS_TEST_TMPDIR"

  export GITHUB_OUTPUT="$BATS_TEST_TMPDIR/output"
  export UPDATE_NODE_VERSION_INDEX_URL="file://$fixtures/index.json"
  export UPDATE_NODE_VERSION_SCHEDULE_URL="file://$fixtures/schedule.json"
  export UPDATE_NODE_VERSION_VULNS_URL="file://$fixtures/vulns.json"
  # 2026-12-16T00:00:00Z
  export UPDATE_NODE_VERSION_NOW=1797379200

  unset INPUT_PATH INPUT_UPDATE_TYPES INPUT_PULL_REQUEST_BRANCH INPUT_TOKEN GITHUB_API_URL GITHUB_REPOSITORY RUNNER_OS
  # Stay on the current major version unless a test sets a track.
  export INPUT_TRACK=
  export INPUT_UPDATE_TYPES="minor, patch"
  export INPUT_COOLDOWN=3
}

# Prints the value of an output, including multiline values.
output_of() {
  awk -v name="$1" '
    delimiter != "" { if ($0 == delimiter) exit; print; next }
    index($0, name "=") == 1 { print substr($0, length(name) + 2); exit }
    index($0, name "<<") == 1 { delimiter = substr($0, length(name) + 3) }
  ' "$GITHUB_OUTPUT"
}

@test "updates to the latest release of the same major version after the cooldown" {
  echo 24.20.0 >.node-version

  run "$main"

  [ "$status" -eq 0 ]
  # Without a track, newer major versions are not reported as skipped.
  [[ $output != *"Skipped"* ]]
  [ "$(cat .node-version)" = 24.22.0 ]
  [[ $output == *"Waiting for the 3-day cooldown: v24.22.1."* ]]
  [ "$(output_of updated)" = true ]
  [ "$(output_of current-version)" = 24.20.0 ]
  [ "$(output_of new-version)" = 24.22.0 ]
  [ "$(output_of update-type)" = minor ]
  [ "$(output_of security)" = false ]
  [ "$(output_of cves)" = "[]" ]
  [ "$(output_of eol)" = false ]
  [ "$(output_of eol-date)" = 2028-04-30 ]
  [ "$(output_of title)" = "chore(deps): bump Node.js from 24.20.0 to 24.22.0" ]
}

@test "uses a security release without waiting for the cooldown" {
  echo 22.30.0 >.node-version

  run "$main"

  [ "$status" -eq 0 ]
  [ "$(cat .node-version)" = 22.31.0 ]
  [ "$(output_of security)" = true ]
  [ "$(output_of title)" = "chore(deps): [security] bump Node.js from 22.30.0 to 22.31.0" ]
  [ "$(output_of cves | jq -c '[.[].ids[]]')" = '["CVE-2026-0001","NSWG-COR-2"]' ]

  body=$(output_of body)
  [[ $body == *"It is applied without waiting for the 3-day cooldown."* ]]
  [[ $body == *"| [v22.31.0](https://nodejs.org/en/blog/release/v22.31.0) | 2026-12-14 | Yes |"* ]]
  [[ $body != *"v22.31.1"* ]]
  [[ $body == *"| [CVE-2026-0001](https://nodejs.org/en/blog/vulnerability/december-2026-security-releases) | high | Example vulnerability with a \| pipe |"* ]]
  [[ $body != *"CVE-2026-0003"* ]]
  [[ $body == *"| NSWG-COR-2 | low | Example overview without a description |"* ]]
}

@test "reports a security release between the current and new versions" {
  echo 22.30.0 >.node-version
  export INPUT_COOLDOWN=1

  run "$main"

  [ "$status" -eq 0 ]
  [ "$(cat .node-version)" = 22.31.1 ]
  [ "$(output_of security)" = true ]

  body=$(output_of body)
  [[ $body == *"This update includes security fixes."* ]]
  [[ $body != *"without waiting"* ]]
}

@test "lists all releases in the same major version when the current one is not in the index" {
  echo 22.29.0 >.node-version
  export INPUT_COOLDOWN=1

  run "$main"

  [ "$status" -eq 0 ]
  [ "$(cat .node-version)" = 22.31.1 ]
  [ "$(output_of security)" = true ]
  [[ $(output_of body) == *"v22.31.0"* ]]
}

@test "does nothing while all newer releases are in the cooldown" {
  echo 24.22.0 >.node-version

  run "$main"

  [ "$status" -eq 0 ]
  [ "$(cat .node-version)" = 24.22.0 ]
  [[ $output == *"Waiting for the 3-day cooldown: v24.22.1."* ]]
  [ "$(output_of updated)" = false ]
}

@test "uses the latest release without a cooldown by default" {
  echo 24.20.0 >.node-version
  unset INPUT_COOLDOWN

  run "$main"

  [ "$status" -eq 0 ]
  [ "$(cat .node-version)" = 24.22.1 ]
}

@test "reports a patch update" {
  echo 24.22.0 >.node-version
  export INPUT_COOLDOWN=0

  run "$main"

  [ "$status" -eq 0 ]
  [ "$(cat .node-version)" = 24.22.1 ]
  [ "$(output_of update-type)" = patch ]
}

@test "does nothing when up to date" {
  echo 24.22.1 >.node-version

  run "$main"

  [ "$status" -eq 0 ]
  [ "$(cat .node-version)" = 24.22.1 ]
  [[ $output == *"Node.js 24.22.1 in .node-version is up to date."* ]]
  [ "$(output_of updated)" = false ]
  [ "$(output_of new-version)" = 24.22.1 ]
  [ "$(output_of update-type)" = "" ]
  [ "$(output_of title)" = "" ]
  [ "$(output_of body)" = "" ]
}

@test "updates to the newest LTS major version with track lts" {
  echo 22.30.0 >.node-version
  export INPUT_TRACK=lts
  export INPUT_UPDATE_TYPES="major, minor, patch"

  run "$main"

  [ "$status" -eq 0 ]
  [ "$(cat .node-version)" = 26.15.0 ]
  [ "$(output_of update-type)" = major ]
  [ "$(output_of security)" = true ]
  [ "$(output_of cves | jq -c '[.[].ids[]]')" = '["CVE-2026-0001","NSWG-COR-2"]' ]
}

@test "applies an update whose type is in update-types" {
  echo 22.30.0 >.node-version
  export INPUT_TRACK=lts
  export INPUT_UPDATE_TYPES=major

  run "$main"

  [ "$status" -eq 0 ]
  [ "$(cat .node-version)" = 26.15.0 ]
  [ "$(output_of updated)" = true ]
  [ "$(output_of update-type)" = major ]
}

@test "skips an update whose type is not in update-types" {
  echo 24.20.0 >.node-version
  export INPUT_UPDATE_TYPES=patch

  run "$main"

  [ "$status" -eq 0 ]
  [ "$(cat .node-version)" = 24.20.0 ]
  [[ $output == *'::notice::Skipped the minor update of Node.js from 24.20.0 to 24.22.0 in .node-version, because update-types is `patch`.'* ]]
  [[ $output != *"Waiting for the 3-day cooldown"* ]]
  [ "$(output_of updated)" = false ]
  [ "$(output_of new-version)" = 24.20.0 ]
  [ "$(output_of update-type)" = "" ]
  [ "$(output_of security)" = false ]
  [ "$(output_of cves)" = "[]" ]
  [ "$(output_of title)" = "" ]
  [ "$(output_of body)" = "" ]
}

@test "falls back to the newest release of an update type in update-types" {
  echo 22.30.0 >.node-version
  export INPUT_TRACK=lts
  export INPUT_UPDATE_TYPES="minor, patch"

  run "$main"

  [ "$status" -eq 0 ]
  [ "$(cat .node-version)" = 22.31.0 ]
  [[ $output == *'::notice::Skipped the major update of Node.js from 22.30.0 to 26.15.0 in .node-version, because update-types is `minor, patch`.'* ]]
  [[ $output == *"Waiting for the 3-day cooldown: v22.31.1."* ]]
  [ "$(output_of update-type)" = minor ]
  [ "$(output_of security)" = true ]
}

@test "does not wait for a release whose update type is not in update-types" {
  echo 26.14.0 >.node-version
  export INPUT_TRACK=lts
  export INPUT_UPDATE_TYPES=major

  run "$main"

  [ "$status" -eq 0 ]
  [ "$(cat .node-version)" = 26.14.0 ]
  [[ $output == *"Skipped the minor update of Node.js from 26.14.0 to 26.15.0"* ]]
  [[ $output != *"is up to date"* ]]
  [[ $output != *"Waiting for the 3-day cooldown"* ]]
  [ "$(output_of updated)" = false ]
}

@test "accepts update-types separated by commas, spaces or newlines" {
  echo 24.20.0 >.node-version
  export INPUT_UPDATE_TYPES=$'patch,\n minor'

  run "$main"

  [ "$status" -eq 0 ]
  [ "$(cat .node-version)" = 24.22.0 ]
}

@test "does not report a security release from the same day as the current one across major versions" {
  echo 22.31.0 >.node-version
  export INPUT_TRACK=lts
  export INPUT_UPDATE_TYPES="major, minor, patch"

  run "$main"

  [ "$status" -eq 0 ]
  # 26.14.0 would lack the fixes of 22.31.0, so the same-day security release is used.
  [ "$(cat .node-version)" = 26.15.0 ]
  [ "$(output_of security)" = false ]

  body=$(output_of body)
  [[ $body != *"[!IMPORTANT]"* ]]
  [[ $body == *'`26.15.0` is a security release, so it is applied without waiting for the 3-day cooldown.'$'\n'* ]]
}

@test "reports fixed vulnerabilities as security across major versions" {
  echo 22.30.0 >.node-version
  export INPUT_TRACK=latest
  export INPUT_UPDATE_TYPES="major, minor, patch"

  run "$main"

  [ "$status" -eq 0 ]
  [ "$(cat .node-version)" = 27.1.0 ]
  # Neither vulnerability affects 27.x.
  [ "$(output_of cves | jq -c '[.[].ids[]]')" = '["CVE-2026-0001","NSWG-COR-2"]' ]
  [ "$(output_of security)" = true ]
}

@test "does not count a vulnerability as fixed when its patched ranges are not understood" {
  echo 22.30.0 >.node-version
  export INPUT_TRACK=latest
  export INPUT_UPDATE_TYPES="major, minor, patch"
  echo '{"1": {"vulnerable": "22.x", "patched": ">=22.30.0 <23.0.0 || ^27.0.0"}}' >"$BATS_TEST_TMPDIR/vulns.json"
  export UPDATE_NODE_VERSION_VULNS_URL="file://$BATS_TEST_TMPDIR/vulns.json"

  run "$main"

  [ "$status" -eq 0 ]
  [ "$(output_of cves)" = "[]" ]
}

@test "fails on an invalid version without a suggestion when the release index is malformed" {
  echo 24 >.node-version
  echo '[{"version": "v24.21.0"}, "broken"]' >"$BATS_TEST_TMPDIR/index.json"
  export UPDATE_NODE_VERSION_INDEX_URL="file://$BATS_TEST_TMPDIR/index.json"

  run "$main"

  [ "$status" -eq 1 ]
  [[ $output == *'::error::Invalid version `24` in .node-version. Write a full version (major.minor.patch'* ]]
}

@test "fails with a clear message on a malformed release index" {
  echo 24.20.0 >.node-version
  echo '[{"version": "v24.21.0"}, "broken"]' >"$BATS_TEST_TMPDIR/index.json"
  export UPDATE_NODE_VERSION_INDEX_URL="file://$BATS_TEST_TMPDIR/index.json"

  run "$main"

  [ "$status" -eq 1 ]
  [[ $output == *"::error::Failed to read the Node.js release data."* ]]
}

@test "does not count a vulnerability as fixed when its ranges are not understood" {
  echo 22.30.0 >.node-version
  export INPUT_TRACK=latest
  export INPUT_UPDATE_TYPES="major, minor, patch"
  echo '{"1": {"vulnerable": "22.x || >=27.0.0 <27.2.0", "patched": "^22.31.0"}}' >"$BATS_TEST_TMPDIR/vulns.json"
  export UPDATE_NODE_VERSION_VULNS_URL="file://$BATS_TEST_TMPDIR/vulns.json"

  run "$main"

  [ "$status" -eq 0 ]
  [ "$(cat .node-version)" = 27.1.0 ]
  [ "$(output_of cves)" = "[]" ]
}

@test "does not move to a major version whose releases are all in the cooldown" {
  echo 24.20.0 >.node-version
  export INPUT_TRACK=latest
  export INPUT_UPDATE_TYPES="major, minor, patch"
  jq '[{version: "v29.0.0", date: "2026-12-15", lts: false, security: false}] + .' "$BATS_TEST_DIRNAME/fixtures/index.json" >"$BATS_TEST_TMPDIR/index.json"
  export UPDATE_NODE_VERSION_INDEX_URL="file://$BATS_TEST_TMPDIR/index.json"

  run "$main"

  [ "$status" -eq 0 ]
  [ "$(cat .node-version)" = 27.1.0 ]
  [ "$(output_of update-type)" = major ]
  [[ $output == *"Waiting for the 3-day cooldown: v29.0.0."* ]]
}

@test "does not move to a pre-LTS release while the first LTS release is in the cooldown" {
  echo 24.20.0 >.node-version
  export INPUT_TRACK=lts
  export INPUT_UPDATE_TYPES="major, minor, patch"
  jq '[{version: "v29.1.0", date: "2026-12-15", lts: "Next", security: false},
       {version: "v29.0.0", date: "2026-11-01", lts: false, security: false}] + .' \
    "$BATS_TEST_DIRNAME/fixtures/index.json" >"$BATS_TEST_TMPDIR/index.json"
  export UPDATE_NODE_VERSION_INDEX_URL="file://$BATS_TEST_TMPDIR/index.json"

  run "$main"

  [ "$status" -eq 0 ]
  [ "$(cat .node-version)" = 26.15.0 ]
  [[ $output == *"Waiting for the 3-day cooldown: v26.15.1, v29.1.0."* ]]
}

@test "updates within a major version newer than the track" {
  echo 27.0.0 >.node-version
  export INPUT_TRACK=lts
  export INPUT_UPDATE_TYPES="major, minor, patch"

  run "$main"

  [ "$status" -eq 0 ]
  [ "$(cat .node-version)" = 27.1.0 ]
  [ "$(output_of update-type)" = minor ]
}

@test "updates to the newest major version with track latest, ignoring pre-releases" {
  echo 24.20.0 >.node-version
  export INPUT_TRACK=latest
  export INPUT_UPDATE_TYPES="major, minor, patch"

  run "$main"

  [ "$status" -eq 0 ]
  [ "$(cat .node-version)" = 27.1.0 ]
}

@test "lists only releases since the current one when the major version changes" {
  echo 24.22.0 >.node-version
  export INPUT_TRACK=latest
  export INPUT_UPDATE_TYPES="major, minor, patch"
  echo '{}' >"$BATS_TEST_TMPDIR/vulns.json"
  export UPDATE_NODE_VERSION_VULNS_URL="file://$BATS_TEST_TMPDIR/vulns.json"

  run "$main"

  [ "$status" -eq 0 ]
  [ "$(cat .node-version)" = 27.1.0 ]
  [ "$(output_of security)" = false ]

  body=$(output_of body)
  [[ $body == *"v27.1.0"* ]]
  [[ $body != *"v27.0.0"* ]]
}

@test "never downgrades" {
  echo 27.1.0 >.node-version
  export INPUT_TRACK=lts
  export INPUT_UPDATE_TYPES="major, minor, patch"

  run "$main"

  [ "$status" -eq 0 ]
  [ "$(cat .node-version)" = 27.1.0 ]
  [ "$(output_of updated)" = false ]
}

@test "warns when the major version has reached end-of-life" {
  echo 20.19.0 >.node-version

  run "$main"

  [ "$status" -eq 0 ]
  [ "$(cat .node-version)" = 20.20.0 ]
  [[ $output == *"::warning::Node.js 20 reached end-of-life on 2026-04-30"* ]]
  [ "$(output_of eol)" = true ]
  [ "$(output_of eol-date)" = 2026-04-30 ]
  [[ $(output_of body) == *"> [!WARNING]"* ]]
}

@test "keeps a leading v and CRLF line endings" {
  printf 'v24.20.0\r\n' >.node-version

  run "$main"

  [ "$status" -eq 0 ]
  [ "$(od -c .node-version)" = "$(printf 'v24.22.0\r\n' | od -c)" ]
  [ "$(output_of current-version)" = 24.20.0 ]
}

@test "keeps surrounding whitespace" {
  printf '  24.20.0  \n\n' >.node-version

  run "$main"

  [ "$status" -eq 0 ]
  [ "$(od -c .node-version)" = "$(printf '  24.22.0  \n\n' | od -c)" ]
}

@test "keeps a file without a trailing newline" {
  printf '24.20.0' >.node-version

  run "$main"

  [ "$status" -eq 0 ]
  [ "$(od -c .node-version)" = "$(printf '24.22.0' | od -c)" ]
}

@test "updates the file given by path" {
  mkdir app
  echo 24.20.0 >app/.nvmrc
  export INPUT_PATH=app/.nvmrc

  run "$main"

  [ "$status" -eq 0 ]
  [ "$(cat app/.nvmrc)" = 24.22.0 ]
  [[ $(output_of body) == "Update Node.js in \`app/.nvmrc\` from \`24.20.0\` to \`24.22.0\`."* ]]
}

@test "fails on a version without minor and patch" {
  echo 24 >.node-version

  run "$main"

  [ "$status" -eq 1 ]
  [[ $output == *'::error::Invalid version `24` in .node-version. Write a full version such as `24.22.1`'* ]]
  [ "$(cat .node-version)" = 24 ]
}

@test "fails on a version without patch" {
  echo 24.11 >.node-version

  run "$main"

  [ "$status" -eq 1 ]
  [[ $output == *'Invalid version `24.11`'*'`24.22.1`'* ]]
}

@test "fails on a version with leading zeros" {
  echo 24.08.0 >.node-version

  run "$main"

  [ "$status" -eq 1 ]
  [[ $output == *'Invalid version `24.08.0`'* ]]
}

@test "fails on a version with a carriage return inside" {
  printf '24.2\r0.0\n' >.node-version

  run "$main"

  [ "$status" -eq 1 ]
  [[ $output == *"::error::Invalid version"* ]]
}

@test "fails on an alias and suggests the latest LTS release" {
  echo 'lts/*' >.node-version

  run "$main"

  [ "$status" -eq 1 ]
  [[ $output == *'Invalid version `lts/*`'*'`26.15.1`'* ]]
}

@test "warns when the version is not in the release index" {
  echo 24.99.0 >.node-version

  run "$main"

  [ "$status" -eq 0 ]
  [[ $output == *"::warning::Node.js 24.99.0 is not found in the release index."* ]]
  [ "$(output_of updated)" = false ]
}

@test "fails on a runner other than Linux" {
  echo 24.20.0 >.node-version
  export RUNNER_OS=Windows

  run "$main"

  [ "$status" -eq 1 ]
  [[ $output == *"::error::update-node-version supports only Linux runners, but this runner is Windows."* ]]
  [ "$(cat .node-version)" = 24.20.0 ]
}

@test "fails without a track when update-types includes major" {
  echo 24.20.0 >.node-version
  # The runner passes an empty value for an omitted input.
  export INPUT_TRACK=
  unset INPUT_UPDATE_TYPES

  run "$main"

  [ "$status" -eq 1 ]
  [[ $output == *'::error::The `track` input is required when `update-types` includes `major`.'* ]]
  [ "$(cat .node-version)" = 24.20.0 ]
}

@test "fails on the removed track major" {
  echo 24.20.0 >.node-version
  export INPUT_TRACK=major

  run "$main"

  [ "$status" -eq 1 ]
  [[ $output == *'::error::`track: major` was removed.'* ]]
  [ "$(cat .node-version)" = 24.20.0 ]
}

@test "fails on an invalid track" {
  echo 24.20.0 >.node-version
  export INPUT_TRACK=current

  run "$main"

  [ "$status" -eq 1 ]
  [[ $output == *'::error::Invalid track `current`'* ]]
}

@test "fails on invalid update-types" {
  echo 24.20.0 >.node-version

  for value in "" "major, current"; do
    export INPUT_UPDATE_TYPES=$value

    run "$main"

    [ "$status" -eq 1 ]
    [[ $output == *"::error::Invalid update-types \`$value\`."* ]]
  done
}

@test "fails on an invalid cooldown" {
  echo 24.20.0 >.node-version
  export INPUT_COOLDOWN=-1

  run "$main"

  [ "$status" -eq 1 ]
  [[ $output == *'::error::Invalid cooldown `-1`'* ]]
}

@test "fails on a cooldown that is too large" {
  echo 24.20.0 >.node-version
  export INPUT_COOLDOWN=99999999999999999999

  run "$main"

  [ "$status" -eq 1 ]
  [[ $output == *'::error::Invalid cooldown'* ]]
}

@test "fails when the file does not exist" {
  run "$main"

  [ "$status" -eq 1 ]
  [[ $output == *"::error::File not found: .node-version"* ]]
}

@test "fails when the release index is unavailable" {
  echo 24.20.0 >.node-version
  export UPDATE_NODE_VERSION_INDEX_URL="file://$BATS_TEST_TMPDIR/missing.json"

  run "$main"

  [ "$status" -eq 1 ]
  [[ $output == *"::error::Failed to fetch the Node.js release index"* ]]
}

@test "fails when the release index is not an array" {
  echo 24.20.0 >.node-version
  echo '{"message": "Not Found"}' >"$BATS_TEST_TMPDIR/error.json"
  export UPDATE_NODE_VERSION_INDEX_URL="file://$BATS_TEST_TMPDIR/error.json"

  run "$main"

  [ "$status" -eq 1 ]
  [[ $output == *"::error::Failed to fetch the Node.js release index"* ]]
}

@test "fails when the release index is empty" {
  echo 24.20.0 >.node-version
  echo '[]' >"$BATS_TEST_TMPDIR/empty.json"
  export UPDATE_NODE_VERSION_INDEX_URL="file://$BATS_TEST_TMPDIR/empty.json"

  run "$main"

  [ "$status" -eq 1 ]
  [[ $output == *"::error::"*"release index"* ]]
}

@test "fails when the release index has no stable releases" {
  echo 24.20.0 >.node-version
  echo '[{"version": "v28.0.0-alpha.0", "date": "2026-12-15", "lts": false, "security": false}]' >"$BATS_TEST_TMPDIR/pre.json"
  export UPDATE_NODE_VERSION_INDEX_URL="file://$BATS_TEST_TMPDIR/pre.json"

  run "$main"

  [ "$status" -eq 1 ]
  [[ $output == *"::error::The Node.js release index from"*"has no stable releases."* ]]
}

@test "still updates when the schedule is unavailable" {
  echo 20.19.0 >.node-version
  export UPDATE_NODE_VERSION_SCHEDULE_URL="file://$BATS_TEST_TMPDIR/missing.json"

  run "$main"

  [ "$status" -eq 0 ]
  [[ $output == *"::warning::Failed to fetch the Node.js release schedule"* ]]
  [ "$(cat .node-version)" = 20.20.0 ]
  [ "$(output_of eol)" = false ]
  [ "$(output_of eol-date)" = "" ]
}

@test "ignores unexpected contents in the optional data" {
  echo 22.30.0 >.node-version
  echo '{"v22": {"end": 1}}' >"$BATS_TEST_TMPDIR/schedule.json"
  echo '{"1": {"cve": "CVE-2026-0001", "vulnerable": 22, "patched": ["^22.31.0"]}, "2": "broken"}' >"$BATS_TEST_TMPDIR/vulns.json"
  export UPDATE_NODE_VERSION_SCHEDULE_URL="file://$BATS_TEST_TMPDIR/schedule.json"
  export UPDATE_NODE_VERSION_VULNS_URL="file://$BATS_TEST_TMPDIR/vulns.json"

  run "$main"

  [ "$status" -eq 0 ]
  [ "$(cat .node-version)" = 22.31.0 ]
  [ "$(output_of eol-date)" = "" ]
  [ "$(output_of cves)" = "[]" ]
}

@test "still updates when the vulnerability data is unavailable" {
  echo 22.30.0 >.node-version
  export UPDATE_NODE_VERSION_VULNS_URL="file://$BATS_TEST_TMPDIR/missing.json"

  run "$main"

  [ "$status" -eq 0 ]
  [[ $output == *"::warning::Failed to fetch the Node.js vulnerability data"* ]]
  [ "$(cat .node-version)" = 22.31.0 ]
  [ "$(output_of cves)" = "[]" ]
}

@test "treats only a boolean true as a security release" {
  echo 24.21.0 >.node-version
  echo '[{"version": "v24.22.0", "date": "2026-12-15", "lts": "Krypton", "security": "false"}, {"version": "v24.21.0", "date": "2026-11-01", "lts": "Krypton", "security": false}]' >"$BATS_TEST_TMPDIR/index.json"
  export UPDATE_NODE_VERSION_INDEX_URL="file://$BATS_TEST_TMPDIR/index.json"

  run "$main"

  [ "$status" -eq 0 ]
  [ "$(output_of updated)" = false ]
}

@test "fails when the release index has more than one JSON value" {
  echo 24.20.0 >.node-version
  { echo '[]'; cat "$fixtures/index.json"; } >"$BATS_TEST_TMPDIR/index.json"
  export UPDATE_NODE_VERSION_INDEX_URL="file://$BATS_TEST_TMPDIR/index.json"

  run "$main"

  [ "$status" -eq 1 ]
  [[ $output == *"::error::Failed to fetch the Node.js release index"* ]]
}

# Serves $BATS_TEST_TMPDIR/api as the GitHub API. Query strings are ignored.
start_api() {
  mkdir -p "$BATS_TEST_TMPDIR/api/repos/owner/repo/issues"
  python3 -c '
import http.server, socketserver, sys, os
os.chdir(sys.argv[1])
class Handler(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *args): pass
with socketserver.TCPServer(("127.0.0.1", 0), Handler) as server:
    open(sys.argv[2], "w").write(str(server.server_address[1]))
    server.serve_forever()
' "$BATS_TEST_TMPDIR/api" "$BATS_TEST_TMPDIR/port" 3>&- &
  api_pid=$!
  for _ in $(seq 50); do
    [[ -s $BATS_TEST_TMPDIR/port ]] && break
    sleep 0.1
  done
  [[ -s $BATS_TEST_TMPDIR/port ]]
  export GITHUB_API_URL="http://127.0.0.1:$(cat "$BATS_TEST_TMPDIR/port")"
  export GITHUB_REPOSITORY=owner/repo
  export INPUT_PULL_REQUEST_BRANCH=update-node-version
}

teardown() {
  if [[ -n ${api_pid:-} ]]; then
    kill "$api_pid" 2>/dev/null || true
  fi
}

# Writes a pull request for the version with the given state and close events.
add_pull() {
  local number=$1 state=$2 version=$3 merged=$4 events=$5
  local pulls="$BATS_TEST_TMPDIR/api/repos/owner/repo/pulls"
  [[ -f $pulls ]] || echo '[]' >"$pulls"
  jq --argjson number "$number" --arg state "$state" --arg version "$version" --arg merged "$merged" '
    . + [{number: $number, state: $state, merged_at: (if $merged == "" then null else $merged end),
          body: "Update.\n\n<!-- update-node-version: \({path: ".node-version", version: $version} | tojson) -->"}]
  ' "$pulls" >"$pulls.tmp" && mv "$pulls.tmp" "$pulls"
  mkdir -p "$BATS_TEST_TMPDIR/api/repos/owner/repo/issues/$number"
  echo "$events" >"$BATS_TEST_TMPDIR/api/repos/owner/repo/issues/$number/events"
}

@test "includes the version in the pull request body" {
  echo 24.20.0 >.node-version

  run "$main"

  [ "$status" -eq 0 ]
  [[ $(output_of body) == *'<!-- update-node-version: {"path":".node-version","version":"24.22.0"} -->' ]]
}

@test "skips a version whose pull request was closed without merging" {
  echo 24.20.0 >.node-version
  start_api
  add_pull 3 closed 24.22.0 "" '[
    {"event": "closed", "actor": {"login": "user"}, "created_at": "2026-12-10T00:00:00Z"},
    {"event": "head_ref_deleted", "actor": {"login": "github-actions[bot]"}, "created_at": "2026-12-11T00:00:00Z"}]'

  run "$main"

  [ "$status" -eq 0 ]
  [ "$(cat .node-version)" = 24.20.0 ]
  [[ $output == *"::notice::Skipped the update of Node.js to 24.22.0, because pull request #3 for it was closed without merging."* ]]
  [[ $output != *"is up to date"* ]]
  [[ $output == *"Waiting for the 3-day cooldown: v24.22.1."* ]]
  [ "$(output_of updated)" = false ]
  [ "$(output_of new-version)" = 24.20.0 ]
  [ "$(output_of title)" = "" ]
}

@test "updates when the closed pull request was for another version" {
  echo 24.20.0 >.node-version
  start_api
  add_pull 3 closed 24.21.0 "" '[{"event": "closed", "actor": {"login": "user"}, "created_at": "2026-12-10T00:00:00Z"}]'

  run "$main"

  [ "$status" -eq 0 ]
  [ "$(cat .node-version)" = 24.22.0 ]
}

@test "updates when the pull request was closed by deleting its branch" {
  echo 24.20.0 >.node-version
  start_api
  # GitHub records the close first, a second before the branch deletion.
  add_pull 3 closed 24.22.0 "" '[
    {"event": "closed", "actor": {"login": "github-actions[bot]"}, "created_at": "2026-12-10T23:59:59Z"},
    {"event": "head_ref_deleted", "actor": {"login": "github-actions[bot]"}, "created_at": "2026-12-11T00:00:00Z"}]'

  run "$main"

  [ "$status" -eq 0 ]
  [ "$(cat .node-version)" = 24.22.0 ]
}

@test "updates when the pull request was merged or another one is open" {
  echo 24.20.0 >.node-version
  start_api
  add_pull 3 closed 24.22.0 "2026-12-10T00:00:00Z" '[{"event": "closed", "actor": {"login": "user"}, "created_at": "2026-12-10T00:00:00Z"}]'

  run "$main"

  [ "$(cat .node-version)" = 24.22.0 ]

  echo 24.20.0 >.node-version
  add_pull 4 closed 24.22.0 "" '[{"event": "closed", "actor": {"login": "user"}, "created_at": "2026-12-11T00:00:00Z"}]'
  add_pull 5 open 24.22.0 "" '[]'

  run "$main"

  [ "$status" -eq 0 ]
  [ "$(cat .node-version)" = 24.22.0 ]
}

@test "updates with a warning when the pull requests cannot be read" {
  echo 24.20.0 >.node-version
  start_api

  run "$main"

  [ "$status" -eq 0 ]
  [[ $output == *"::warning::Failed to read the pull requests on update-node-version, so closed pull requests are not checked."* ]]
  [ "$(cat .node-version)" = 24.22.0 ]
}

@test "skips a version closed again by a person after a reopen" {
  echo 24.20.0 >.node-version
  start_api
  add_pull 3 closed 24.22.0 "" '[
    {"event": "closed", "actor": {"login": "user"}, "created_at": "2026-12-10T00:00:00Z"},
    {"event": "head_ref_deleted", "actor": {"login": "github-actions[bot]"}, "created_at": "2026-12-11T00:00:00Z"},
    {"event": "head_ref_restored", "actor": {"login": "user"}, "created_at": "2026-12-12T00:00:00Z"},
    {"event": "reopened", "actor": {"login": "user"}, "created_at": "2026-12-12T00:00:10Z"},
    {"event": "closed", "actor": {"login": "user"}, "created_at": "2026-12-13T00:00:00Z"}]'

  run "$main"

  [ "$status" -eq 0 ]
  [ "$(cat .node-version)" = 24.20.0 ]
}

@test "does not skip a version closed for another path" {
  mkdir app
  echo 24.20.0 >app/.node-version
  export INPUT_PATH=app/.node-version
  start_api
  add_pull 3 closed 24.22.0 "" '[{"event": "closed", "actor": {"login": "user"}, "created_at": "2026-12-10T00:00:00Z"}]'

  run "$main"

  [ "$status" -eq 0 ]
  [ "$(cat app/.node-version)" = 24.22.0 ]
}

@test "updates with a warning when the events cannot be read" {
  echo 24.20.0 >.node-version
  start_api
  add_pull 3 closed 24.22.0 "" '[]'
  rm "$BATS_TEST_TMPDIR/api/repos/owner/repo/issues/3/events"

  run "$main"

  [ "$status" -eq 0 ]
  [[ $output == *"::warning::Failed to read the pull requests on update-node-version"* ]]
  [ "$(cat .node-version)" = 24.22.0 ]
}

@test "updates with a warning without GITHUB_REPOSITORY" {
  echo 24.20.0 >.node-version
  export INPUT_PULL_REQUEST_BRANCH=update-node-version

  run "$main"

  [ "$status" -eq 0 ]
  [[ $output == *"::warning::GITHUB_REPOSITORY is not set"* ]]
  [ "$(cat .node-version)" = 24.22.0 ]
}

@test "skips a version closed by a person who then deleted its branch" {
  echo 24.20.0 >.node-version
  start_api
  add_pull 3 closed 24.22.0 "" '[
    {"event": "closed", "actor": {"login": "user"}, "created_at": "2026-12-10T00:00:00Z"},
    {"event": "head_ref_deleted", "actor": {"login": "user"}, "created_at": "2026-12-10T00:00:08Z"}]'

  run "$main"

  [ "$status" -eq 0 ]
  [ "$(cat .node-version)" = 24.20.0 ]
}
