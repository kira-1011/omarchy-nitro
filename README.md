# omarchy-nitro

A bar panel for [Omarchy](https://omarchy.org) on the **Acer Nitro AN515-58**,
in the spirit of the NitroSense app the laptop ships with on Windows:

- CPU and system temperature, and the GPU's while the card is awake
- the speed of both fans
- performance mode: three of the laptop's modes as it comes, or all five
- who drives the fans: the laptop itself, a temperature curve, full speed, or
  a speed you set

![The panel open under the bar's fan icon and temperature: CPU, system and GPU temperature, both fan speeds, the five performance modes, and the fan mode](docs/panel.png)

It adds a fan icon to the top bar, with the processor's temperature beside it.
Both turn the theme's alert colour at 85 °C and stay that way until it has
cooled below 80 °C. Click the icon to open the panel.

## Requirements

- An Acer Nitro AN515-58. See [Other laptops](#other-laptops).
- Omarchy 4.5 or later.
- A kernel whose `acer-wmi` driver knows this model. `linux-omarchy` 7.2 does:
  `ls /sys/class/hwmon/*/name | xargs grep -l acer` finds a device with
  `fan1_input` and `fan2_input`.
- For the Fans section, [nbfc-linux](https://github.com/nbfc-linux/nbfc-linux).
  Without it the panel still shows the readings and sets the performance mode.

## Install

```bash
omarchy plugin add https://github.com/kira-1011/omarchy-nitro.git --enable
omarchy restart shell
```

### All five performance modes (optional)

The kernel offers five modes for this laptop: low-power, quiet, balanced,
balanced-performance, and performance. `powerprofilesctl` reaches three, and
those are the three the panel offers as it comes. The others are set by
writing to a file only root may write to. To let your user do that:

```bash
sudo ~/.config/omarchy/plugins/kira.nitro/tools/allow-all-modes.sh
```

The panel then offers all five, under the names Acer gives them: Eco, Quiet,
Balanced, Performance, Turbo. `--undo` takes it back. It applies to members of
the `wheel` group, and is set again at every boot by a rule in
`/etc/tmpfiles.d`.

Each mode also sets the nearest `powerprofilesctl` profile, so the processor
keeps pace with it: power-saver for Eco and Quiet, balanced for Balanced, and
performance for Performance and Turbo.

### Fan control (optional)

```bash
omarchy pkg add acpi_call-dkms
omarchy pkg aur add nbfc-linux
sudo nbfc config --set "Acer Nitro AN515-58"
```

Install `acpi_call-dkms` first. nbfc-linux depends on `acpi_call`, and
Omarchy's AUR command answers prompts by itself: left to choose, it takes the
plain `acpi_call` package, which brings the stock Arch kernel in with it.

Do not enable nbfc's service at boot unless you want it driving the fans all
the time. The panel starts and stops it as you change the mode.

## The fan modes

| Mode | What drives the fans |
| --- | --- |
| Laptop | The laptop's own controller. nbfc's service is stopped. The quietest at idle. |
| Curve | nbfc, following its temperature curve. |
| Max | nbfc, both fans at full speed. |
| Custom | nbfc, held at the speed on the slider whatever the temperature. |

Going to or from Laptop starts or stops nbfc's service, which asks for your
password. Changing between the other three, or moving the slider, does not.

### What nbfc can and cannot do on this laptop

Measured on one AN515-58, BIOS V2.21:

- The fans follow it upwards: asking for 70% gave about 6,100 rpm, and 100%
  about 7,900.
- It cannot idle them as low as the laptop does by itself. At low settings
  they sat between about 2,500 and 3,300 rpm; left to itself the laptop idles
  them near 2,000.
- Low settings are not steady. The same figure gave different speeds on
  different tries, and 0% was not the lowest: it ran near 4,000 rpm. The
  slider starts at 5% for that reason.
- nbfc's stock curve for this model steps from 15% to 50% at 50 °C with no gap
  between going up and coming back down, and the CPU idles right there, so the
  fans hunt. `tools/steady-profile.sh` writes a curve without that step; the
  comment at its top says how to install it.

So Laptop is the mode for everyday use, and nbfc is for when you want more
cooling than the laptop would give.

## How it works

`status.sh` reads everything the panel shows, once every two seconds while the
panel is open, and prints it as JSON:

- temperatures and fan speeds from the kernel's `acer-wmi` and `coretemp`
  drivers, under `/sys/class/hwmon`
- the GPU's temperature from `nvidia-smi`, only while the card is awake
- the performance mode from `powerprofilesctl`, and from the kernel's
  `platform_profile`
- the fan mode from whether `nbfc_service` is running and what it reports

`Panel.qml` draws that, and runs `powerprofilesctl set`, `nbfc set`, and
`systemctl start` or `stop` for `nbfc_service` when you choose something.

A sleeping NVIDIA GPU is left asleep: asking it for its temperature would wake
it every two seconds on a laptop that otherwise lets it rest, so the panel
says "asleep" instead. While the card is awake, and the panel open, it is
asked.

## Limits

- **Five performance modes need a one-time step**, described above.
- **One laptop.** Built and checked on a single AN515-58. The buttons were
  checked against what the system reports, not by a long soak under load.
- **English only.**

## Other laptops

The readings come from the `acer` hwmon device, so they should appear on other
Acer laptops the kernel's `acer-wmi` driver supports. Two things are specific
to the AN515-58: the fans' top speed that the bars are drawn against
(`topSpeed` in `Panel.qml`), and the name of the nbfc profile. Neither has
been tried on another model.

## Uninstall

```bash
omarchy plugin remove kira.nitro
```

## License

MIT. See [LICENSE](LICENSE). NitroSense is Acer's; this is not affiliated with
it and shares no code with it.
