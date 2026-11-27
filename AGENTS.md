# AGENTS.md

Instructions for coding agents working on this repository.

## What this project is

A [Noctalia](https://noctalia.dev) v5 plugin that reports PlayStation controller
battery levels and controls the DualShock 4 / DualSense lightbar on Linux.

- Plugin language: **Luau** (Noctalia's sandboxed plugin runtime)
- Manifest: `ps4-controller/plugin.toml`
- No build step, compiled binary, network access, or external daemon
- Hardware access goes through Linux sysfs:
  - battery: `/sys/class/power_supply/ps-controller-battery-*`
  - lightbar: `/sys/class/leds/inputN:{red,green,blue}/brightness`
- Last verified with Noctalia 5.6.0 and a DualShock 4 over Bluetooth.

The repository root is a Noctalia **path source**. The plugin itself must stay in
the `ps4-controller/` child directory.

## Ground rules

- Keep the plugin id `enkiros/ps4-controller` stable. Changing it breaks users'
  configs and installed sources.
- Keep entry ids (`battery`, `control`, `open`, `watcher`) and setting keys
  stable. Config files refer to them directly.
- Use the kernel LED class and power-supply interfaces. Do **not** switch to raw
  HID reports, `ds4drv`, Python helpers, or a privileged daemon.
- Do not add network access or unnecessary dependencies. `dependencies` in
  `plugin.toml` should stay empty unless a real external requirement is added.
- Prefer small, focused changes that preserve the current UX.
- Do not commit generated runtime data, logs, screenshots of a user's desktop,
  controller MAC addresses, or `lightbar.json`.

## Repository layout

```text
.
├── AGENTS.md
├── README.md
├── LICENSE
├── .gitignore / .gitattributes
└── ps4-controller/
    ├── plugin.toml                 # manifest, settings, entry points
    ├── widget.luau                 # bar widget
    ├── shortcut.luau               # Control Center Home tile
    ├── panel.luau                  # declarative control panel
    ├── service.luau                # reconnect/restore service
    ├── lib/ps4.luau                # shared controller + LED helpers
    ├── translations/en.json        # UI and setting labels
    └── 90-ps4-controller-leds.rules
```

Entry scripts are isolated Luau VMs. Shared logic belongs in
`lib/ps4.luau`, required as `require("./lib/ps4.luau")`.

## Validate before finishing

Run the manifest/settings linter from the repository root:

```sh
noctalia plugins lint ps4-controller
```

It must report `0 errors, 0 warnings`.

If the plugin is already enabled in the running shell:

- Edits to `.luau` files hot-reload automatically.
- Changes to `plugin.toml` or entry ids require a plugin reload:

```sh
noctalia msg plugins disable enkiros/ps4-controller
noctalia msg plugins enable enkiros/ps4-controller
```

- Changes to the udev rule require reloading udev, not the plugin:

```sh
sudo udevadm control --reload-rules
sudo udevadm trigger --subsystem-match=leds
```

Check the runtime log after reloading:

```sh
grep -n "ps4-controller" "${XDG_CACHE_HOME:-$HOME/.cache}/noctalia/noctalia.log" | tail -30
```

Exercise the panel manually:

```sh
noctalia msg panel-toggle enkiros/ps4-controller:control
noctalia msg panel-close enkiros/ps4-controller:control
```

Do not leave test panels or the Control Center open on the user's screen.

### Hardware checks

```sh
# Battery/status
cat /sys/class/power_supply/ps-controller-battery-*/capacity
cat /sys/class/power_supply/ps-controller-battery-*/status

# Lightbar nodes and current values
ls /sys/class/leds/input*:{red,green,blue}
cat /sys/class/leds/input*:red/brightness
```

Lightbar writes need the udev rule installed. Do **not** run `sudo` or `pkexec`
during automated checks without asking the user first. The rule and manual
commands are documented in `README.md`.

A quick check after changing the panel/applying a color is to confirm all three
values change consistently with `channel * intensity / 100`.

## Implementation notes

### Controller discovery (`lib/ps4.luau`)

- Scans `/sys/class/power_supply` for
  `ps-controller-battery-<MAC>` (modern) or `sony_controller_battery_<MAC>`
  (older `hid-sony`).
- Matches a lightbar to a controller through `HID_UNIQ` in the LED device's
  `uevent`.
- Falls back to pairing one unmatched controller with one unmatched LED group
  when `HID_UNIQ` is unavailable.
- Controllers are sorted by MAC. The bar widget shows the first; the panel lists
  all of them.

### Lightbar writes

- `applyLight()` scales all three RGB channels by the intensity percentage.
  This preserves hue; do not dim through a separate global brightness.
- Writing `0/0/0` is how the lightbar is turned off.
- Do not use `TAG+="uaccess"` for sysfs attributes. They have no device node,
  so the udev rule uses a short `RUN+=` chmod on `brightness`.
- The rule intentionally makes the three brightness files world-writable. Keep
  it limited to those files and document any change.

### Persistence

- Runtime color/intensity/enabled state is stored as JSON in
  `noctalia.pluginDataDir()` (`.../plugins/data/enkiros/ps4-controller/lightbar.json`).
- Never persist state inside `noctalia.pluginDir()`; git-installed plugins use a
  rewritten runtime copy.
- Plugin-level settings only seed the first run. The file wins after that.

### UI

- `widget.luau` uses the imperative `barWidget.*` API.
- `panel.luau` renders a declarative `ui.*` tree and is host-sized
  (`width = 380`, `height = 620`).
- The panel uses `placement = "attached"` and `position = "auto"` so it slides
  down from the bar like native Noctalia panels. Keep this behavior; switching
  to `floating` / `center` puts it in the middle of the screen.
- The panel probes write access by writing the current brightness value back.
  This is intentional: it surfaces the permission error before the user changes
  a control.
- UI strings go through `noctalia.tr()`. Every key must exist in
  `translations/en.json`.
- Keep the panel usable without scrolling for one controller. The error box is
  deliberately above the color picker.

### Control Center

- `shortcut.luau` is a `[[shortcut]]` entry, not a custom Control Center tab.
  Noctalia v5 does not expose plugin tabs.
- The tile label is `PS4 <battery>%`, active while a controller is connected,
  and clicking it calls `noctalia.togglePanel("enkiros/ps4-controller:control")`.
- Control Center Home displays at most six shortcuts. Do not assume more will
  be visible.

### Translations and settings

- Nested JSON in `translations/en.json`; dotted lookup keys such as
  `settings.default_color.label`.
- When adding a setting, update:
  - `plugin.toml` (`[[setting]]` or `[[widget.setting]]`)
  - `translations/en.json` labels/descriptions
  - `README.md` settings table
- Raise `plugin_api` only when adopting a feature that requires it, and check
  the Noctalia plugin API documentation first.

## Security and privacy

- Treat plugin scripts as trusted local code, but still avoid shell injection.
  Use the argv form of `noctalia.runAsync()` for dynamic values.
- Validate colors before writing (`#RRGGBB` / `#RGB` only).
- Never add a generic "write any path" helper.
- Never commit a real controller MAC address or the user's saved lightbar file.
- Keep documented permissions as narrow as possible. The current udev rule
  touches only the three lightbar `brightness` attributes.

## Release checklist

1. Update `version` in `ps4-controller/plugin.toml` using semver.
2. Update `README.md` for any user-visible behavior or settings changes.
3. Run `noctalia plugins lint ps4-controller`.
4. Test in a running Noctalia shell when hardware is available; reload the
   plugin after manifest changes.
5. Commit with a focused message.
6. Tag releases as `vX.Y.Z` and push the branch and tags.
7. Do not force-push or move published release tags.

## Useful commands

```sh
# Lint
noctalia plugins lint ps4-controller

# Re-register the local source in a fresh environment
noctalia msg plugins source add ps4-controller path "$PWD"
noctalia msg plugins enable enkiros/ps4-controller

# Inspect current config/defaults
noctalia msg config-get control_center.shortcuts

# Open the plugin panel
noctalia msg panel-toggle enkiros/ps4-controller:control

# Verify a fresh clone is complete
rm -rf /tmp/opencode/ps4-repo-test
git clone --quiet . /tmp/opencode/ps4-repo-test
noctalia plugins lint /tmp/opencode/ps4-repo-test/ps4-controller
```

## References

- Noctalia plugin development:
  <https://docs.noctalia.dev/noctalia/plugins/development/>
- Noctalia manifest and settings:
  <https://docs.noctalia.dev/noctalia/plugins/development/manifest/>
- Noctalia runtime API:
  <https://docs.noctalia.dev/noctalia/plugins/development/runtime-api/>
- Noctalia declarative UI:
  <https://docs.noctalia.dev/noctalia/plugins/development/declarative-ui/>
