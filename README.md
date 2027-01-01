# MSI Fans — Omarchy bar widget

Fan modes, Cooler Boost and performance mode for MSI laptops, as a bar widget for
[Omarchy](https://omarchy.org). It talks to the `msi-ec` kernel driver directly through
sysfs: no helper program and no root privileges at run time.

![The widget panel](docs/widget.png)

## What it does

- Live CPU and GPU temperature, fan speed (percent and rpm) and auxiliary fan.
- Ten-minute history of CPU temperature and fan rpm, with their range.
- Says whether the CPU temperature is normal, high (from 80 °C) or very high (from 90 °C).
- Buttons for the fan mode (auto, silent, advanced), Cooler Boost (also on right click
  of the bar icon) and the performance mode (shift mode).
- In the open panel, the wind turbines turn faster as the CPU fan speeds up. The bar icon stays still: animating it redrew the screen continuously (5 to 7 W measured on battery).
- Says "GPU absent" when the laptop has no NVIDIA GPU, and "GPU en veille" (asleep) only
  when the GPU really is suspended.
- If a write is refused, the panel says so (for example when you have not logged out and
  back in after joining the `msi-ec` group).

## Requirements

- An MSI laptop running the `msi-ec` driver installed by
  [msi-gs76-linux](https://github.com/swald54000/msi-gs76-linux), fix 1 (driver and udev
  rule).
- Your user in the `msi-ec` group (the fix adds it; log out and back in afterwards). The
  udev rule gives that group write access to the driver's sysfs files.
- Omarchy.

## Install

```sh
omarchy plugin add https://github.com/swald54000/omarchy-msi-fans.git --enable
```

Then add the "swald.fans" widget to your bar.

## Remove

```sh
omarchy plugin remove swald.fans
```

## Tests

The widget logic (`Model.js`) has no Qt dependency and is tested with Node:

```sh
node --test tests/
```

`tests/apercu.sh travail out.png` draws the panel offscreen with made-up readings, and
`tests/apercu.sh essais` tries its clicks and keys.

## Language

The interface text is in French.

## See also

[KLC Light](https://github.com/swald54000/klc-light): per-key keyboard lighting editor
for the same laptops.

## License

MIT, see `LICENSE`.
