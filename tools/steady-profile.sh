#!/bin/bash

# Writes a steadier fan profile for nbfc from the one it ships for this laptop.
#
# The stock "Acer Nitro AN515-58" profile steps from 15% to 50% at 50 °C with
# no gap between going up and coming back down, and the CPU idles right there,
# so the fans hunt between the two. This keeps the stock hardware settings and
# changes only the temperature steps: a 25% baseline, and 6 °C between each
# step up and its step back down.
#
#   tools/steady-profile.sh > "Acer Nitro AN515-58 steady.json"
#   sudo install -Dm644 "Acer Nitro AN515-58 steady.json" /var/lib/nbfc/configs/"Acer Nitro AN515-58 steady.json"
#   sudo nbfc config --apply "Acer Nitro AN515-58 steady"

set -euo pipefail

stock="/usr/share/nbfc/configs/Acer Nitro AN515-58.json"
[[ -r $stock ]] || {
  echo "steady-profile.sh: $stock not found; install nbfc-linux first" >&2
  exit 1
}

jq '.FanConfigurations |= map(.TemperatureThresholds = [
  {"UpThreshold": 58,  "DownThreshold": 0,  "FanSpeed": 25.0},
  {"UpThreshold": 66,  "DownThreshold": 52, "FanSpeed": 35.0},
  {"UpThreshold": 74,  "DownThreshold": 60, "FanSpeed": 50.0},
  {"UpThreshold": 82,  "DownThreshold": 68, "FanSpeed": 65.0},
  {"UpThreshold": 88,  "DownThreshold": 76, "FanSpeed": 85.0},
  {"UpThreshold": 100, "DownThreshold": 82, "FanSpeed": 100.0}
])' "$stock"
