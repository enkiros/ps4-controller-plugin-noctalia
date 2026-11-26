# PS4 Controller for Noctalia

Battery level and lightbar control for PlayStation controllers in the
[Noctalia](https://noctalia.dev) v5 desktop shell.

- **Bar widget** — controller battery percentage, low-battery color, and a
  tooltip with every connected controller.
- **Control Center tile** — compact `PS4 35%` shortcut that opens the controls.
- **Control panel** — battery and charging state per controller, lightbar color
  picker, intensity slider, and an on/off toggle.
- **Automatic restore** — saves the chosen color/intensity and reapplies it when
  a controller reconnects.
- **No daemon** — uses the in-kernel `hid-playstation` / `hid-sony` drivers
  through sysfs, so it works over Bluetooth and USB without `ds4drv`.

Developed against Noctalia 5.6.0 with a DualShock 4 over Bluetooth. DualSense
controllers work when the kernel exposes the same LED and power-supply
interfaces.

## Requirements

- Noctalia v5 with plugin API 41 or newer
- Linux with the in-kernel PlayStation HID driver
  (`hid-playstation`, kernel 5.12+, or the older `hid-sony`)
- BlueZ for Bluetooth pairing
- `udev` for the optional one-time lightbar permission rule
- `pkexec` (usually provided by polkit) if you want the in-panel permission
  button to work

## Installation

The repository is a Noctalia plugin **source**: the plugin itself lives in
`ps4-controller/`, and the repository root is the directory to register with
Noctalia.

1. Clone the repository somewhere permanent:

   ```sh
   git clone https://github.com/enkiros/ps4-controller-plugin-noctalia.git ~/dev/ps4-controller-plugin-noctalia
   cd ~/dev/ps4-controller-plugin-noctalia
   ```

   Replace `<your-user>` with the GitHub account that hosts the repository.

2. Add the checkout as a local plugin source and enable the plugin:

   ```sh
   noctalia msg plugins source add ps4-controller path "$PWD"
   noctalia msg plugins enable enkiros/ps4-controller
   ```

3. Add the UI pieces you want:

   - **Bar widget:** Settings → Bar → Widgets → **PS4 Controller**
   - **Control Center:** Settings → Control Center → Shortcuts → **PS4
     Controller**

   The Control Center Home shows at most six shortcuts, so add the PS4 tile in
   place of one you do not need.

4. Install the lightbar permission rule once (see below). The plugin can do it
   from its panel with **Set up permissions**, or you can run the commands
   manually.

Open the panel directly at any time:

```sh
noctalia msg panel-toggle enkiros/ps4-controller:control
```

After changing plugin files, Noctalia hot-reloads scripts. After pulling a
change to `plugin.toml`, disable and re-enable the plugin (or restart Noctalia)
so the manifest is read again.

## Lightbar permissions

The kernel exposes the lightbar as root-owned sysfs LED files. The repository
ships `ps4-controller/90-ps4-controller-leds.rules`, which chmods the three
`brightness` attributes when the kernel creates them. Sysfs attributes have no
device node, so `uaccess` ACLs do not apply to them.

This makes those attributes writable by local users. It is a deliberate,
narrow tradeoff that lets the plugin control the lightbar without a root
daemon.

From the repository root:

```sh
sudo install -m 0644 ps4-controller/90-ps4-controller-leds.rules /etc/udev/rules.d/
sudo udevadm control --reload-rules
sudo udevadm trigger --subsystem-match=leds
```

Alternatively, open the plugin panel and use **Set up permissions** when it
appears. The button runs the same install through `pkexec`.

After the rule is installed, no root access is needed and changes apply live.
If the lightbar stops being writable after a driver update or reconnect, open
the panel and press **Retry** or reinstall the rule.

## Usage

- Click the bar widget or the Control Center tile to open the panel.
- The panel lists every connected controller with battery percentage, charging
  state, MAC address, and a lightbar-presence indicator.
- The color picker, intensity slider, and toggle apply immediately to every
  controller that exposes a lightbar.
- The bar widget shows the first controller; its tooltip lists all controllers.
- The chosen color/intensity is stored in Noctalia's per-plugin data directory
  and survives shell restarts.

DualShock 4 battery readings often arrive in coarse steps over Bluetooth. That
is firmware behavior; the plugin displays exactly what the kernel reports.

## Settings

Configure these under **Settings → Plugins → PS4 Controller** (gear icon).

| Key | Type | Default | Description |
| --- | --- | --- | --- |
| `default_color` | color | `#0055FF` | Lightbar color used until you pick another one from the panel. |
| `default_intensity` | int | `60` | Lightbar brightness used until you change it from the panel. |
| `auto_apply` | bool | `true` | Reapply the saved color when a controller connects. |

The bar widget has one additional setting:

| Key | Type | Default | Description |
| --- | --- | --- | --- |
| `hide_when_disconnected` | bool | `true` | Hide the bar widget when no controller is connected. |

Runtime changes made in the panel take precedence over the plugin defaults and
are saved as JSON in:

```text
${XDG_STATE_HOME:-$HOME/.local/state}/noctalia/plugins/data/enkiros/ps4-controller/lightbar.json
```

## How it works

- **Battery:** `/sys/class/power_supply/ps-controller-battery-<MAC>/`
  (`capacity`, `status`, `present`). Older `hid-sony` devices use
  `sony_controller_battery_<MAC>`.
- **Lightbar:** `/sys/class/leds/inputN:{red,green,blue}/brightness`, matched to
  the controller through `HID_UNIQ` in the LED device's `uevent`.
- **Intensity:** scales the RGB channels by the chosen percentage before writing
  them, so dimming preserves the hue.
- **Restore:** a background service watches for new controllers and reapplies
  the saved lightbar state; it retries until a write succeeds.

No network access is used. The plugin only reads sysfs and writes the three
lightbar brightness attributes.

## Troubleshooting

**No widget or tile in settings**

Make sure the plugin is enabled (`noctalia msg plugins list`) and that the
source points at the repository root, not at `ps4-controller/` itself.

**No controller detected**

Pair and connect it first, then check the kernel interface:

```sh
ls /sys/class/power_supply/ps-controller-battery-*
ls /sys/class/leds/input*:red
```

**Lightbar is read-only**

Install the udev rule above, then press **Retry** in the panel.

**Color applies but resets later**

Some other tool (for example a game or `ds4drv`) may be writing the controller
LEDs too. Stop that tool or let this plugin own the lightbar.

**Panel shows a controller but no lightbar controls**

The kernel did not expose RGB LED nodes for that device. Battery reporting still
works; lightbar control needs `hid-playstation` support for the specific model.

## Uninstall

```sh
noctalia msg plugins disable enkiros/ps4-controller
noctalia msg plugins source remove ps4-controller
```

Optionally remove the permission rule:

```sh
sudo rm /etc/udev/rules.d/90-ps4-controller-leds.rules
sudo udevadm control --reload-rules
```

Optionally remove saved lightbar settings:

```sh
rm -rf "${XDG_STATE_HOME:-$HOME/.local/state}/noctalia/plugins/data/enkiros/ps4-controller"
```

## Repository layout

```text
.
├── README.md
├── AGENTS.md
├── LICENSE
├── .gitignore
├── .gitattributes
├── ps4-controller/                 # the plugin directory
│   ├── plugin.toml                 # manifest: settings, entries
│   ├── widget.luau                 # bar widget
│   ├── shortcut.luau               # Control Center tile
│   ├── panel.luau                  # control panel
│   ├── service.luau                # reconnect/restore service
│   ├── lib/ps4.luau                # controller + lightbar helpers
│   ├── translations/en.json
│   └── 90-ps4-controller-leds.rules
└── .gitignore
```

## License

MIT — see [LICENSE](LICENSE).
