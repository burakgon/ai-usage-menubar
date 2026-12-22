# AI Usage

Your coding tools' limits in Herdr's sidebar, in a section under Spaces and
Agents. Each tool gets its icon, name and plan. Under the name, each of its
main limits gets a line with a small bar, when the limit resets, and the
percent left (or used). Click the section for a dialog with every limit.

It follows the selected space. When that space runs on another computer
connected to Herdr, the section shows that computer's limits, under its name.

The numbers come from a file that AI Usage writes when its **Share with other
apps** setting is on:
- [AI Usage](https://github.com/burakgon/ai-usage-menubar), a macOS menu bar
  app, writes it on a Mac;
- the [AI Usage Plasma widget](https://github.com/burakgon/ai-usage-kde-widget)
  writes it on Linux.

The mod only reads that file: it never signs in or calls a provider.

![AI Usage](preview.png)

## What you see

**Sidebar section**, a layout block under Agents, 308px tall. Three tools
with seven limit lines fit, and more scroll. Text is 13px unless noted.

- **Heading row.** 30px tall, with a 6px top margin, 8px side margins and
  8px side padding.
  - On the left, "Usage" in 11.5px medium `dim`.
  - When the selected space runs on another computer, that computer's name
    comes next in `muted`, cut off when long.
  - Then "% left" (or "% used", from the file's `displayMode`) at 80%
    opacity. When the reading is stale, "not updating" in `working` takes
    its place. These parts are 6px apart.
  - On the right, a 26px button with a 7px radius and a 15px gauge
    (`gauge.svg`) in `dim`. Hovered, it gets a `hover` background and a
    `foreground` gauge. Its tooltip reads "All limits".
- **Rows**, under the heading. They have 8px side padding, 2px at the top,
  and 4px between tools. When they don't fit they scroll, and the scrollbar
  shows on hover.
- **One block per tool**, with 8px side padding, 3px at the top, 7px at the
  bottom and an 8px radius.
  - **Tool line**, 26px tall, gaps of 8px:
    - a 16px program icon;
    - the name in `foreground`. Claude Code and GitHub Copilot become
      "Claude" and "Copilot"; other names stay whole ("Command Code");
    - the plan on the right in 12px `dim`, cut off past 96px.
  - **Limit lines**, 20px tall and 2px apart, indented 24px so they start
    under the name. Their columns are 6px apart and line up down the whole
    section:
    - the limit's name in 11.5px `dim`. Its column is as wide as the longest
      name shown: 6.7px a character plus 2, between 36 and 84px;
    - a 4px rounded bar that takes the rest: `hover` track, `accent` fill,
      `working` from 60% used, `blocked` from 85% used;
    - when it resets ("3h 11m", "2d 17h", "5d"), right-aligned in 46px,
      11.5px `dim`, or `blocked` from 85% used;
    - the percent ("66%"), right-aligned in 34px, 12px medium: `foreground`,
      or the bar's `working` or `blocked` from 60% used.
  - **Which limits:** the tool's first two (session then weekly, where it
    has them), then any other limit the person put in AI Usage's menu bar
    (`inMenuBar`). At most three.
  - **A tool with no reading:** instead of the plan, its tool line ends in
    "Sign in again", "Rate limited" or "Couldn't check" in 12px `blocked`.
    While it loads, it shows "Checking…" in `dim`. It has no limit lines.
  - **Dimmed tools:** a tool showing its last reading after a failed
    refresh is drawn at 50% opacity. So is every tool while the whole
    reading is stale.
- **No reading to show:** under the heading, one 12px `dim` paragraph with
  an 18px line height and 8px side padding. Hovered, it turns `muted`.
  - On this Mac: "Turn on Share with other apps in AI Usage 0.6 or later to
    see your limits here."
  - On this computer under Linux: "Turn on Share with other apps in the AI
    Usage Plasma widget 2.2 or later to see your limits here."
  - On another computer: "Turn on Share with other apps in AI Usage on
    devbox to see its limits here."
  - Another computer that can't be read: "devbox needs a login: run hc
    machine login devbox." or "Can't reach devbox right now."
  - A newer format: "AI Usage writes a newer format. Update this mod."
  - A broken file: "AI Usage's file couldn't be read."
  - While another computer's reading is on its way, the section is empty.
- **Rail**, when the sidebar is narrower than 160px:
  - No heading.
  - One 40px-wide cell per tool, 2px apart, with 6px above the first.
  - Each cell has 6px padding above and below and a 6px radius. It holds a
    15px icon, and 5px below it a 24×3px bar of the tool's tightest limit
    shown.
  - A tool with no reading gets a 4px dot instead, `blocked` for an error.
  - With no reading to show, the rail is empty.

**Dialog**, 560px wide on `popover`, with 18px above and 4px below. Text is
12.5px `foreground` unless noted.

- **Header**, with 22px side padding and 16px below.
  - "AI Usage" in 15px semibold.
  - 3px under it, in 12px `dim`: "Updated just now" or "Updated 4m ago".
    - When the reading is stale: "Last updated 2h ago. Open AI Usage to
      update it." in `working`.
    - With no reading: "From the AI Usage menu bar app", or "From AI Usage"
      for another computer.
    - On another computer, its name comes first: "devbox · Updated 4m
      ago". When it can't be read, the line gives the reason, in the
      sidebar's words.
  - On the right, an "Esc" chip in 11px `dim`, with 7px by 3px padding and
    a 6px radius. Hovered, it gets a `hover` background and `foreground`
    text.
- **One section per tool**, with a 1px `border` line on top, 22px side
  padding, 16px above, 18px below and 16px between its parts:
  - **Title line:** a 16px icon, the full name in 13.5px semibold and the
    plan in `dim`, 8px apart.
  - **A stale tool** adds "Last reading · retrying in 8m" (or "Last reading
    · 5m ago") on the right in 12px `dim`, and the error's message under
    it in 12px `dim`.
  - **A tool with no reading** shows its error's message in `blocked`
    instead, or "Checking…" in `dim`.
  - **Every limit**, two to a line, 28px apart. Each has:
    - its name in 12px medium `muted`;
    - on the same baseline, 5px apart, its percent in 17px semibold
      (colored as in the sidebar) and "left" or "used" in 11px `dim`;
    - 6px below, a 4px bar;
    - 6px below that, "Resets in 2d 17h" in 11.5px `dim`. A limit with no
      reset keeps a blank line, so both of a pair stay level.
  - **Extras:** one 12px `dim` line, joined by middle dots: "Extra usage
    $12.40 of $50.00", "820 credits ($32.80)", "1 reset, next expires in
    6d 2h".
- **The tool list** scrolls past 640px. While the reading is stale, every
  tool is drawn at 60% opacity. With no tool to list, it reads "AI Usage
  isn't tracking an installed tool. Choose them in AI Usage › Settings." in
  `muted`.
- **No file:** 22px side padding and 12px between the parts.
  - On this computer:
    - "AI Usage isn't sharing its readings yet."
    - Two steps in `muted`, each with its number in 10.5px `muted` on an
      18px `hover` circle. On a Mac:
      1. "Get AI Usage 0.6 or later, the macOS menu bar app."
      2. "In AI Usage › Settings, turn on Share with other apps."

      Under Linux:
      1. "Get the AI Usage Plasma widget 2.2 or later."
      2. "In the widget's settings, turn on Share with other apps."
    - "Your limits show up here right after. No sign-in token leaves AI
      Usage." in `dim`.
    - Two 12px buttons, with 10px by 5px padding, a 7px radius and 85%
      opacity on hover. "Get AI Usage" is on `solid` and opens the app's
      or the widget's latest release. "How it works" is on `hover`.
  - On another computer:
    - "AI Usage on devbox isn't sharing its readings yet."
    - The steps "Get AI Usage there: the menu bar app 0.6 or later on a Mac,
      or the Plasma widget 2.2 or later on Linux." and "In its settings,
      turn on Share with other apps."
    - "Its limits show up here right after. No sign-in token leaves that
      computer." in `dim`.
    - One button, "How it works" on `solid`.
- **Another computer that can't be read:** the reason, in `muted`.
- **Newer or broken file:** the dialog reads "AI Usage writes a newer
  format (schema 2). Update this mod to read it." or "AI Usage's file
  couldn't be read." followed by the reason. Either way, the "How it works"
  button follows.

## How it behaves

- It shows no agent statuses; it isn't about agents.
- **Which computer:** the one the selected space runs on (`spaces()`: the
  active space's `machine`, null for this one).
  - A check every 250ms while the window shows notices another selection.
    The section empties until that computer's reading arrives.
  - A reading that arrives after another computer was selected is dropped.
- **On this computer:**
  - The file is `~/Library/Application Support/AI Usage/Shared/usage.json`
    on macOS and `~/.local/state/ai-usage/usage.json` elsewhere. Both are
    schema 1, documented in AI Usage's `docs/sharing.md`.
  - The mod watches the file's folder, or the folder above it while the
    file is missing.
  - It rereads the file the moment the folder changes, then waits 250ms
    before watching again. Turning sharing on shows up at once.
- **On another computer:**
  - First, `hc machine ls --json` gives the computer's state. Anything but
    `connected` shows why: a login it needs (`needs_login`), or that it
    can't be reached. Nothing runs there then.
  - Once per computer, a shell there finds the file. It prints the macOS or
    the Linux path, whichever exists, or else the one its system uses. It
    has 5 seconds.
  - The mod then reads the file with `readTextFile(path, {on})` when the
    computer is selected and every minute after. Its folder can't be
    watched from here.
  - A computer that hasn't answered within 15 seconds is shown as one it
    can't reach. Its next read starts with the next minute.
- **A one-minute timer** rereads the file, moves the countdowns and checks
  staleness. It's skipped while the window is hidden.
- **Staleness:** a reading is stale when `generatedAt` is older than twice
  `refreshIntervalSeconds` plus 60 seconds, or more than a minute ahead.
- **Hover:** a tool gets a `hover` background and a tooltip with every
  limit, one per line ("Weekly: 36% left, resets in 2d 17h"), or the error's
  message. A rail cell's tooltip starts with the tool's name.
- **Clicks:**
  - A tool, a rail cell, the notice or the gauge runs `mod.open {name:
    "ai-usage"}`. It opens the dialog, or closes it when it's open.
  - The palette entry "AI usage" opens it too.
  - Esc or the "Esc" chip closes it.
- Bars ease to a new width over 400ms.
- The dialog's buttons open a release page or the format guide in the
  browser.

## Built from

- **`mods/ai-usage/mod.json`:**
  - `"place": "none"`, title "AI Usage";
  - overlay `{ "kind": "dialog", "width": 560 }`;
  - a palette entry "AI usage" that runs `mod.open {name: "ai-usage"}`,
    with the words "limits quota claude codex cursor copilot rate".
- **`main.js`:** the view, from `gpui-kit` (`View`, `div`, `image`, `svg`)
  and `gpui-base` (`h_flex`, `v_flex`).
  - Props `{ "part": "sidebar" }` draw the sidebar section. Without `part`,
    it draws the dialog.
  - `file` overrides this computer's file path.
- **`usage.js`:** parsing (`missing`, `invalid`, `newer`, `ok`), both
  paths, the shell line that finds the file on another computer,
  staleness, countdowns, colors, the limit choice, the tooltip text and the
  extras line.
- **The layout:** the sidebar section needs a personal layout.
  1. `layout.clone {"name": "main", "as": "main-usage"}` copies Herdr's
     layout and switches to the copy.
  2. Add this block to `sidebar-lists`' children, after `agents`:

     ```json
     { "id": "usage", "type": "block", "size": { "px": 308 }, "min": 66,
       "content": { "mod": "ai-usage", "props": { "part": "sidebar" } } }
     ```

- **`herdr` functions:** `props`, `spaces`, `readTextFile` (with `on` for
  another computer), `watchFolder`, `home`, `theme`, `settings` (zoom),
  `window` (visible, platform), `run`, `closeOverlay`, `checking`, `exec`,
  `hc`.
- **Command:** `mod.open`.
- **Programs:**
  - `hc machine ls --json`, on this computer;
  - `sh`, once on each other computer selected, to find its file;
  - `open` on macOS and `xdg-open` elsewhere, only from the dialog's
    buttons.
- **Art:**
  - `gauge.svg`, drawn for this mod in `currentColor`.
  - The program icons are Herdr's own, in `icons/`. Claude, codex,
    antigravity and kiro are drawn as images. Cursor, copilot and grok are
    one color and tinted `foreground`.
  - Tools without an icon (devin, zai, commandcode, tokenharbor, vibe) get
    their initial in semibold `muted`, on a `hover` tile with a 4px radius.

## Watch out

- Read the block's props with `props()`, as Herdr's own sidebar does.
- `on_size_change` reports zoomed pixels. Divide by `settings().zoom` before
  comparing with 160.
- Close the dialog with `closeOverlay(props().overlay)`, passing its id.
- **`checking()`** is true during `herdr-app check`. Start no watch, and run
  nothing on another computer, then.
- **Another computer:**
  - `home()` is this computer's. Find another computer's file with a shell
    there.
  - `watchFolder` only watches this computer, so read another computer's
    file on a timer.
  - Give its `exec` a short timeout; the default is 30 seconds.
    `readTextFile` and `hc` have no time limit of their own, so race the
    whole read against `cx.sleep` (there's no `setTimeout`).
  - Read one computer at a time, and drop a reading that arrives after
    another space was selected.
- **Layouts:** Herdr's shipped layouts are read-only, so the section needs a
  clone. A clone never gets Herdr's updates. The mod itself works without
  one, from the palette.
- **Sizes:** blocks have fixed sizes. 308px fits three tools; drag the
  divider for more. A mod can't measure text, so the name column is
  estimated from the longest limit name.
- **Access:**
  - The mod reads a file outside its own folder, on this computer and on the
    other computers connected to Herdr.
  - It runs `hc machine ls` here, and `sh` on the other computer selected, to
    find that file.
  - It runs `open` or `xdg-open` only from the dialog's buttons.
  - It doesn't use the network beyond Herdr's own connection to the
    machine.
- **Don't fetch usage from the providers here.** AI Usage already refreshes
  those sign-ins, and two apps refreshing one sign-in can invalidate it.

## Done when

- `herdr-app check mods/ai-usage` passes.
- With no file, the section shows its notice, and the dialog shows the two
  steps and both buttons.
- Writing a valid file shows its tools within a second, with no restart.
- A limit 60% used has an amber bar and percent. At 85% used, its bar,
  percent and reset turn red.
- With `generatedAt` an hour old and a 300-second interval, the heading says
  "not updating" and the tools dim.
- Narrower than 160px, the sidebar shows the rail cells.
- Clicking a tool opens the dialog; Esc closes it.
- Selecting a space on another computer puts its name in the heading. The
  section then shows its limits, or why it can't: a login it needs, no
  answer, or no file there.
- Selecting a space on this computer again shows its limits as before.
