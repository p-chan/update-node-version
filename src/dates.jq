# Date helpers shared by the jq programs.

# Days since 1970-01-01 for a "YYYY-MM-DD" date. This avoids fromdateiso8601,
# which depends on strptime of the platform.
def days:
  (split("-") | map(tonumber)) as [$y, $m, $d]
  | (if $m <= 2 then $y - 1 else $y end) as $y
  | ($y / 400 | floor) as $era
  | ($y - $era * 400) as $yoe
  | (((153 * (if $m > 2 then $m - 3 else $m + 9 end) + 2) / 5 | floor) + $d - 1) as $doy
  | ($yoe * 365 + ($yoe / 4 | floor) - ($yoe / 100 | floor) + $doy) as $doe
  | $era * 146097 + $doe - 719468;

# Seconds since 1970-01-01T00:00:00Z for a "YYYY-MM-DDTHH:MM:SSZ" time.
def seconds:
  (.[0:10] | days) * 86400 + (.[11:19] | split(":") | map(tonumber) | .[0] * 3600 + .[1] * 60 + .[2]);
