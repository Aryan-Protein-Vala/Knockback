# Knockback

Your Mac knocks. You knock back.

Knockback is a native macOS menu-bar app for Force Touch trackpads. It turns Notification Center deliveries and alarms into sound and vibration. In People, you can record a rhythm, send it to another Mac, and tap out a reply.

## Open the app

From this folder, build and open Knockback with Apple's Command Line Tools:

```sh
./build.sh --open
```

The app targets macOS 14 and later. The build script writes `build/Knockback.app`. Run `./build.sh --universal` to include Apple Silicon and Intel code in one build. Local builds are ad hoc signed by default. To distribute the app publicly, use Developer ID signing and notarization.

## Alerts

1. Start with **Play test alert**. The sound comes from the trackpad, which you can hear even with the Mac muted.
2. Turn on **Listen** under Notification Center. If the system store is unreadable, try **Choose notification folder** and select the `db2` folder. If macOS still denies access, use **Full Disk Access** to add `Knockback.app`, then reopen it and turn on Listen.
3. Set a separate sound, vibration, and strength for **Notifications**, **Alarms**, and **People**. An app appears in **App rules** after its first observed delivery. From there, mute it or override the default effects. Set both effects to **None** for a silent profile.
4. Use the menu-bar waveform to open Knockback or pause alerts. **Open at login** keeps it running after signing in.

Knockback reads the app identifier and delivery metadata from the local Notification Center SQLite database. Notification titles, bodies, and attachments are never queried or sent to the relay. Delivery is best-effort for alerts macOS records while Knockback is running and awake. In-app pop-ups, badge-only changes and notifications that never reach that database are outside its coverage. macOS’s built-in Notification Center API is scoped to the calling app. The system database and Force Touch framework are private macOS interfaces. [Apple UserNotifications](https://developer.apple.com/documentation/usernotifications/unusernotificationcenter) · [Notification database schema and coverage](https://notiferry.com/macos-notification-center-sqlite-database)

## Alarms

Set a countdown, one-time alarm, or daily schedule. Try **Try a 10-second timer** first. When an alarm rings, double-tap the trackpad within 15 seconds, or use Snooze in the window or menu bar. Enable macOS banners if you also want a normal system reminder. A separate switch adds macOS’s standard alarm sound to that banner. Trackpad playback requires Knockback and an awake Mac.

## Knock a friend

Both Macs need Knockback and access to one HTTPS relay. The relay can run on a server, independent of both Macs.

1. Open **People → Add person → Create invite**. Enter your friend’s name and the relay URL.
2. Send the invite code privately to that friend. They open **People → Add person → Join invite**, enter your name, and paste the code.
3. Press **Record**, then lightly tap the trackpad with one finger. **Add tap** or Space works too. The app keeps up to 24 taps and eight seconds of timing. Stop, optionally play the draft, then press **Knock**.
4. The recipient’s trackpad replays the original timing with their chosen People effects. They can replay the knock or press **Reply** to record a response. The relay can hold encrypted knocks for up to seven days when their Mac is offline.

Each invite is for one person. The code is the shared secret for that pairing. Share it through a private channel. Removing a person forgets the pairing and its history on this Mac. Create a new invite if an old code was shared widely. The relay stores encrypted knocks in directional mailboxes. The relay operator can observe connection metadata and message sizes and availability.

### Relay setup

For a public relay, copy the `Relay` folder onto a host with Docker Compose. Point a DNS name at the host and allow HTTPS and HTTP on ports 443 and 80. From within that folder:

```sh
KNOCKBACK_HOSTNAME=knocks.example.com docker compose up -d --build
curl https://knocks.example.com/healthz
```

Use the HTTPS address in Knockback. The health check returns `knockback-relay/1`. The Compose configuration puts Caddy in front of the Node relay and persists queued knocks and certificates in Docker volumes. If you already have an HTTPS reverse proxy, run `node server.mjs` and proxy to `127.0.0.1:47819`. The relay's disk location can be set with `KNOCKBACK_RELAY_DATA`. Leave the Node HTTP listener behind the proxy. [Caddy reverse proxy guide](https://caddyserver.com/docs/quick-starts/reverse-proxy)

For a loopback test on one Mac, run `node Relay/server.mjs` and use `http://127.0.0.1:47819`. Loopback addresses are for local development. They refer to each Mac separately, so a friend needs a relay address reachable from their machine.

## Launch site

The launch site is in [Site/dist](Site/dist). It includes a browser rhythm recorder with optional sound, replay, and links that carry tap timing. Run it locally from this directory:

```sh
python3 -m http.server 4187 --bind 127.0.0.1 --directory Site/dist
```

Open [the local preview](http://127.0.0.1:4187). The app and site use Barlow Condensed under its [SIL Open Font License](Resources/OFL-BarlowCondensed.txt).

## Verification

```sh
./build.sh --test
./build/knockback-smoke --hardware
```

The first command uses a synthetic Notification Center database and an isolated local relay. It checks both directions of encrypted delivery, tap spacing, duplicate retries, authenticated payloads, alarm recurrence, and queue durability. The second plays a short reference rhythm on the current trackpad.

The Force Touch bridge adapts parts of Cody Collier’s MIT-licensed `nospeaker`, including its device and touch interface. The upstream notice is in [LICENSE-NOSPEAKER](LICENSE-NOSPEAKER) and ships in the app bundle.
