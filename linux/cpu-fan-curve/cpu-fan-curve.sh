#!/bin/sh
# Quieter CPU fan curve for the Wraith Prism on the MSI B450M (nct6795, fan header pwm2).
# Writes the curve into the fan chip, which then regulates on its own; the BIOS
# restores its own curve on every boot, hence the systemd unit.
set -eu

hw=$(grep -l '^nct6795$' /sys/class/hwmon/hwmon*/name | xargs dirname)
[ -n "$hw" ] || { echo "nct6795 not found" >&2; exit 1; }

set_curve() {
	# point temp(°C) pwm(0-255)
	echo "$(($2 * 1000))" > "$hw/pwm2_auto_point$1_temp"
	echo "$3" > "$hw/pwm2_auto_point$1_pwm"
}

# BIOS default: 75% at 65°C, 100% from 70°C. Ryzen 3000 Tctl spikes ±5°C at idle,
# so the low range stays flat and full speed only kicks in near 85°C (Tjmax 95°C).
set_curve 1 0 64    # 25%
set_curve 2 55 77   # 30%
set_curve 3 68 115  # 45%
set_curve 4 76 200  # 78%: the chip holds this level up to the next point, and 65% let full load creep past 83°C
set_curve 5 85 255  # 100%

# Time per single PWM step (of 255), in ms. The driver converts with the fan mode it
# has cached, which is unset right after modprobe; reading a value fills the cache
# first. Ramp up as fast as the BIOS for safety, ramp down 3x slower so short spikes
# don't make the fan surge and drop.
cat "$hw/pwm2_mode" > /dev/null
echo 400 > "$hw/pwm2_step_up_time"
echo 1200 > "$hw/pwm2_step_down_time"
echo 5 > "$hw/pwm2_enable"  # Smart Fan IV: chip follows the curve above
echo "CPU fan curve applied ($hw)"
