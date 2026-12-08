// AI Usage in Herdr: your coding tools' limits, read from the file the
// AI Usage menu bar app shares. Nothing here signs in or calls a provider:
// AI Usage already does, and two apps refreshing one sign-in would race.
//
// In a layout block with props { part: "sidebar" } it's a sidebar section
// like Spaces and Agents. Opened from the palette ("AI usage") or a click on
// that section, it's a dialog with every limit.
//
// It shows the computer the selected space runs on: this one, or another
// machine where AI Usage (or its Plasma widget on Linux) shares its file.

import { View, div, image, svg } from "gpui-kit";
import { h_flex, v_flex } from "gpui-base";
import {
  checking, closeOverlay, exec, hc, home, props, readTextFile, run, settings, spaces, theme, watchFolder, window,
} from "herdr";
import {
  DOWNLOAD_URL, GUIDE_URL, LINUX_DOWNLOAD_URL, LOCATE, ago, appName, awayText, countdown, details, extras, fill,
  iconFor, isStale, localFile, low, modeWord, ordered, parse, picked, problem, shortName, shown, tightest,
} from "./usage.js";

// How long another computer gets to answer. A read there has no time limit
// of its own, and a hung one would keep the section empty.
const REMOTE_WAIT = 15_000;
const UNREACHABLE = { state: "away", why: "unreachable" };

// Below this the sidebar is a rail, as Spaces and Agents treat it.
const EXPANDED = 160;

export default class AIUsage extends View {
  init(_props, cx) {
    // Layout blocks and overlays hand their props through props(), as the
    // shipped sidebar reads them.
    const options = props() ?? {};
    this.part = options.part ?? null;
    this.platform = window()?.platform;
    this.file = options.file ?? localFile(home(), this.platform);
    this.folder = parentOf(this.file);
    // The selected space's computer, null for this one, and each other
    // computer's file once found there.
    this.machine = selectedMachine();
    this.remoteFiles = {};
    this.result = { state: "loading" };
    this.now = Date.now();
    this.reload(cx);
    // Countdowns and the stale check follow the clock, and another computer's
    // file is read again. Skipped while the window is hidden; on this
    // computer the watch below brings each new reading at once.
    cx.timer.every(60_000, (cx) => {
      if (window()?.visible === false) return;
      this.reload(cx);
    });
    // Another space selected: a cheap look, as the shipped sidebar looks.
    cx.timer.every(250, (cx) => {
      if (window()?.visible === false) return;
      const machine = selectedMachine();
      if (machine === this.machine) return;
      this.machine = machine;
      this.result = { state: "loading" };
      this.reload(cx);
      cx.notify();
    });
  }

  async close() {
    this.closed = true;
    this.watch?.cancel();
  }

  reload(cx) {
    const machine = this.machine;
    if (machine !== null && (checking() || this.reading === machine)) return;
    this.reading = machine;
    cx.spawn(async (cx) => {
      let result;
      try {
        result = machine === null
          ? parse(await readTextFile(this.file))
          : await Promise.race([this.readOn(machine), cx.sleep(REMOTE_WAIT).then(() => UNREACHABLE)]);
      } catch (error) {
        result = machine === null ? { state: "invalid", reason: String(error?.message ?? error) } : UNREACHABLE;
      }
      if (this.reading === machine) this.reading = undefined;
      // Another space was selected meanwhile: its own read is on the way.
      if (machine !== this.machine) return;
      this.result = result;
      this.now = Date.now();
      this.follow(cx);
      cx.notify();
    });
  }

  // Another computer: its state first (asleep, or a login it needs), then its
  // own file, found once with a shell there.
  async readOn(machine) {
    const state = await machineState(machine);
    if (state && state !== "connected") return { state: "away", why: state };
    this.remoteFiles[machine] ??= await locate(machine);
    return parse(await readTextFile(this.remoteFiles[machine], { on: machine }));
  }

  // Waits on the file's own folder, which holds nothing else. Until that
  // folder exists, waits on AI Usage's folder above it (watches reach into
  // subfolders on macOS), so turning sharing on shows here at once. With
  // neither folder there, the minute timer looks for the file.
  follow(cx) {
    // Another computer's folder can't be watched from here: the minute timer
    // reads its file.
    if (this.machine !== null) {
      this.watch?.cancel();
      this.watching = null;
      return;
    }
    const folder = this.result.state === "missing" ? parentOf(this.folder) : this.folder;
    if (this.closed || checking() || folder === this.watching) return;
    this.watch?.cancel();
    this.watching = folder;
    const generation = (this.generation = (this.generation ?? 0) + 1);
    cx.spawn(async (cx) => {
      try {
        for (;;) {
          this.watch = watchFolder(folder);
          const changed = await this.watch;
          if (this.closed || generation !== this.generation || changed.length === 0) break;
          this.reload(cx);
          await cx.sleep(250);
        }
      } catch {
        // The folder isn't there (yet) or watches ran out: the timer carries on.
      } finally {
        if (generation === this.generation) this.watching = null;
      }
    });
  }

  render() {
    const t = theme();
    return this.part === "sidebar" ? this.renderSidebar(t) : this.renderDialog(t);
  }

  // Shared marks.

  /** A short track with the percent's fill: the theme's accent while there's
   *  room, amber then red as the limit runs out. */
  bar(t, limit, mode, height) {
    return div().h(height).w_full().rounded(height).bg(t.hover).overflow_hidden()
      .child(div().h_full().w(`${shown(limit, mode).fill}%`).rounded(height).bg(fill(t, limit.usedPercent))
        .transition("width", { duration: 400, easing: "ease-out" }));
  }

  /** The percent's color: plain while there's room, the bar's amber or red
   *  once the limit runs low, as AI Usage colors it. */
  number(t, limit) {
    return low(limit.usedPercent) ? fill(t, limit.usedPercent) : t.foreground;
  }

  icon(t, p, size) {
    const known = iconFor(p.id);
    if (known) {
      const [path, tint] = known;
      return tint ? svg(path).size(size).flex_none().text_color(t.foreground) : image(path).size(size).flex_none();
    }
    // No icon in Herdr for this tool: its initial on a quiet tile.
    return h_flex().size(size).flex_none().items_center().justify_center().rounded(4).bg(t.hover)
      .text_size(Math.round(size * 0.6)).font_semibold().text_color(t.muted).child(p.name.slice(0, 1));
  }

  // The sidebar section: a heading, then each tool: its icon, name and plan
  // as an agent row, and under the name one line per limit: name, bar, when
  // it resets and percent, in columns that line up down the whole section.

  renderSidebar(t) {
    const narrow = this.width !== undefined && this.width < EXPANDED;
    const { state, doc } = this.result;
    const stale = state === "ok" && isStale(doc, this.now);
    let rows = [];
    if (state === "ok" && narrow) {
      rows = doc.providers.map((p) => this.railCell(t, p, doc.displayMode, stale));
    } else if (state === "ok") {
      const label = labelWidth(doc.providers);
      rows = doc.providers.map((p) => this.tool(t, p, doc.displayMode, stale, label));
    } else if (!narrow) {
      rows = [this.sidebarNotice(t, state)];
    }
    return v_flex()
      .id("ai-usage-sidebar")
      .size_full()
      .min_h(0)
      .text_size(13)
      .on_size_change((size, cx) => {
        const width = size.width / (Number(settings().zoom) || 1);
        if (width === this.width) return;
        this.width = width;
        cx.notify();
      })
      .when(!narrow, (el) => el.child(this.heading(t, state === "ok" ? doc.displayMode : null, stale)))
      .child(
        v_flex()
          .id("ai-usage-rows")
          .flex_1()
          .min_h(0)
          .px(narrow ? 0 : 8)
          .pt(narrow ? 6 : 2)
          .gap(narrow ? 2 : 4)
          .overflow_y_scrollbar()
          .mode("hover")
          .children(rows),
      );
  }

  heading(t, mode, stale) {
    return h_flex()
      .h(30)
      .flex_none()
      .mx(8)
      .mt(6)
      .px(8)
      .items_center()
      .justify_between()
      .text_size(11.5)
      .font_medium()
      .text_color(t.dim)
      .child(
        h_flex().flex_1().min_w(0).gap(6).items_center()
          .child(div().flex_none().child("Usage"))
          .when(this.machine !== null, (el) => el.child(div().min_w(0).truncate().text_color(t.muted).child(this.machine)))
          .when(Boolean(mode) && !stale, (el) => el.child(div().flex_none().opacity(0.8).child(`% ${modeWord(mode)}`)))
          .when(stale, (el) => el.child(div().text_color(t.working).child("not updating"))),
      )
      .child(
        h_flex()
          .id("ai-usage-open")
          .size(26)
          .flex_none()
          .items_center()
          .justify_center()
          .rounded(7)
          .text_color(t.dim)
          .hover((s) => s.bg(t.hover).text_color(t.foreground))
          .cursor_pointer()
          .tooltip("All limits")
          .on_click(openDialog)
          .child(svg("mods/ai-usage/gauge.svg").size(15).flex_none()),
      );
  }

  tool(t, p, mode, stale, label) {
    const missing = p.status === "error" || p.status === "loading";
    const limits = missing ? [] : picked(p);
    return v_flex()
      .id(`ai-usage-${p.id}`)
      .flex_none()
      .px(8)
      .pt(3)
      .pb(7)
      .rounded(8)
      .hover((s) => s.bg(t.hover))
      .cursor_pointer()
      .tooltip(details(p, mode, this.now))
      .on_click(openDialog)
      .when(stale || p.status === "stale", (el) => el.opacity(0.5))
      .child(
        h_flex().h(26).gap(8).items_center()
          .child(this.icon(t, p, 16))
          .child(div().flex_1().min_w(0).truncate().text_color(t.foreground).child(shortName(p)))
          .child(missing
            ? div().flex_none().text_size(12).text_color(p.status === "error" ? t.blocked : t.dim).child(problem(p))
            : div().flex_none().max_w(96).truncate().text_size(12).text_color(t.dim).child(p.plan ?? "")),
      )
      .when(limits.length > 0, (el) => el.child(
        v_flex().gap(2).children(limits.map((limit) => this.line(t, limit, mode, label))),
      ));
  }

  // A limit under its tool's name, on one baseline: its name, its bar, when
  // it resets (red once it's nearly spent, when that's what counts) and its
  // percent.
  line(t, limit, mode, label) {
    return h_flex().h(20).pl(24).gap(6).items_center()
      .child(div().w(label).flex_none().truncate().text_size(11.5).text_color(t.dim).child(limit.title))
      .child(div().flex_1().min_w(0).child(this.bar(t, limit, mode, 4)))
      .child(div().w(46).flex_none().text_right().text_size(11.5)
        .text_color(limit.usedPercent >= 85 ? t.blocked : t.dim).child(countdown(limit.resetsAt, this.now) ?? ""))
      .child(div().w(34).flex_none().text_right().text_size(12).font_medium().text_color(this.number(t, limit)).child(shown(limit, mode).text));
  }

  railCell(t, p, mode, stale) {
    const limit = p.status === "error" || p.status === "loading" ? null : tightest(picked(p));
    return h_flex().flex_none().justify_center().child(
      v_flex()
        .id(`ai-usage-${p.id}`)
        .w(40)
        .py(6)
        .gap(5)
        .rounded(6)
        .items_center()
        .hover((s) => s.bg(t.hover))
        .cursor_pointer()
        .tooltip(`${p.name}\n${details(p, mode, this.now)}`)
        .on_click(openDialog)
        .when(stale || p.status === "stale", (el) => el.opacity(0.5))
        .child(this.icon(t, p, 15))
        .child(limit
          ? div().w(24).child(this.bar(t, limit, mode, 3))
          : div().size(4).rounded_full().bg(p.status === "error" ? t.blocked : t.hover)),
    );
  }

  sidebarNotice(t, state) {
    const where = this.machine;
    const text = state === "away" ? awayText(where, this.result.why)
      : state === "missing" && where ? `Turn on Share with other apps in AI Usage on ${where} to see its limits here.`
      : state === "missing" ? `Turn on Share with other apps in ${appName(this.platform)} to see your limits here.`
      : state === "newer" ? "AI Usage writes a newer format. Update this mod."
      : state === "invalid" ? "AI Usage's file couldn't be read."
      : "";
    return div()
      .id("ai-usage-notice")
      .px(8)
      .text_size(12)
      .line_height("18px")
      .text_color(t.dim)
      .cursor_pointer()
      .hover((s) => s.text_color(t.muted))
      .on_click(openDialog)
      .child(text);
  }

  // The dialog: every limit of every tool, two to a line, drawn as AI Usage's
  // own dashboard draws them.

  renderDialog(t) {
    const { state, doc } = this.result;
    const stale = state === "ok" && isStale(doc, this.now);
    return v_flex()
      .id("ai-usage")
      .w_full()
      .pt(18)
      .pb(4)
      .bg(t.popover)
      .text_size(12.5)
      .text_color(t.foreground)
      .child(this.header(t, state, doc, stale))
      .child(state === "ok" ? this.providers(t, doc, stale) : this.notice(t));
  }

  header(t, state, doc, stale) {
    let detail = "Reading AI Usage's file…";
    if (state === "ok") {
      detail = stale
        ? `Last updated ${ago(doc.generatedAt, this.now)}. Open AI Usage to update it.`
        : `Updated ${ago(doc.lastRefreshAt ?? doc.generatedAt, this.now)}`;
    } else if (state === "away") {
      detail = awayText(this.machine, this.result.why);
    } else if (state !== "loading") {
      detail = this.machine === null ? "From the AI Usage menu bar app" : "From AI Usage";
    }
    if (this.machine !== null && state !== "away") detail = `${this.machine} · ${detail}`;
    return h_flex()
      .px(22)
      .pb(16)
      .items_center()
      .gap(8)
      .child(
        v_flex().flex_1().min_w(0).gap(3)
          .child(div().text_size(15).font_semibold().child("AI Usage"))
          .child(div().text_size(12).truncate().text_color(stale ? t.working : t.dim).child(detail)),
      )
      .child(
        div()
          .id("ai-usage-esc")
          .flex_none()
          .px(7)
          .py(3)
          .rounded(6)
          .text_size(11)
          .text_color(t.dim)
          .cursor_pointer()
          .hover((s) => s.bg(t.hover).text_color(t.foreground))
          .on_click(() => closeOverlay(props().overlay))
          .child("Esc"),
      );
  }

  providers(t, doc, stale) {
    if (doc.providers.length === 0) {
      return div().px(22).pb(16).text_color(t.muted).child("AI Usage isn't tracking an installed tool. Choose them in AI Usage › Settings.");
    }
    return v_flex()
      .id("ai-usage-list")
      .max_h(640)
      .overflow_y_scrollbar()
      .when(stale, (el) => el.opacity(0.6))
      .children(doc.providers.map((p) => this.provider(t, p, doc.displayMode)));
  }

  provider(t, p, mode) {
    const limits = ordered(p);
    const pairs = [];
    for (let i = 0; i < limits.length; i += 2) pairs.push(limits.slice(i, i + 2));
    const more = extras(p, this.now);
    return v_flex()
      .px(22)
      .pt(16)
      .pb(18)
      .gap(16)
      .border_t(1)
      .border_color(t.border)
      .child(
        h_flex().items_center().gap(8)
          .child(this.icon(t, p, 16))
          .child(div().flex_none().text_size(13.5).font_semibold().child(p.name))
          .child(div().flex_1().min_w(0).truncate().text_color(t.dim).child(p.plan ?? ""))
          .when(p.status === "stale", (el) => el.child(div().flex_none().text_size(12).text_color(t.dim).child(this.lastReading(p)))),
      )
      .when(p.status === "error", (el) => el.child(div().text_color(t.blocked).child(p.error?.message ?? "Couldn't read this tool's usage.")))
      .when(p.status === "loading", (el) => el.child(div().text_color(t.dim).child("Checking…")))
      .when(p.status === "stale" && Boolean(p.error?.message), (el) => el.child(div().text_size(12).text_color(t.dim).child(p.error.message)))
      .children(pairs.map((pair) =>
        h_flex().gap(28).items_start()
          .children(pair.map((limit) => this.meter(t, limit, mode).flex_1().min_w(0)))
          .when(pair.length === 1, (el) => el.child(div().flex_1()))))
      .when(Boolean(more), (el) => el.child(div().text_size(12).text_color(t.dim).child(more)));
  }

  // A limit in the dialog: its name and percent, the bar, when it resets.
  meter(t, limit, mode) {
    const reset = countdown(limit.resetsAt, this.now);
    return v_flex().gap(6)
      .child(
        h_flex().items_baseline().gap(5)
          .child(div().flex_1().min_w(0).truncate().text_size(12).font_medium().text_color(t.muted).child(limit.title))
          .child(div().flex_none().text_size(17).font_semibold().text_color(this.number(t, limit)).child(shown(limit, mode).text))
          .child(div().flex_none().text_size(11).text_color(t.dim).child(modeWord(mode))),
      )
      .child(this.bar(t, limit, mode, 4))
      // A blank line keeps both meters of a pair the same height.
      .child(div().text_size(11.5).text_color(t.dim).child(reset ? `Resets in ${reset}` : " "));
  }

  lastReading(p) {
    const retry = p.error?.retryAt ? countdown(p.error.retryAt, this.now) : null;
    if (retry) return `Last reading · retrying in ${retry}`;
    return p.fetchedAt ? `Last reading · ${ago(p.fetchedAt, this.now)}` : "Last reading";
  }

  // Missing, unreadable or newer file: what to do about it.
  notice(t) {
    const { state, reason, schema } = this.result;
    const body = v_flex().px(22).pt(2).pb(18).gap(12);
    if (state === "loading") return body.child(div().text_color(t.dim).child("Loading…"));
    if (state === "newer") {
      return body.child(div().child(`AI Usage writes a newer format (schema ${schema}). Update this mod to read it.`))
        .child(h_flex().child(this.button(t, "ai-usage-guide", "How it works", GUIDE_URL, false)));
    }
    if (state === "invalid") {
      return body.child(div().child(`AI Usage's file couldn't be read. ${reason}`))
        .child(h_flex().child(this.button(t, "ai-usage-guide", "How it works", GUIDE_URL, false)));
    }
    if (state === "away") {
      return body.child(div().text_color(t.muted).child(awayText(this.machine, this.result.why)));
    }
    if (this.machine !== null) {
      return body
        .child(div().child(`AI Usage on ${this.machine} isn't sharing its readings yet.`))
        .child(this.step(t, "1", "Get AI Usage there: the menu bar app 0.6 or later on a Mac, or the Plasma widget 2.2 or later on Linux."))
        .child(this.step(t, "2", "In its settings, turn on Share with other apps."))
        .child(div().text_color(t.dim).child("Its limits show up here right after. No sign-in token leaves that computer."))
        .child(h_flex().gap(8).pt(2).child(this.button(t, "ai-usage-guide", "How it works", GUIDE_URL, true)));
    }
    const mac = this.platform === "macos";
    return body
      .child(div().child("AI Usage isn't sharing its readings yet."))
      .child(this.step(t, "1", mac ? "Get AI Usage 0.6 or later, the macOS menu bar app." : "Get the AI Usage Plasma widget 2.2 or later."))
      .child(this.step(t, "2", mac ? "In AI Usage › Settings, turn on Share with other apps." : "In the widget's settings, turn on Share with other apps."))
      .child(div().text_color(t.dim).child("Your limits show up here right after. No sign-in token leaves AI Usage."))
      .child(h_flex().gap(8).pt(2)
        .child(this.button(t, "ai-usage-download", "Get AI Usage", mac ? DOWNLOAD_URL : LINUX_DOWNLOAD_URL, true))
        .child(this.button(t, "ai-usage-guide", "How it works", GUIDE_URL, false)));
  }

  step(t, number, text) {
    return h_flex().gap(8).items_start()
      .child(div().flex_none().size(18).rounded_full().bg(t.hover).text_size(10.5).text_color(t.muted)
        .flex().items_center().justify_center().child(number))
      .child(div().flex_1().min_w(0).text_color(t.muted).child(text));
  }

  button(t, id, label, url, primary) {
    return div()
      .id(id)
      .px(10)
      .py(5)
      .rounded(7)
      .text_size(12)
      .cursor_pointer()
      .bg(primary ? t.solid : t.hover)
      .text_color(primary ? t.solid_foreground : t.foreground)
      .hover((s) => s.opacity(0.85))
      .on_click(() => open(url))
      .child(label);
  }
}

/** The limit names' column: as wide as the longest name shown, at about 6.7px
 *  a character (a mod can't measure text), so every bar starts at the same
 *  place. */
function labelWidth(providers) {
  const lengths = providers
    .filter((p) => p.status !== "error" && p.status !== "loading")
    .flatMap((p) => picked(p).map((limit) => limit.title.length));
  return Math.min(84, Math.max(36, Math.ceil(Math.max(0, ...lengths) * 6.7) + 2));
}

function parentOf(path) {
  return path.slice(0, path.lastIndexOf("/"));
}

/** The computer the selected space runs on, null for this one. */
function selectedMachine() {
  return spaces().find((s) => s.active)?.machine ?? null;
}

/** A machine's state in `hc machine ls`: connected, needs_login, unreachable…
 *  Null when that can't be told; reading it then says. */
async function machineState(machine) {
  try {
    const result = await hc(["machine", "ls", "--json"]);
    if (result.code !== 0) return null;
    return (JSON.parse(result.stdout).machines ?? []).find((m) => m.name === machine)?.state ?? null;
  } catch {
    return null;
  }
}

/** The file's path on another computer, from its own home folder and system. */
async function locate(machine) {
  const result = await exec("sh", ["-c", LOCATE], { on: machine, timeout: 5000 });
  const file = result.stdout.trim();
  if (result.code !== 0 || !file.startsWith("/")) throw new Error(`No home folder on ${machine}`);
  return file;
}

function openDialog() {
  run("mod.open", { name: "ai-usage" });
}

function open(url) {
  const mac = window()?.platform === "macos";
  exec(mac ? "open" : "xdg-open", [url]).catch(() => null);
}
