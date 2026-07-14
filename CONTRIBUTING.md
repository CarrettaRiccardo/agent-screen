# Contributing

AgentScreen is intentionally small. Changes should preserve three properties: private-by-default transport, one-command ergonomics for agents, and browser-tested output.

## Development

Requirements: macOS, Xcode Command Line Tools, Python 3, Bash, and FFmpeg for live tests.

```bash
git clone https://github.com/CarrettaRiccardo/agent-screen.git
cd agent-screen
make test
make build
```

Run a development checkout without installing it:

```bash
AGENT_SCREEN_HOME="$PWD" ./bin/agent-screen doctor
```

## Pull Requests

- Keep platform-specific capture code isolated.
- Add tests for serving, lifecycle, or parsing changes.
- Test media in a real browser; FFmpeg decoding alone does not validate browser playback.
- Do not add public-tunnel defaults or telemetry.
- Document new permissions and external network requests.

