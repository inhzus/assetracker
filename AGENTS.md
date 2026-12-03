# Agent notes

See [DEVELOPMENT.md](DEVELOPMENT.md) for build, test and layout details.

## UI testing

- Use the `lcu` MCP tools (`mcp__lcu__js`, i.e. the `cua` API) to drive and check the running app for UI tests.
- Never build a separate copy of the app (no duplicate bundles or renamed bundle IDs) for testing. If Assetracker
  is already running, quit it first, then launch `build/Assetracker.app` and test that.
