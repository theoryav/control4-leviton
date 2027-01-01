# Leviton API reference

Endpoint notes for the Leviton family (My Leviton Bridge, Leviton Smart Breaker, Leviton Smart Outlet, Leviton Smart Dimmer, Leviton Fan Control). Last updated 2027-01-01.
Every endpoint and message we know of, whether the drivers use it today or not. No real tokens, ids or account details.

**Used**: a driver calls it today. **Not used**: known, not called. **Confirmed**: seen working on real equipment (driver version). **Simulated**: only in the test harness.

## Transport and auth

- No official public API. The bridge uses the My Leviton cloud that the My Leviton app and web site use. It can change without notice.
- Base URL: `https://my.leviton.com/api`. Plain HTTPS with JSON bodies. No live push: the bridge polls.
- Headers on every call: `Content-Type: application/json`, `Accept: application/json`, `Origin: https://myapp.leviton.com`, a matching `Referer`, `cache-control: no-cache`.
- After sign-in, the header `authorization` carries the raw session token (the `id` from the login answer, no "Bearer").
- List calls take a `filter` query parameter holding JSON (for example `{}` or `{"include":["residentialBreakers"]}`).
- A 401 on any call means the session ended: the bridge signs in again.
- Polling: every **Poll Interval** (default 30 s), plus quick polls 3, 8, 15 and 30 s after each command.

## Sign-in

### POST /Person/login?include=user
- Request: JSON `email`, `password`, and `code` when a two-factor code is entered in the **2FA Code** property.
- Returns: `id` (the session token), `userId`, and a `user` object (not read beyond the id).
- A 401 or 406 whose text mentions "two factor" or `Requirescode` means a code is needed (or the one sent was wrong). The bridge shows that in Status and waits for a code.
- Used: yes (bridge). Confirmed 2026.12.30.1 (sign-in). Two-factor path: Simulated.

## Account discovery

### GET /Person/{userId}/residentialPermissions
- Returns: a list of permissions. Fields read: `residentialAccountId` (the account), `residenceId` (a home the user can see).
- Used: yes (bridge, first step after sign-in). Confirmed 2026.12.30.1.

### GET /ResidentialAccounts/{accountId}/residences
- Returns: the homes on the account (`id`, `name`). Each `id` is a residence id used below.
- Used: yes. Confirmed 2026.12.30.1.

### GET /ResidentialAccounts/{accountId}
- Returns: the account. Field read: `primaryResidenceId`.
- Used: yes (adds the primary home when the permission list has none). Confirmed 2026.12.30.1.

## LWHEM (Gen 1 Wi-Fi hub) panels

### GET /Residences/{residenceId}/iotWhems  (filter `{}`)
- Returns: one entry per hub. Fields read: `id`, `name`, `connected` (hub online), leg voltages `rmsVoltageA` / `rmsVoltageB` (older answers: `rmsVoltage` / `rmsVoltage2`).
- Used: yes. Confirmed 2026.12.30.1.

### GET /IotWhems/{hubId}/residentialBreakers  (filter `{}`)
- Returns: the breakers on that hub. Same breaker fields as listed under [Breaker fields](#breaker-fields).
- Used: yes. Confirmed 2026.12.30.1.

### GET /IotWhems/{hubId}/iotCts  (filter `{}`)
- Returns: the current clamps. Fields read: `channel`, `usageType` (what the clamp measures, for example the grid feed), `activePower`, `activePower2` (watts, per leg).
- Used: yes (grid power shown on the bridge). Confirmed 2026.12.30.1.

### PATCH /IotWhems/{hubId}
- Request: `{"bandwidth": 1}`. Asks the hub to send live readings for a while, so power values are fresh.
- Returns: the hub record (not read).
- Used: only when the bridge property **Refresh Live Power** is on. Not confirmed (readings updated without it in testing).

## LDATA (Gen 2 Data Hub) panels

### GET /Residences/{residenceId}/residentialBreakerPanels  (filter `{"include":["residentialBreakers"]}`)
- Returns: one entry per Data Hub, with its breakers inside (`residentialBreakers[]`). Panel fields read: `id`, `name`, `model` (Data Hub is `DAU`), `status` (`READY` when online), `rmsVoltage` / `rmsVoltage2`.
- Used: yes. Simulated (no LDATA hub tested).

### PATCH /ResidentialBreakerPanels/{panelId}
- Request: `{"bandwidth": 1}`, same purpose as the LWHEM call.
- Used: only with **Refresh Live Power** on. Simulated.

## Breaker fields

Fields of a breaker record (from either hub type):

| Field | Meaning | Read |
|---|---|---|
| `id` | Breaker id (used for control) | yes |
| `name` | Name set in the app | yes |
| `model` | Breaker model; `NONE-1` / `NONE-2` mean an empty slot | yes |
| `position` | Slot number in the panel (decides which leg) | yes |
| `poles` | 1 or 2 | yes |
| `currentRating` | Amp rating | yes |
| `currentState` | Breaker state (on, tripped, off and so on) | yes |
| `remoteState` | Result of the last remote command (`RemoteON`, `RemoteOFF`; empty means on) | yes |
| `canRemoteOn` | Whether the breaker can be switched on remotely (Gen 2) | yes |
| `blinkLED` | Locate LED flashing | yes |
| `power`, `power2` | Watts per leg | yes |
| `rmsCurrent`, `rmsCurrent2` | Amps per leg | yes |
| `rmsVoltage`, `rmsVoltage2` | Volts per leg (0 when the breaker does not measure it; then the hub's leg voltage is used) | yes |
| `energyConsumption`, `energyConsumption2` | Energy total per leg (kWh) | yes |
| `overCurrent` | Over-current flag | yes |
| `operationalState` | `Normal` or a fault state | yes |
| `serialNumber` | Breaker serial (kept inside the driver, never shown in docs) | yes |

Single-pole breakers on leg 2 report in the "2" fields, so the bridge adds both legs.

## Breaker control

### PUT /ResidentialBreakers/{breakerId}
- Request: one of `{"remoteTrip": true}` (turn off), `{"remoteOn": true}` (turn on, Gen 2 breakers), `{"blinkLED": true|false}` (locate LED). The `Referer` header is the breaker's settings page on my.leviton.com.
- Returns: 200 with the breaker record. Errors carry `error.message`, shown in the child's Status.
- Used: yes (breaker driver On/Off/Identify). Confirmed 2026.12.30.1 for status only; remote trip and remote on not yet tested on real breakers.

## Decora Smart Wi-Fi devices

### GET /Residences/{residenceId}/iotSwitches  (filter `{"include":["iotButtons"]}`)
- Returns: every Decora Wi-Fi outlet, switch, dimmer and fan control in the home. Fields read:

| Field | Meaning |
|---|---|
| `id` | Device id |
| `residenceId` | Home it belongs to |
| `name` | Name in the app |
| `model` | Model code; decides outlet, dimmer or fan (list in the README) |
| `power` | `ON` or `OFF` |
| `brightness` | Level 1 to 100 (dimmers; fan speed for fan controls) |
| `canSetLevel` | Device can dim |
| `minLevel`, `maxLevel` | Level limits set in the app |
| `connected` | Online |
| `motionMode`, `motionOccupied` | Motion dimmer settings and current occupancy |
| `fault` | GFCI state: empty = protected, `GFCI_FAULT`, `MANUAL_TRIP` (test) |
| `serial` | Device serial (kept inside the driver) |
| `iotButtons` | Button records of the device (included by the filter, not read) |

- Used: yes. Confirmed 2026.12.30.1 with a D215R outlet (status).

### PUT /Residences/{residenceId}/iotSwitches/{deviceId}
- Request, one of: `{"power": "ON"}` / `{"power": "OFF"}`; `{"power": "ON", "brightness": 1..100}` (dimmer level or fan speed; level 0 is sent as power OFF); `{"identify": 10}` (flash the LED for 10 s); `{"silenceBuzzer": true}` (GFCI buzzer).
- Returns: 200, usually with the new `power` / `brightness`, which the bridge shows at once.
- Used: yes (outlet, dimmer, fan). On/off was used with an earlier outlet build; not re-checked on 2026.12.30.1. Dimmer and fan: Simulated.

## Messages between the drivers

Control4 `SendToDevice` messages, all parameters are strings.

Child to bridge:

| Message | Parameters | Meaning |
|---|---|---|
| `LEV_REGISTER` | `BREAKER_ID` or `DEVICE_ID` (empty when not set yet) | A child announces itself and the device it is set to |
| `LEV_UNREGISTER` | | Child removed |
| `LEV_GET_LIST` | | Ask for the devices of the child's type, for the selection list |
| `LEV_CONTROL` | `BREAKER_ID` or `DEVICE_ID`, `ACTION` (`ON`, `OFF`, `LEVEL` with `LEVEL`, `BLINK_ON`, `BLINK_OFF`, `IDENTIFY`, `SILENCE_BUZZER`) | Send a command |
| `LEV_REFRESH` | | Ask for a poll now |

Bridge to child:

| Message | Parameters | Meaning |
|---|---|---|
| `LEV_HELLO` | `BRIDGE` (device id) | Bridge started; children register again |
| `LEV_ASSIGN` | `ID` | Bridge picks the device for a new child |
| `LEV_LIST` | `LABELS`, `IDS` (one per line), `ONLINE`, `STATUS` | Answer to `LEV_GET_LIST` |
| `LEV_UPDATE` | the normalized breaker or device fields | New state after each poll |
| `LEV_MISSING` | `ID` | The device is no longer on the account |
| `LEV_RESULT` | `OK` (1/0), `MSG`, `ACTION` | Outcome of a `LEV_CONTROL` |
| `LEV_BRIDGE_STATUS` | `ONLINE` (1/0), `STATUS` | Bridge signed in or not |

Used: all. Confirmed 2026.12.30.1 for breaker and outlet children; dimmer and fan Simulated.
