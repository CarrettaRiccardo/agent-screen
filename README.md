<div align="center">

# AgentScreen

**See what your coding agent sees.**

Private screenshots, clips, live desktop streams, simulators, emulators, and development sites - sent from your Mac to your phone with one prompt.

[![CI](https://github.com/CarrettaRiccardo/agent-screen/actions/workflows/ci.yml/badge.svg)](https://github.com/CarrettaRiccardo/agent-screen/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-0f766e.svg)](LICENSE)
[![macOS](https://img.shields.io/badge/platform-macOS-111827.svg)](#requirements)
[![Tailscale](https://img.shields.io/badge/transport-Tailscale-111827.svg)](#why-tailscale)

</div>

You are away from your Mac. Codex or Claude says the feature is finished. Instead of asking for a description, ask:

> Show me what you are doing on the Mac.

The agent replies with a private link that opens on any device connected to your tailnet:

```text
http://my-mac.example.ts.net:18899/8d3b8c4f.../index.html

Live Mac desktop. Expires automatically in 30 minutes.
```

No new remote-control product. No AgentScreen account. No public stream. The native Codex or Claude remote session remains the command channel; AgentScreen adds the missing visual return channel.

## What It Can Show

| Ask for | AgentScreen action | Result |
|---|---|---|
| "Show me the app" | iOS Simulator or Android screenshot | Instant image link |
| "Show that animation" | 10-second app clip | MP4 link |
| "Stream your work" | Live Mac desktop | Browser player |
| "Show the Simulator live" | Live Simulator window | Browser player |
| "Let me try the site" | Tailnet proxy to localhost | Interactive website |

## 60-Second Setup

### 1. Install prerequisites

Install [Tailscale](https://tailscale.com/download/mac) on the Mac and phone, connect both to the same tailnet, and install FFmpeg:

```bash
brew install ffmpeg
tailscale up
```

Xcode Command Line Tools provide the Swift compiler:

```bash
xcode-select --install
```

### 2. Install AgentScreen

```bash
git clone https://github.com/CarrettaRiccardo/agent-screen.git
cd agent-screen
./install.sh
```

Add `~/.local/bin` to `PATH` if the installer asks, then fully restart Codex or Claude so it discovers the skill.

### 3. Check the machine

```bash
agent-screen doctor
```

For desktop streaming, grant Screen & System Audio Recording access to the terminal or native agent app that runs AgentScreen, then fully restart that app. Simulator and Android stills do not need this permission.

### 4. Ask naturally

```text
Show me the app.
Stream what you are doing on the Mac.
Show me the iOS Simulator live.
Let me try the development site on port 3000.
```

The included skill teaches Codex and Claude which capture mode to use and tells them to put the URL first.

## CLI

```bash
agent-screen shot [sim|android|screen|web] [--url URL]
agent-screen clip [sim|android|screen] --secs 10
agent-screen live [sim|android|screen] --ttl 1800
agent-screen web --port 3000 --ttl 1800
agent-screen status
agent-screen stop [SESSION_ID]
agent-screen doctor
```

Add `--json` before a capture command for stable agent-readable output:

```bash
agent-screen --json live screen
```

```json
{"url":"http://my-mac.example.ts.net:18899/.../index.html","kind":"live","target":"screen","id":"...","expires_in":"1800s"}
```

## Why Tailscale?

AgentScreen needs a phone-reachable URL without turning your development machine into a public media server. Tailscale is the default transport because it gives the Mac and phone a private WireGuard network, keeps existing tailnet ACLs in force, and requires no AgentScreen-hosted relay.

The default implementation binds directly to the Mac's Tailscale IP. The URL uses HTTP, but the connection is already encrypted end to end by the tailnet. This also works on tailnets where HTTPS certificates are disabled.

[Tailscale Serve](https://tailscale.com/docs/features/tailscale-serve) is a good optional transport for friendly HTTPS URLs, but it requires HTTPS to be enabled for the tailnet. Tailscale Funnel is intentionally out of scope because it makes services public.

### Why HLS instead of WebRTC?

This is a watch-and-review workflow, not remote desktop control. HLS gives reliable playback in phone browsers, simple static segments, easy expiry, and no signaling or TURN service. AgentScreen emits fragmented MP4 HLS with one-second keyframes; native HLS is used when available and [HLS.js](https://github.com/video-dev/hls.js/) covers Chrome and other MediaSource browsers.

The tradeoff is roughly 3-5 seconds of latency. WebRTC is a sensible future transport for sub-second viewing and interaction, but it would materially increase infrastructure and NAT-traversal complexity.

## How It Works

```mermaid
flowchart LR
  A["Codex or Claude remote chat"] -->|"show me"| B["agent-screen CLI"]
  B --> C{"Capture target"}
  C -->|"iOS"| D["simctl"]
  C -->|"Android"| E["adb"]
  C -->|"Mac"| F["ScreenCaptureKit"]
  C -->|"Website"| G["localhost proxy"]
  D --> H["Image, MP4, or HLS"]
  E --> H
  F --> H
  G --> I["Interactive site"]
  H --> J["Tailnet-only media server"]
  I --> K["Phone browser"]
  J --> K
```

The macOS capture helper uses ScreenCaptureKit and VideoToolbox. FFmpeg creates a rolling HLS playlist. A small Python server supplies correct HLS MIME types and byte-range responses. Live workers stay under the permission-bearing terminal session, while the media server and expiry jobs are managed independently.

## Security Model

- Binds only to the Tailscale IPv4 address, never all network interfaces.
- Uses random 96-bit session paths and disables directory listing.
- Applies the tailnet's existing access-control rules.
- Expires live sessions after 30 minutes and stills/clips after one hour by default.
- Stores media locally under `~/Library/Caches/AgentScreen` and removes it when stopped.
- Includes no AgentScreen cloud service, analytics, or telemetry.

Anyone who can reach the Mac through the tailnet and has an active URL can view that session. Full-desktop capture can expose sensitive material; agents are instructed to use it only when explicitly requested. See [SECURITY.md](SECURITY.md).

## Requirements

Current support is macOS-first:

- macOS 13 or newer
- Apple Silicon or Intel Mac
- Tailscale on the Mac and viewing device
- Python 3
- FFmpeg
- Xcode Command Line Tools
- Optional: Xcode Simulator, Android SDK/ADB, Google Chrome

Windows and Linux capture backends are welcome; the transport and browser player are already portable.

## Troubleshooting

### The phone cannot open the link

Confirm both devices are connected to the same tailnet. Run `tailscale status` on the Mac and make sure tailnet ACLs allow the phone to reach it.

### The player opens but stays at 0:00

Run `agent-screen status`, then restart the stream. AgentScreen waits for a real media segment before returning a URL. Browser playback matters here: a successful FFmpeg decode alone is not sufficient validation.

### Screen Recording is denied

Grant permission to the terminal or native agent app that launches AgentScreen, then fully quit and reopen it. macOS does not apply a new grant to an already-running process.

### The Simulator live stream cannot find a window

Bring the Simulator window on-screen. `shot sim` and `clip sim` use `simctl` directly and work even when the window is hidden.

## Roadmap

- Bundle the browser player for fully offline tailnets
- Optional Tailscale Serve integration
- Linux and Windows desktop capture
- Per-window Mac capture beyond Simulator
- WebRTC mode for sub-second latency
- Signed release artifacts and Homebrew distribution

## Contributing

Issues and pull requests are welcome. Start with [CONTRIBUTING.md](CONTRIBUTING.md), and keep the default experience private, local, and inspectable.

## License

MIT. See [LICENSE](LICENSE).
