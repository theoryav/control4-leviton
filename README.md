# Control4 drivers for My Leviton

Control4 drivers for Leviton Load Center smart breakers and Decora Smart Wi-Fi outlets,
switches, dimmers and fan speed controls. They connect through the My Leviton cloud
(my.leviton.com), the same account the My Leviton app uses, so no extra hardware is needed.

> These drivers are unofficial. They are not made, endorsed or supported by Leviton
> or by Snap One / Control4. Leviton, My Leviton and Decora are trademarks of their owners.

## Drivers in this repo

| Driver | File | Type | Version | Status | What it does |
|---|---|---|---|---|---|
| My Leviton Bridge | `my_leviton_bridge.c4z` | Agent | 2027.01.01.3 | beta | Signs in to My Leviton (two-factor supported), finds hubs, breakers and Decora devices, polls them and sends commands for every device driver |
| Leviton Smart Breaker | `leviton_smart_breaker.c4z` | Light (`light_v2`, switch style) | 2027.01.01.3 | beta | One per smart breaker. Off trips the breaker remotely, On turns it back on (Gen 2). Power, current, voltage and energy |
| Leviton Smart Outlet | `leviton_smart_outlet.c4z` | Light (`light_v2`, switch style) | 2027.01.01.3 | beta | One per Decora Wi-Fi outlet, plug-in, GFCI or on/off switch. GFCI status, silence buzzer, identify |
| Leviton Smart Dimmer | `leviton_smart_dimmer.c4z` | Light (`light_v2`, dimmer) | 2027.01.01.3 | beta | One per Decora Wi-Fi dimmer, including the motion-sensing dimmer (occupancy) |
| Leviton Smart Fan | `leviton_smart_fan.c4z` | Fan (`fan`) | 2027.01.01.3 | beta | One per Decora fan speed control, 4 speeds |

Status is the release status the updater sees in `releases.json` (beta, release candidate or stable). `python3 tools/readme_status.py` checks this table against it, and `--fix` updates it.

Versions are dates: `YYYY.MM.DD.N` is the build date and the build number that day.
Composer shows the same build as the integer `YYYYMMDDNN` (for example 2026123001).

## Features

- **Auto Setup** on the bridge adds a driver for every breaker, outlet, dimmer or fan that doesn't have one yet, already linked and named after the device.
- **Smart breakers**: remote trip (Off) and remote on (Gen 2 breakers), Breaker Generation setting (Auto, Gen 1, Gen 2), live power, current, voltage and energy, power levels (Low, Medium, High) with keypad LED colours and trigger outputs, tripped LED flash, Blink Breaker LED to find it in the panel.
- **Panel energy monitors**: the bridge sets variables for each current clamp on the hub (for example `CT_GRID_W`) and the total power of all breakers.
- **Outlets and switches**: on/off, GFCI status and events, Silence GFCI Buzzer, Identify.
- **Dimmers**: level control with a debounced slider, occupancy variable and events on motion dimmers.
- **Fan controls**: Control4 fan proxy with 4 speeds (speed n = n x 25 %), Speed Up and Speed Down.
- Keypad buttons and LEDs, events and variables for programming on every device driver.
- **Actions** tab on every device driver (Turn On, Turn Off, Toggle and more) for testing in Composer.
- **Debug Mode** is Off by default and turns itself off after 10 minutes.
- **Automatic updates** from this repo (see [Updates](#updates)).
- **Driver Hub reports**: when the THEORY Driver Hub agent is installed, each driver registers with it and offers read-only reports (see [Driver Hub](#driver-hub)).

## Graphics

Composer icons for every driver (16 and 32 px), from the newest release:

![Driver icons](docs/icons.png)

In Navigator, the breaker, outlet and dimmer drivers use Control4's standard light icons and the fan driver uses the standard fan icons, so they follow the on/off and speed state. The bridge is an agent and has no Navigator tile. Rebuild the picture after icon changes with `python3 tools/icon_sheet.py`.

## Tested equipment

Confirmed working on real hardware. Versions are the driver versions it was tested with.

| Model | Type | Driver | Driver version | Verified | Notes |
|---|---|---|---|---|---|
| LWHEM | Smart panel Wi-Fi hub (Gen 1) | My Leviton Bridge | 2026.12.30.1 | Sign-in, discovery of breakers and Decora devices, polling, hub leg voltages, grid current clamp power | |
| LB115-0ST | 15 A 1-pole smart breaker (Gen 2) | Leviton Smart Breaker | 2026.12.30.1 | Status, power, current, voltage, energy, power level, Gen 2 detected automatically | Remote trip and remote on not yet tested |
| D215R | Decora Smart Wi-Fi tamper-resistant in-wall outlet (2nd gen) | Leviton Smart Outlet | 2026.12.30.1 | Status (on/off state, online) | On/off commands from Control4 were used with an earlier build; not yet re-checked on 2026.12.30.1 |

Control4 controller tested: CORE 3 running OS 4.3.0

## Supported models

Outlets and switches: D215O, D215P, D215R, DW15A, DW15P, DW15R, D2GF1, D2GF2 (GFCI), D215S, DW15S, DN15S, D2SCS.
Dimmers: D23LP, D26HD, D2ELV, D2MSD (motion), DN6HD, DW1KD, DW3HL, DW6HD, DWVAA.
Fan controls: D24SF, DW4SF.
Smart breakers on LWHEM (Gen 1 Wi-Fi hub) and LDATA (Gen 2 Data Hub) panels.

Only the models in [Tested equipment](#tested-equipment) have been confirmed on real hardware.

## Untested or partly tested

These follow the same API as the tested devices, but nobody has confirmed them yet. Reports are welcome.

| Model / feature | Status | Notes |
|---|---|---|
| Decora Smart Wi-Fi dimmers, including D2MSD motion dimmer | Untested | Built from the same switch API as the outlets, plus brightness |
| Decora fan speed controls (D24SF, DW4SF) | Untested | Uses the Control4 `fan` proxy; please report whether it installs and shows 4 speeds |
| LB250-0ST (50 A 2-pole), LB115-AS, LB115-0S smart breakers | Partly tested | Found by the bridge with correct state and power, with the cloud reporting no remote on for LB115-AS and LB115-0S; not yet tried with the breaker driver |
| Remote trip (Off) and remote on (On) | Untested | Each can be switched off per breaker with Allow Remote Off and Allow Remote On |
| LDATA (Gen 2 Data Hub) panels | Untested | Supported in the bridge, not yet confirmed on hardware |
| Gen 1 vs Gen 2 breaker detection (Breaker Generation: Auto) | Partly tested | Correct on LB115-0ST; set Gen 1 or Gen 2 by hand if Auto guesses wrong |

## Known limitations

- Scene controller buttons are not supported (DW4BC, and the scene buttons on D2SCS): button presses only arrive over Leviton's websocket, which the bridge doesn't use. D2SCS works as an on/off switch.
- Updates are polled (default every 30 seconds, 10 to 600 configurable), and the bridge polls again a few seconds after each command. Changes made at the device or in the app can take up to one poll interval to show.
- Gen 1 smart breakers can be tripped remotely but must be turned back on at the panel.
- Everything goes through the My Leviton cloud, so control stops if the internet or Leviton's service is down.

## Requirements

- Control4 OS 4 (tested on 4.3.0)
- A My Leviton account with the hub, breakers and Decora devices already set up in the My Leviton app
- Internet access from the controller

## Installation

1. Download the `.c4z` files from the [`c4z/`](c4z/) folder (the newest dated folder).
2. In Composer Pro, choose **Driver > Add or Update Driver or Agent** and add `my_leviton_bridge.c4z` and the device drivers you need. Keep the file names as they are.
3. In the **Agents** view, click **Add** and choose **My Leviton Bridge**.
4. Enter your My Leviton **Email** and **Password**. If the account uses two-factor authentication, enter the code in **2FA Code** when Status asks for it.
5. Pick an **Auto Setup Room** and run **Auto Setup Breakers**, **Auto Setup Outlets**, **Auto Setup Dimmers** or **Auto Setup Fans** on the bridge's Actions tab. Or add the device drivers by hand and pick the device on each.
6. Move and rename the new drivers as you like, then refresh Navigators.

**Coming from a build named `theory_my_leviton_bridge.c4z`:** that is a different file name, so Composer treats the new bridge as a new agent. Add `my_leviton_bridge.c4z` as above, sign in, then delete the old bridge. Update the device drivers too: they find the new bridge by themselves and keep their bindings and programming.

## Updates

Every driver checks this repo's [`releases.json`](releases.json) for new versions.

- **Current Version** is the installed version; **Server Version** is the newest stable release.
- **Available Versions** lists every newer release with its status (beta, stable...). Pick one and run **Install Selected Version**, or run **Update to Latest Stable**.
- **Automatic Updates** is Off by default. When On, stable releases install between 2 and 5 AM once they have been stable for **Stable Days**, and releases marked critical install straight away.
- Every download is checked against its SHA-256 before it is installed. **Update Status** shows the last result. If an install fails, update the driver by hand in Composer.

## Driver Hub

If the THEORY Driver Hub agent is installed, each driver registers with it, sends its log lines while the hub is listening, and offers read-only reports to an AI assistant through the hub:

- Bridge: **Status Report** (connection, hubs and devices found, energy monitors, last poll) and **Devices Report** (every breaker and Decora device with state, power and model, and which driver uses it).
- Device drivers: **Device Report** (status, state, linked bridge, device info, last command result).

Account details are never sent. Without the hub, nothing is sent.

## Adding a new device or model

- **Bridge** (`src/bridge/driver.lua`): sign-in, discovery and polling (`Discover`, `Poll`), and the My Leviton API calls. Breakers are normalised in `NormalizeBreaker`, Decora devices in `NormalizeOutlet`. Commands go out in `ControlBreaker` and `ControlOutlet`.
- **Device drivers** (`src/<driver>/driver.lua`): map the bridge's updates (`OnUpdate`) to the Control4 proxy, keypad LEDs, variables and events.
- **Bridge to driver messages** use `C4:SendToDevice` over connection 1 (`MY_LEVITON_DEVICES`, autobind): `LEV_REGISTER`, `LEV_LIST`, `LEV_UPDATE`, `LEV_CONTROL`, `LEV_RESULT`, `LEV_HELLO`, `LEV_ASSIGN`.
- **Model table**: `DECORA_MODELS` in `src/bridge/driver.lua` lists every Decora model the bridge knows and whether it is an outlet/switch, dimmer or fan. Models not in the table are ignored. The `CHILD_FILES` table maps each type to its driver file.

To add a model:

1. Install the bridge and turn on Debug Mode.
2. Run **Print Devices (Lua output)** on the bridge's Actions tab. It lists every known device with its id, state and model. A model that isn't in `DECORA_MODELS` won't be listed; with Debug Mode on, the bridge's Lua output shows the raw `iotSwitches` reply with the model code.
3. Open an issue with the model number, what works, what doesn't, and that output (remove anything personal first).
4. Or add the model to `DECORA_MODELS` yourself, run the tests (below) and open a pull request.

## Reporting problems

Open an issue with: driver versions, Control4 OS version, device model numbers, what you
expected, what happened, and the Lua output with Debug Mode on. Remove anything personal
(email, IP addresses, serial numbers, device ids) before posting.

## Building from source

A `.c4z` file is a zip of one driver folder:

```
cd src/bridge
zip -r ../../my_leviton_bridge.c4z driver.xml driver.lua hub_reporter.lua theory_updater.lua www
```

`hub_reporter.lua` and `theory_updater.lua` are shared add-ons and are the same in every driver folder.

Simulated tests (Lua 5.1, the version Control4 uses): `lua5.1 src/test_harness.lua`

New releases are added to `releases.json` with `tools/releases.py` (run it with `--help`).

Documentation: each driver's Documentation tab (`src/<driver>/www/documentation.html`) is made by `python3 tools/docgen.py` from `src/<driver>/doc.yaml`, driver.xml and driver.lua. Edit doc.yaml, not the HTML. Run `python3 tools/docgen.py --check` before every build: it fails if any property, action, command, event, variable or connection is not documented, or if the version history doesn't match the driver's version.

## Licence

Copyright (c) 2026-2027 Steven Stogrin and THEORY. Released under the MIT licence, see [LICENSE](LICENSE): anyone may use, change, share or sell this code, as long as the copyright and licence notice stay with it. It comes with no warranty.

Parts of the My Leviton protocol handling are adapted from ldata-ha (MIT licence); see
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
