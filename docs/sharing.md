# Share with other apps

AI Usage can save the limits it shows to a file on your Mac, so other
programs can show them too: a shell prompt, a status bar, a widget, or a
terminal like [Herdr](https://herdr.dev). Turn it on in **Settings › Share with
other apps**. On Linux, the
[AI Usage Plasma widget](https://github.com/burakgon/ai-usage-kde-widget)
2.2 or later writes the same file, with the same setting.

Those programs only read the file. They never sign in or call a provider, so
their numbers match the panel and your tools' sign-ins stay with AI Usage.

## The file

| System | Path |
| --- | --- |
| macOS | `~/Library/Application Support/AI Usage/Shared/usage.json` |
| Linux | `~/.local/state/ai-usage/usage.json` |

The Linux path is always under the home folder, whatever `XDG_STATE_HOME`
says, so a reader on another computer can find it from the home folder alone.
Each folder holds nothing else.

- **Only your user can read it.** It's created with permissions `0600`.
- **It holds what the panel shows, nothing more:** limits, plans, spend,
  credits, banked resets and refresh errors. No token, key, account ID or
  email.
- **It's rewritten after every refresh**, and when you change a setting it
  reports, such as the number mode. Each write replaces the file whole, so a
  reader never sees half of one.
- **It's removed** when you turn sharing off and when AI Usage quits. Only the
  latest reading is kept; there is no history. The Plasma widget can't clean
  up when Plasma quits, so on Linux the file stays until the next session and
  goes stale like any other.

Watch the `Shared` folder to pick up each new reading as it lands. Treat a
reading as out of date when `generatedAt` is older than twice
`refreshIntervalSeconds` plus a minute: AI Usage stopped without cleaning up,
or the Mac slept.

## Format

This is schema 1. Dates are ISO 8601 in UTC, without fractions:
`2026-12-08T09:00:00Z`. A value that isn't there is `null`, never left out.

```json
{
  "app": { "name": "AI Usage", "version": "0.6.0" },
  "displayMode": "left",
  "generatedAt": "2026-12-08T09:00:00Z",
  "lastRefreshAt": "2026-12-08T08:59:58Z",
  "providers": [
    {
      "creditBalance": null,
      "error": null,
      "extraUsage": { "currency": "USD", "limit": 50, "used": 12.4 },
      "fetchedAt": "2026-12-08T08:59:58Z",
      "id": "claude",
      "limits": [
        {
          "id": "weekly",
          "inMenuBar": true,
          "leftPercent": 36,
          "resetsAt": "2026-12-11T02:00:00Z",
          "runsOutAt": null,
          "startsAt": "2026-12-04T02:00:00Z",
          "title": "Weekly",
          "usedPercent": 64
        }
      ],
      "name": "Claude Code",
      "plan": "Max 20x",
      "resets": null,
      "status": "ok"
    }
  ],
  "refreshIntervalSeconds": 300,
  "schema": 1
}
```

### Top level

| Field | Type | Meaning |
| --- | --- | --- |
| `schema` | number | `1`. Refuse a file with a higher number. |
| `generatedAt` | date | When AI Usage wrote the file. |
| `app` | object | `name` and `version` of the app that wrote it: `"AI Usage"` on macOS, `"AI Usage KDE"` from the Plasma widget. |
| `refreshIntervalSeconds` | number | How often AI Usage refreshes. |
| `lastRefreshAt` | date | When the last refresh ran. |
| `displayMode` | string | `left` or `used`: the number the panel shows. |
| `providers` | array | The tracked tools that are installed, in the panel's order. |

### Provider

| Field | Type | Meaning |
| --- | --- | --- |
| `id` | string | `claude`, `codex`, `cursor`, `antigravity`, `copilot`, `devin`, `grok`, `kiro`, `zai`, `commandcode`, `tokenharbor` or `vibe`. More can appear: show one you don't know by its `name`. |
| `name` | string | The name the panel shows, such as `"Claude Code"`. |
| `plan` | string or null | As the provider names it, such as `"Max 20x"`. |
| `status` | string | `ok`; `stale` (a refresh failed, these are the last values); `error` (no reading); `loading` (not read yet). |
| `fetchedAt` | date or null | When these values were read. |
| `error` | object or null | Why the last refresh failed. |
| `limits` | array | The tool's usage limits. |
| `extraUsage` | object or null | Pay-as-you-go spend beyond the plan. |
| `creditBalance` | object or null | Prepaid credits left, such as Codex's. |
| `resets` | object or null | Banked usage-limit resets. |

### Limit

| Field | Type | Meaning |
| --- | --- | --- |
| `id` | string | `session`, `weekly`, `daily`, `sonnet`, `fable`, `sparkSession`, `sparkWeekly`, `totalUsage`, `autoUsage`, `apiUsage`, `credits`, `chat`, `completions`, `claudePool`, `claudePoolWeekly`, `argonWeekly`, `webSearches`, `freeTrial` or `monthly`. More can appear: show one you don't know by its `title`. |
| `title` | string | The name the panel shows, such as `"Weekly"`. |
| `usedPercent` | number | As the provider reports it. It can fall outside 0–100. |
| `leftPercent` | number | `100 - usedPercent`, kept within 0–100. |
| `resetsAt` | date or null | When the limit resets. |
| `startsAt` | date or null | When the current window started. |
| `runsOutAt` | date or null | When a session runs out at its average pace since it started, only when that comes before its reset. Windows of a day or longer never get one. |
| `inMenuBar` | boolean | Whether you put this limit in AI Usage's menu bar. |

### The rest

- **`error`:** `kind` is `authentication`, `rateLimited`, `temporary`,
  `unexpectedResponse` or `storage`. `message` is what the panel shows.
  `retryAt` is when AI Usage tries again, when the provider said, else `null`.
- **`extraUsage`:** `used`, `limit` (`null` without a monthly cap) and
  `currency`, an ISO code such as `USD`.
- **`creditBalance`:** `remaining` and `usdValue`.
- **`resets`:** `available`, and `expiresAt`, the known expirations soonest
  first. It can list fewer than `available`.

### Compatibility

New fields and new `id` values can appear without a new schema number, so
ignore the fields you don't know and show unknown tools and limits by name.
Removing a field or changing what one means raises `schema`.

## Examples

### In a terminal

```sh
FILE="$HOME/Library/Application Support/AI Usage/Shared/usage.json"

# Every limit, with what's left and when it resets
jq -r '.providers[] | .name as $tool | .limits[]
  | "\($tool) \(.title): \(.leftPercent | round)% left, resets \(.resetsAt // "-")"' "$FILE"
```

### In your prompt

```sh
# zsh: Claude's weekly limit on the right, as "W36%"
setopt PROMPT_SUBST
ai_usage() {
  jq -r '.providers[] | select(.id == "claude") | .limits[]
    | select(.id == "weekly") | "W\(.leftPercent | round)%"' \
    "$HOME/Library/Application Support/AI Usage/Shared/usage.json" 2>/dev/null
}
RPROMPT='$(ai_usage)'
```

### In Herdr

[`integrations/herdr`](../integrations/herdr) is a Herdr mod. It adds a section
under Spaces and Agents with each tool's limits, reset times and plan, and a
dialog with every limit. It shows the computer the selected space runs on:
this one, or another machine connected to Herdr where AI Usage or the Plasma
widget shares its file. It reads that machine's file through Herdr's own
connection, once a minute.

![AI Usage in Herdr's sidebar and its dialog](../integrations/herdr/preview.png)

1. Copy `integrations/herdr/mods/ai-usage` to `~/.config/herdr-app/mods/`.
2. Run **AI usage** from Herdr's palette to open the dialog.
3. For the sidebar section, copy Herdr's layout and switch to the copy:
   `herdr-app do layout.clone '{"name":"main","as":"main-usage"}'`. Then add
   this block to `sidebar-lists` in
   `~/.config/herdr-app/layouts/main-usage.json`, after `agents`:

   ```json
   { "id": "usage", "type": "block", "size": { "px": 308 }, "min": 66,
     "content": { "mod": "ai-usage", "props": { "part": "sidebar" } } }
   ```

   The copy doesn't get Herdr's later changes to its own layout.
   `ctrl-shift-l` switches back to Herdr's.

An agent in Herdr can do all of this from the mod's
[RECIPE.md](../integrations/herdr/RECIPE.md).
