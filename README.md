<p align="center">
  <img src="docs/media/cover.webp" alt="Knockback wordmark and vermilion K beside the illuminated edge of a graphite trackpad" width="1200">
</p>

<h1 align="center">Your trackpad knocks back.</h1>

<p align="center">
  Give a notification its own feel. Set an alarm you can snooze with two taps.<br>
  Tap a rhythm on your Mac and send it to a friend’s.
</p>

<p align="center">
  <strong>macOS 14+ · Force Touch · Native menu-bar app</strong>
</p>

<p align="center">
  <a href="#build-and-run"><strong>Build the app</strong></a> &nbsp;·&nbsp;
  <a href="#knock-a-friend">Knock a friend</a> &nbsp;·&nbsp;
  <a href="#browser-demo">Try the browser demo</a>
</p>

## Three ways to knock

| | What you can do |
| --- | --- |
| **Alerts** | Give Notification Center deliveries a sound, a vibration, and a strength of their own. Set a different effect for individual apps or mute them. |
| **Alarms** | Spin the wheels to set a countdown, a one-time alarm, or a daily alarm. Double-tap the trackpad to snooze. |
| **People** | Tap out a rhythm, send it to a friend, and hear their reply through your trackpad. Their Mac replays your timing with their chosen effects. |

<p align="center">
  <img src="docs/media/alarms.webp" alt="Knockback’s macOS Alarms pane with a 25-minute countdown selected on the hour, minute, and second wheels" width="1010">
</p>

## Build and run

You’ll need **macOS 14 or later**, a **Force Touch trackpad** for physical playback, and Apple’s **Command Line Tools**. To install the tools, run `xcode-select --install`.

```sh
git clone https://github.com/Aryan-Protein-Vala/Knockback.git
cd Knockback
./build.sh --open
```

The app opens from `build/Knockback.app`. In **Alerts**, click **Play test alert** to hear the trackpad motor. You can hear its knock even with your Mac’s speakers muted. Use the menu-bar waveform to reopen Knockback, pause trackpad alerts, or jump straight to Alarms or People.

`./build.sh --universal` bundles Apple Silicon and Intel builds. The script uses ad hoc signing by default. Public distribution uses Developer ID signing and notarization.

### Set up notification alerts

1. In **Alerts → Notification Center**, turn on **Listen**. If the store is unreadable, click **Choose notification folder** and select `db2`. If macOS still denies access, add `Knockback.app` under **Full Disk Access**, reopen it, and turn on **Listen**.
2. In **Effects**, choose a **Sound effect**, **Vibration**, and **Strength** for **Notifications**, **Alarms**, and **People**. Click **Preview** to try the selection. Choose **None** for both effects to silence a profile.
3. After an app’s first observed delivery, use **App rules** to customize or mute it. Enable **Open at login** to start Knockback when you sign in.

Knockback reads delivery times and app identifiers from the local Notification Center database. Its coverage is best-effort while Knockback is running and the Mac is awake. In-app banners and badge changes only qualify if there’s a corresponding Notification Center delivery. Notification titles, bodies, and attachments stay outside this integration. Playback and notification monitoring depend on private macOS interfaces that can change between releases. [Apple UserNotifications](https://developer.apple.com/documentation/usernotifications/unusernotificationcenter) · [Notification Center database](https://notiferry.com/macos-notification-center-sqlite-database)

### Try an alarm

Open **Alarms → Test 10s timer**. When it rings, double-tap the trackpad within 15 seconds, or choose **Snooze** in the app or menu bar. Open **Alarm settings** to set the snooze duration, enable native macOS banners, or add the standard macOS alarm sound to those banners. Trackpad playback requires an awake Mac with Knockback running.

## Knock a friend

Try two quick taps, a pause, then one last tap. Your friend’s Mac plays the same beat. They can tap out something different and send it right back.

1. Both Macs need Knockback and access to the same [HTTPS relay](#host-a-relay).
2. In **People → Add person → Create invite**, enter your friend’s name and the relay URL. Share the resulting code privately. On their Mac, they choose **Join invite**, enter your name, and paste the code.
3. Choose **Record** and lightly tap the glass with one finger. You can also use **Add tap** or Space. Record up to **24 taps in 8 seconds**, stop, then choose **Knock**.
4. Your friend can replay it or choose **Reply** to send a rhythm back. The relay can queue encrypted knocks for up to **seven days** when a Mac is offline.

The invite code is the shared secret for that pair. Knockback encrypts the rhythm before it reaches the relay. The relay operator can see connection metadata and encrypted message sizes. Create a new invite if the original code was shared widely.

### Host a relay

Copy [`Relay/`](Relay/) to a host with Docker Compose, point a DNS name to the host, and allow traffic on ports 80 and 443. From the `Relay` folder, run:

```sh
KNOCKBACK_HOSTNAME=knocks.example.com docker compose up -d --build
curl https://knocks.example.com/healthz
```

The health check returns `knockback-relay/1`. Enter the HTTPS address in Knockback. The Compose setup uses Caddy for HTTPS and Docker volumes for queued knocks and certificates.

If you already run an HTTPS reverse proxy, run `node server.mjs` and proxy to `127.0.0.1:47819`. Set `KNOCKBACK_RELAY_DATA` to change the storage path. For a test on one Mac, run `node Relay/server.mjs` from the project root and use `http://127.0.0.1:47819`. Two Macs need a relay address that both can reach. [Caddy reverse proxy guide](https://caddyserver.com/docs/quick-starts/reverse-proxy)

## Browser demo

Tap the pad, replay the beat, or copy a link carrying the rhythm’s timing. The first tap or replay starts the audio. The demo runs in your browser with no app or relay setup.

<p align="center">
  <img src="docs/media/rhythm-demo.webp" alt="The browser rhythm pad and a four-tap timeline, with controls to replay, load the example, clear, or copy the rhythm link" width="1160">
</p>

From the project root, serve [`Site/dist/`](Site/dist/) with Python 3:

```sh
python3 -m http.server 4187 --bind 127.0.0.1 --directory Site/dist
```

Open [the rhythm pad](http://127.0.0.1:4187/#play).

## Development and credits

[`Sources/`](Sources/) contains the SwiftUI app, Force Touch bridge, and notification reader. [`Relay/`](Relay/) is the Node.js relay. [`Site/dist/`](Site/dist/) is the buildless launch site.

```sh
./build.sh --test
./build/knockback-smoke --hardware
```

With Node.js available, the first command verifies synthetic notification polling, alarm scheduling, encrypted delivery in both directions, and relay persistence. The second plays a reference rhythm on the current trackpad.

The Force Touch bridge adapts parts of Cody Collier’s `nospeaker`. Its [MIT notice](LICENSE-NOSPEAKER) ships in the app bundle. Barlow Condensed uses the [SIL Open Font License](Resources/OFL-BarlowCondensed.txt). The site includes [Lenis](Site/dist/assets/LICENSE-Lenis.txt) and [GSAP](Site/dist/assets/LICENSE-GSAP.md).
