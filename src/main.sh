#!/usr/bin/env bash
set -euo pipefail

file=${INPUT_PATH:-.node-version}
track=${INPUT_TRACK:-}
cooldown=${INPUT_COOLDOWN:-3}
update_types=${INPUT_UPDATE_TYPES-major, minor, patch}
pr_branch=${INPUT_PULL_REQUEST_BRANCH:-}
token=${INPUT_TOKEN:-}

index_url=${UPDATE_NODE_VERSION_INDEX_URL:-https://nodejs.org/dist/index.json}
schedule_url=${UPDATE_NODE_VERSION_SCHEDULE_URL:-https://raw.githubusercontent.com/nodejs/Release/main/schedule.json}
vulns_url=${UPDATE_NODE_VERSION_VULNS_URL:-https://raw.githubusercontent.com/nodejs/security-wg/main/vuln/core/index.json}
now=${UPDATE_NODE_VERSION_NOW:-$(date +%s)}
api_url=${GITHUB_API_URL:-https://api.github.com}

script_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

# Escapes a message for a workflow command.
# Replacements are kept in variables, because bash 3.2 keeps quotes in them.
escape() {
  local percent=% percent_encoded=%25 cr_encoded=%0D lf_encoded=%0A
  local s=${1//$percent/$percent_encoded}
  s=${s//$'\r'/$cr_encoded}
  printf '%s' "${s//$'\n'/$lf_encoded}"
}

error() {
  echo "::error::$(escape "$1")"
  exit 1
}

warning() {
  echo "::warning::$(escape "$1")"
}

notice() {
  echo "::notice::$(escape "$1")"
}

output() {
  local name=$1 value=$2 delimiter
  if [[ $value == *$'\n'* ]]; then
    delimiter="EOF_$(od -An -N8 -tx1 /dev/urandom | tr -d ' \n')"
    printf '%s<<%s\n%s\n%s\n' "$name" "$delimiter" "$value" "$delimiter" >>"${GITHUB_OUTPUT:-/dev/null}"
  else
    printf '%s=%s\n' "$name" "$value" >>"${GITHUB_OUTPUT:-/dev/null}"
  fi
}

# Downloads JSON of the given type, with an optional curl config file. The
# contents are checked too, because some curl versions exit with 0 on errors
# when retrying.
fetch() {
  rm -f "$2"
  # With a config file, which holds the token, --disable ignores the default
  # curl config, which could log the token.
  curl ${4:+--disable --config "$4"} --fail --silent --show-error --location --retry 3 --output "$2" "$1" &&
    [[ -s $2 ]] &&
    jq -e -s --arg type "$3" 'length == 1 and (.[0] | type == $type)' "$2" >/dev/null 2>&1
}

if [[ -n ${RUNNER_OS:-} && $RUNNER_OS != Linux ]]; then
  error "update-node-version supports only Linux runners, but this runner is $RUNNER_OS."
fi

# Accepts a list separated by commas, spaces or newlines.
update_types_json=$(jq -R -s -c '[splits("[,[:space:]]+")] | map(select(. != "")) | unique' <<<"$update_types")
if ! jq -e 'length > 0 and all(.[]; . == "major" or . == "minor" or . == "patch")' <<<"$update_types_json" >/dev/null; then
  error "Invalid update-types \`$update_types\`. Use one or more of \`major\`, \`minor\` and \`patch\`, separated by commas."
fi

# The track is where major updates go, so it is needed only for them. Without
# it, updates stay on the current major version.
case $track in
lts | latest) ;;
major) error "\`track: major\` was removed. To stay on the current major version, remove \`track\` and remove \`major\` from \`update-types\`, such as \`minor, patch\`." ;;
"")
  if jq -e 'any(.[]; . == "major")' <<<"$update_types_json" >/dev/null; then
    error "The \`track\` input is required when \`update-types\` includes \`major\`. Use \`lts\` or \`latest\`, or set \`update-types\` to \`minor, patch\` to stay on the current major version."
  fi
  ;;
*) error "Invalid track \`$track\`. Use \`lts\` or \`latest\`." ;;
esac

if [[ ! $cooldown =~ ^[0-9]{1,4}$ ]]; then
  error "Invalid cooldown \`$cooldown\`. Use a number of days from 0 to 9999."
fi
cooldown=$((10#$cooldown))

if [[ ! -f $file ]]; then
  error "File not found: $file"
fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

if ! fetch "$index_url" "$tmp/index.json" array; then
  error "Failed to fetch the Node.js release index from $index_url."
fi

if ! jq -e 'any(.[]; .version? | strings | test("^v[0-9]+\\.[0-9]+\\.[0-9]+$"))' "$tmp/index.json" >/dev/null; then
  error "The Node.js release index from $index_url has no stable releases."
fi

if ! fetch "$schedule_url" "$tmp/schedule.json" object; then
  warning "Failed to fetch the Node.js release schedule from $schedule_url. End-of-life is not checked."
  echo '{}' >"$tmp/schedule.json"
fi

if ! fetch "$vulns_url" "$tmp/vulns.json" object; then
  warning "Failed to fetch the Node.js vulnerability data from $vulns_url. Fixed vulnerabilities are not listed."
  echo '{}' >"$tmp/vulns.json"
fi

# Keep the exact contents, including trailing newlines, to write them back.
raw=$(
  cat -- "$file"
  printf x
)
raw=${raw%x}

content=${raw#"${raw%%[![:space:]]*}"}
content=${content%"${content##*[![:space:]]}"}

if [[ ! $content =~ ^v?((0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*))$ ]]; then
  suggestion=$(
    jq -r --arg content "$content" '
      def ver: ltrimstr("v") | split(".") | map(tonumber);
      [.[] | select(.version | test("^v[0-9]+\\.[0-9]+\\.[0-9]+$")) | . + {v: (.version | ver)}] as $stable
      | (first($content | capture("^v?(?<major>[0-9]+)") | .major | tonumber) // null) as $requested
      | (if any($stable[]; .v[0] == $requested) then $requested
         else [$stable[] | select(.lts != false) | .v[0]] | max end) as $major
      | [$stable[] | select(.v[0] == $major)] | max_by(.v) | .version // "" | ltrimstr("v")
    ' "$tmp/index.json" 2>/dev/null
  ) || suggestion=
  error "Invalid version \`$content\` in $file. Write a full version${suggestion:+ such as \`$suggestion\`} (major.minor.patch, optionally prefixed with \`v\`)."
fi

current=${BASH_REMATCH[1]}

resolve() {
  jq -n \
    --arg current "$current" \
    --argjson dismissed "$1" \
    --arg track "$track" \
    --argjson updateTypes "$update_types_json" \
    --argjson cooldown "$cooldown" \
    --argjson now "$now" \
    --arg path "$file" \
    --slurpfile index "$tmp/index.json" \
    --slurpfile schedule "$tmp/schedule.json" \
    --slurpfile vulns "$tmp/vulns.json" \
    -L "$script_dir" --from-file "$script_dir/resolve.jq"
}

# Prints the number of a pull request for the version that was closed without
# merging, on the pull-request-branch branch. Pull requests that
# create-pull-request closed by deleting their branch are not counted, and an
# open pull request for the version takes precedence.
find_dismissed() {
  local version=$1 head pulls number
  printf 'header = "Accept: application/vnd.github+json"\n' >"$tmp/curlrc"
  if [[ -n $token ]]; then
    printf 'header = "Authorization: Bearer %s"\n' "$token" >>"$tmp/curlrc"
  fi
  head=$(jq -rn --arg v "${GITHUB_REPOSITORY%%/*}:$pr_branch" '$v | @uri')
  fetch "$api_url/repos/$GITHUB_REPOSITORY/pulls?state=all&head=$head&sort=created&direction=desc&per_page=100" \
    "$tmp/pulls.json" array "$tmp/curlrc" || return 1
  pulls=$(
    jq -c --arg path "$file" --arg version "$version" '
      [.[]
        | select(any(.body // "" | scan("<!-- update-node-version: (\\{[^\\n]*?\\}) -->")[0];
            (try fromjson catch null) as $m | $m.path? == $path and $m.version? == $version))]
    ' "$tmp/pulls.json"
  ) || return 1
  if jq -e 'any(.[]; .state == "open")' <<<"$pulls" >/dev/null; then
    return 0
  fi
  for number in $(jq -r '.[] | select(.merged_at == null) | .number' <<<"$pulls"); do
    # Events are listed oldest first, so all pages are read, up to 1,000 events.
    echo '[]' >"$tmp/events.json"
    for page in 1 2 3 4 5 6 7 8 9 10; do
      fetch "$api_url/repos/$GITHUB_REPOSITORY/issues/$number/events?per_page=100&page=$page" \
        "$tmp/page.json" array "$tmp/curlrc" || return 1
      jq -s '.[0] + .[1]' "$tmp/events.json" "$tmp/page.json" >"$tmp/merged.json"
      mv "$tmp/merged.json" "$tmp/events.json"
      [[ $(jq length "$tmp/page.json") -eq 100 ]] || break
    done
    # When create-pull-request deletes the branch, GitHub closes the pull
    # request, and the two events by the same actor are a second or so apart.
    # A person who closes it and then clicks "Delete branch" takes longer, and
    # otherwise the branch is deleted on a later run.
    if jq -e -L "$script_dir" 'include "dates";
      (map(select(.event == "closed")) | last) as $closed
      | $closed != null and (any(.[];
          ((.created_at | seconds) - ($closed.created_at | seconds)) as $delay
          | .event == "head_ref_deleted" and .actor.login == $closed.actor.login
            and ($delay | fabs) <= 5) | not)
    ' "$tmp/events.json" >/dev/null; then
      echo "$number"
      return 0
    fi
  done
}

result=$(resolve '[]') ||
  error "Failed to read the Node.js release data. The data may be in an unexpected format."

if [[ -n $pr_branch && $(jq -r .updated <<<"$result") == true ]]; then
  candidate=$(jq -r .new <<<"$result")
  if [[ -z ${GITHUB_REPOSITORY:-} ]]; then
    warning "GITHUB_REPOSITORY is not set, so closed pull requests are not checked."
  elif ! dismissed_pr=$(find_dismissed "$candidate"); then
    warning "Failed to read the pull requests on $pr_branch, so closed pull requests are not checked."
  elif [[ -n $dismissed_pr ]]; then
    result=$(resolve "$(jq -cn --arg v "$candidate" '[$v]')") ||
      error "Failed to read the Node.js release data. The data may be in an unexpected format."
    notice "Skipped the update of Node.js to $candidate, because pull request #$dismissed_pr for it was closed without merging. To get it, restore its branch and reopen it."
  fi
fi

field() {
  jq -r "$1" <<<"$result"
}

updated=$(field .updated)
new=$(field .new)

if [[ $(field .known) != true ]]; then
  warning "Node.js $current is not found in the release index."
fi

if [[ $updated == true ]]; then
  # Replace only the version, keeping a leading "v", whitespace and line endings.
  # The replacement is unquoted, because bash 3.2 keeps quotes in it.
  printf '%s' "${raw/"$current"/$new}" >"$file"
  notice "Updated Node.js from $current to $new in $file."
elif [[ $(field '.skipped == null and .dismissed == null') == true ]]; then
  notice "Node.js $current in $file is up to date."
fi

if [[ $(field '.skipped != null') == true ]]; then
  notice "Skipped the $(field .skipped.type) update of Node.js from $current to $(field .skipped.version) in $file, because update-types is \`$update_types\`."
fi

pending=$(field '.pending | join(", ")')
if [[ -n $pending ]]; then
  notice "Waiting for the $cooldown-day cooldown: $pending."
fi

if [[ $(field .eol) == true ]]; then
  warning "Node.js $(field .major) reached end-of-life on $(field .eolDate) and no longer receives security updates. Consider upgrading to a supported major version."
fi

output updated "$updated"
output current-version "$current"
output new-version "$new"
output update-type "$(field .updateType)"
output security "$(field .security)"
output cves "$(field '.cves | tojson')"
output eol "$(field .eol)"
output eol-date "$(field '.eolDate // ""')"
output title "$(field .title)"
output body "$(field .body)"
