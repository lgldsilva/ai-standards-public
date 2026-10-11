# Gemini CLI

Gemini CLI exposes its own footer instead of a documented external status-line command. Sync removes only a legacy ai-standards `statusLine` command and sets `ui.footer.hideContextPercentage=false` when that preference is unset. Explicit footer choices remain in `~/.gemini/settings.json`.

The native footer provides the current model and context percentage. The official settings reference documents `ui.footer.hideModelInfo`, `ui.footer.hideContextPercentage`, and footer item controls: [Gemini CLI configuration](https://geminicli.com/docs/reference/configuration/).

Gemini's native footer does not accept the shared renderer or expose a prompt-cache TTL to it. Implicit caching has no guaranteed expiry, so this footer does not show a countdown. The shared `AI_STATUSLINE_CACHE_TTL` override applies only to command-backed renderers.

Usage limits: native. When `ui.footer.items` is unset, Gemini derives its default footer item list, which already includes `quota` (remaining/limit, shown once quota stats are available), so sync writes nothing. An explicit `ui.footer.items` list is the user's choice; add `quota` to it manually if wanted. Sources: [footerItems.ts](https://github.com/google-gemini/gemini-cli/blob/main/packages/cli/src/config/footerItems.ts), [Footer.tsx](https://github.com/google-gemini/gemini-cli/blob/main/packages/cli/src/ui/components/Footer.tsx). See [usage-limits.md](~/.config/ai-standards/statusline/docs/usage-limits.md).
