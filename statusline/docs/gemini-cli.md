# Gemini CLI

Gemini CLI exposes its own footer instead of a documented external status-line command. Sync removes only a legacy ai-standards `statusLine` command and sets `ui.footer.hideContextPercentage=false` when that preference is unset. Explicit footer choices remain in `~/.gemini/settings.json`.

The native footer provides the current model and context percentage. The official settings reference documents `ui.footer.hideModelInfo`, `ui.footer.hideContextPercentage`, and footer item controls: [Gemini CLI configuration](https://geminicli.com/docs/reference/configuration/).

Gemini's native footer does not accept the shared renderer or expose a prompt-cache TTL to it. The shared `AI_STATUSLINE_CACHE_TTL` override applies only to command-backed renderers.
