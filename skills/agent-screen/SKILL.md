---
name: agent-screen
description: Show the user visual work from their computer through private AgentScreen links. Use when the user asks to see the current app, simulator, emulator, website, desktop, agent progress, animation, or live work; says "show me", "what does it look like", "stream your work", or "let me try the site"; or when a visual check is more useful than a description.
---

# AgentScreen

Use `agent-screen` to return a private tailnet URL the user can open from another device.

## Choose The Smallest Useful View

- Current app appearance: run `agent-screen --json shot sim` when an iOS Simulator is active, or `shot android` for Android.
- Current Mac desktop: run `agent-screen --json shot screen` only when the user asks for the desktop or agent workspace.
- Motion or a transition: run `agent-screen --json clip <target> --secs 10`.
- Ongoing work: run `agent-screen --json live screen`.
- Live Simulator or emulator: run `agent-screen --json live sim` or `live android`.
- Interactive website: run `agent-screen --json web --port <port>`.
- Website screenshot: run `agent-screen --json shot web --url <url>`.

Prefer a still unless the user asks to watch motion, ongoing progress, or a live stream. Full-desktop capture can reveal notifications, credentials, or unrelated windows; use it only when the request clearly includes the Mac screen or desktop.

## Return The Result

Parse the JSON output and put its `url` on the first line of the reply. Add one short sentence describing what the link shows. Do not bury the URL in setup details.

For stills, also inspect the local file when the CLI reports one so visual claims are evidence-based. Streams expire automatically; stop one early with `agent-screen stop <id>` when it is no longer useful.

## Handle Failures

Run `agent-screen doctor` when capture fails.

- If Tailscale is unavailable, tell the user both devices must be connected to the same tailnet.
- If Screen Recording is denied, explain that only desktop and live Simulator capture require it, and that the terminal or agent app must be fully restarted after granting access.
- If a Simulator window is not visible, bring Simulator on-screen before retrying `live sim`; stills and clips do not require a visible window.
- If a dev-site port is closed, start the development server before retrying `agent-screen web`.

