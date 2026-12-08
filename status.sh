#!/bin/bash

# One reading of what the Nitro panel shows, as JSON: temperatures and fan
# speeds from the kernel's acer-wmi driver, the performance mode, and what is
# driving the fans. Nothing here needs root, and the NVIDIA GPU is only asked
# for its temperature while it is awake anyway: asking would wake it.

acer=""
cpu=""
for hwmon in /sys/class/hwmon/hwmon*; do
  case $(cat "$hwmon/name" 2>/dev/null) in
    acer) acer=$hwmon ;;
    coretemp) cpu=$hwmon ;;
  esac
done

read_number() {
  local value
  value=$(cat "$1" 2>/dev/null)
  [[ $value =~ ^[0-9]+$ ]] && echo "$value" || echo 0
}

cpu_temp=$(( $(read_number "$cpu/temp1_input") / 1000 ))
system_temp=$(( $(read_number "$acer/temp3_input") / 1000 ))
fan_cpu=$(read_number "$acer/fan1_input")
fan_gpu=$(read_number "$acer/fan2_input")
profile=$(powerprofilesctl get 2>/dev/null)

# The kernel has more modes than powerprofilesctl reaches. They can be set
# from here once tools/allow-all-modes.sh has let this user write the file.
platform_file=/sys/firmware/acpi/platform_profile
platform=$(cat "$platform_file" 2>/dev/null)
platform_choices=$(cat "${platform_file}_choices" 2>/dev/null)
platform_writable=false
[[ -w $platform_file ]] && platform_writable=true

# A GPU that is asleep stays asleep.
gpu_awake=false
gpu_temp=0
gpu_use=0
for device in /sys/bus/pci/drivers/nvidia/0000:*; do
  [[ $(cat "$device/power/runtime_status" 2>/dev/null) == "active" ]] || continue
  if IFS=', ' read -r temp use < <(timeout 2 nvidia-smi --query-gpu=temperature.gpu,utilization.gpu --format=csv,noheader,nounits 2>/dev/null); then
    # The driver gives the temperature to two decimal places.
    if [[ $temp =~ ^([0-9]+)(\.[0-9]+)?$ ]]; then
      gpu_awake=true
      gpu_temp=${BASH_REMATCH[1]}
      [[ $use =~ ^([0-9]+)(\.[0-9]+)?$ ]] && gpu_use=${BASH_REMATCH[1]}
    fi
  fi
  break
done

# The laptop drives its own fans unless nbfc's service is running. With it
# running they follow its curve, or a speed that was asked for.
fan_mode=laptop
fan_target=0
nbfc_installed=false
command -v nbfc >/dev/null && nbfc_installed=true
if pgrep -x nbfc_service >/dev/null; then
  status=$(timeout 2 nbfc status -a 2>/dev/null)
  fan_target=$(awk -F: '/Target Fan Speed/ { gsub(/ /, "", $2); printf "%d", $2; exit }' <<<"$status")
  if grep -q 'Auto Control Enabled *: *true' <<<"$status"; then
    fan_mode=curve
  elif (( ${fan_target:-0} >= 100 )); then
    fan_mode=max
  else
    fan_mode=custom
  fi
fi

jq -cn \
  --argjson cpuTemp "$cpu_temp" --argjson systemTemp "$system_temp" \
  --argjson fanCpu "$fan_cpu" --argjson fanGpu "$fan_gpu" \
  --arg profile "${profile:-}" --arg fanMode "$fan_mode" \
  --argjson fanTarget "${fan_target:-0}" --argjson nbfc "$nbfc_installed" \
  --arg platform "${platform:-}" --arg platformChoices "${platform_choices:-}" --argjson platformWritable "$platform_writable" \
  --argjson gpuAwake "$gpu_awake" --argjson gpuTemp "$gpu_temp" --argjson gpuUse "$gpu_use" \
  '{cpuTemp: $cpuTemp, systemTemp: $systemTemp, fanCpu: $fanCpu, fanGpu: $fanGpu, profile: $profile, fanMode: $fanMode, fanTarget: $fanTarget, nbfc: $nbfc,
    platform: $platform, platformChoices: ($platformChoices | split(" ") | map(select(. != ""))), platformWritable: $platformWritable,
    gpuAwake: $gpuAwake, gpuTemp: $gpuTemp, gpuUse: $gpuUse}'
