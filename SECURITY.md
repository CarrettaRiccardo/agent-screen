# Security Policy

## Design

AgentScreen binds its media server and development proxy to the device's Tailscale IPv4 address, never `0.0.0.0`. URLs contain random 96-bit session identifiers, directory listing is disabled, and sessions expire automatically.

Tailscale access-control rules remain the primary authorization layer. Anyone permitted to reach the Mac and holding an active session URL can view that session until it expires or is stopped.

AgentScreen does not expose a public endpoint, install a cloud relay, or send captured frames to an AgentScreen service. The browser player currently loads the pinned HLS.js build from jsDelivr when native HLS is unavailable; video segments remain on the tailnet.

## Responsible Use

Desktop capture may include notifications, secrets, customer data, or unrelated windows. Start it only in response to an explicit request and stop it when it is no longer needed.

Use `agent-screen status` to inspect active sessions and `agent-screen stop` to stop all of them.

## Reporting A Vulnerability

Please do not open a public issue for a suspected vulnerability. Use GitHub's private vulnerability reporting for this repository and include reproduction steps, affected versions, and impact.

