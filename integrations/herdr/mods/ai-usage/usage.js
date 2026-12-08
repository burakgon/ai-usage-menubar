// Reads the file AI Usage (a macOS menu bar app) writes when its
// "Share with other apps" setting is on, and turns it into text for the views.
// The format is documented at
// https://github.com/burakgon/ai-usage-menubar/blob/main/docs/sharing.md

export const SCHEMA = 1;
export const DOWNLOAD_URL = "https://github.com/burakgon/ai-usage-menubar/releases/latest";
export const LINUX_DOWNLOAD_URL = "https://github.com/burakgon/ai-usage-kde-widget/releases/latest";
export const GUIDE_URL = "https://github.com/burakgon/ai-usage-menubar/blob/main/docs/sharing.md";

// Where each app keeps the file, under the home folder: the menu bar app on
// macOS, the Plasma widget on Linux.
const MAC_FILE = "Library/Application Support/AI Usage/Shared/usage.json";
const LINUX_FILE = ".local/state/ai-usage/usage.json";

export function localFile(home, platform) {
  return `${home}/${platform === "macos" ? MAC_FILE : LINUX_FILE}`;
}

/** Run with `sh` on another computer: prints its file's path, the one that
 *  exists or else the one its system would use. */
export const LOCATE = `for f in "$HOME/${MAC_FILE}" "$HOME/${LINUX_FILE}"; do
  [ -f "$f" ] && { printf '%s' "$f"; exit 0; }
done
[ "$(uname -s)" = Darwin ] && printf '%s' "$HOME/${MAC_FILE}" || printf '%s' "$HOME/${LINUX_FILE}"`;

/** The app to get on a computer, by its system. */
export function appName(platform) {
  return platform === "macos" ? "AI Usage 0.6 or later" : "the AI Usage Plasma widget 2.2 or later";
}

/** Why another computer can't be read: its state in `hc machine ls`. */
export function awayText(machine, why) {
  if (why === "needs_login") return `${machine} needs a login: run hc machine login ${machine}.`;
  return `Can't reach ${machine} right now.`;
}

/** { state: "missing" | "invalid" | "newer" | "ok", doc?, reason?, schema? } */
export function parse(text) {
  if (text == null) return { state: "missing" };
  let doc;
  try {
    doc = JSON.parse(text);
  } catch {
    return { state: "invalid", reason: "The file isn't valid JSON." };
  }
  if (!doc || typeof doc !== "object") return { state: "invalid", reason: "The file holds no reading." };
  if (typeof doc.schema === "number" && doc.schema > SCHEMA) return { state: "newer", schema: doc.schema };
  if (doc.schema !== SCHEMA) return { state: "invalid", reason: `Unknown format (schema ${doc.schema}).` };
  if (!Array.isArray(doc.providers)) return { state: "invalid", reason: "The file lists no providers." };
  return { state: "ok", doc };
}

/** AI Usage rewrites the file after every refresh. Much older than two
 *  refresh intervals means it stopped: it quit, or the Mac slept. */
export function isStale(doc, now) {
  const age = now - Date.parse(doc.generatedAt);
  const interval = (Number(doc.refreshIntervalSeconds) || 300) * 1000;
  return !(age > -60_000 && age < 2 * interval + 60_000);
}

/** `1d 4h`, `4h 12m` or `12m`, as AI Usage writes them; null once passed. */
export function countdown(iso, now) {
  if (!iso) return null;
  const remaining = Math.floor((Date.parse(iso) - now) / 1000);
  if (!(remaining > 0)) return null;
  const days = Math.floor(remaining / 86_400);
  const hours = Math.floor((remaining % 86_400) / 3_600);
  const minutes = Math.max(1, Math.floor((remaining % 3_600) / 60));
  if (days > 0) return hours > 0 ? `${days}d ${hours}h` : `${days}d`;
  if (hours > 0) return `${hours}h ${minutes}m`;
  return `${minutes}m`;
}

export function ago(iso, now) {
  const seconds = Math.floor((now - Date.parse(iso)) / 1000);
  if (!(seconds >= 60)) return "just now";
  if (seconds < 3_600) return `${Math.floor(seconds / 60)}m ago`;
  if (seconds < 86_400) return `${Math.floor(seconds / 3_600)}h ago`;
  return `${Math.floor(seconds / 86_400)}d ago`;
}

/** The bar's color: the theme's accent while there's room, amber and red as
 *  it runs low, at AI Usage's own thresholds. */
export function fill(t, usedPercent) {
  if (usedPercent >= 85) return t.blocked;
  if (usedPercent >= 60) return t.working;
  return t.accent;
}

/** The percent AI Usage shows, "left" or "used", for the bar and its label. */
export function shown(limit, mode) {
  const value = mode === "used" ? limit.usedPercent : limit.leftPercent;
  return { fill: Math.min(Math.max(value, 0), 100), text: `${Math.round(value)}%` };
}

/** Running low: the percent takes the bar's amber or red too, as AI Usage
 *  colors it, since a nearly empty bar has little to paint. */
export function low(usedPercent) {
  return usedPercent >= 60;
}

export function modeWord(mode) {
  return mode === "used" ? "used" : "left";
}

/** Session and week first, in that order, then the rest. */
export function ordered(provider) {
  const limits = provider.limits ?? [];
  const first = ["session", "weekly"].map((id) => limits.find((l) => l.id === id)).filter(Boolean);
  return [...first, ...limits.filter((l) => !first.includes(l))];
}

/** The limits a tool shows in the sidebar: its first two (session and week,
 *  where it has them), then any other the person put in AI Usage's menu bar. */
export function picked(provider) {
  const limits = ordered(provider);
  const chosen = new Set(limits.slice(0, 2));
  for (const limit of limits) if (limit.inMenuBar) chosen.add(limit);
  return limits.filter((limit) => chosen.has(limit)).slice(0, 3);
}

/** The tightest of these limits, the one nearest to running out. */
export function tightest(limits) {
  return limits.reduce((a, b) => (a && a.leftPercent <= b.leftPercent ? a : b), null);
}

/** The hover text: every limit with its reset, or what went wrong. */
export function details(provider, mode, now) {
  if (provider.status === "error") return provider.error?.message ?? "Couldn't read this tool's usage.";
  if (provider.status === "loading") return "Checking…";
  const lines = ordered(provider).map((limit) => {
    const reset = countdown(limit.resetsAt, now);
    return `${limit.title}: ${shown(limit, mode).text} ${modeWord(mode)}${reset ? `, resets in ${reset}` : ""}`;
  });
  if (provider.status === "stale") lines.push(provider.error?.message ? `Last reading. ${provider.error.message}` : "Last reading.");
  return lines.join("\n") || provider.name;
}

/** One quiet line under a tool's limits: spend, credits, banked resets. */
export function extras(provider, now) {
  const parts = [];
  const extra = provider.extraUsage;
  if (extra) {
    parts.push(extra.limit == null
      ? `Extra usage ${money(extra.used, extra.currency)}`
      : `Extra usage ${money(extra.used, extra.currency)} of ${money(extra.limit, extra.currency)}`);
  }
  const credits = provider.creditBalance;
  if (credits) parts.push(`${credits.remaining.toLocaleString("en-US")} credits (${money(credits.usdValue, "USD")})`);
  const resets = provider.resets;
  if (resets && resets.available > 0) {
    const next = (resets.expiresAt ?? []).map((iso) => countdown(iso, now)).find(Boolean);
    const count = `${resets.available} ${resets.available === 1 ? "reset" : "resets"}`;
    parts.push(next ? `${count}, next expires in ${next}` : count);
  }
  return parts.join("  ·  ");
}

function money(amount, currency) {
  const symbols = { USD: "$", EUR: "€", GBP: "£", JPY: "¥" };
  const number = Number(amount).toFixed(currency === "JPY" ? 0 : 2);
  return symbols[currency] ? `${symbols[currency]}${number}` : `${number} ${currency}`;
}

/** A few words for a tool with no reading to show. */
export function problem(provider) {
  if (provider.status === "loading") return "Checking…";
  switch (provider.error?.kind) {
    case "authentication": return "Sign in again";
    case "rateLimited": return "Rate limited";
    default: return "Couldn't check";
  }
}

// Herdr's own program icons, as its Agents list shows them. `true`: a
// one-color glyph to tint.
const ICONS = {
  claude: ["icons/claude.svg", false],
  codex: ["icons/codex.svg", false],
  cursor: ["icons/cursor.svg", true],
  copilot: ["icons/copilot.svg", true],
  antigravity: ["icons/antigravity.svg", false],
  grok: ["icons/grok.svg", true],
  kiro: ["icons/kiro.svg", false],
};

export function iconFor(id) {
  return ICONS[id] ?? null;
}

// Shorter names for the sidebar's tight row, as Herdr's Agents list names
// these tools. Others, such as Command Code, keep their whole name.
const SHORT_NAMES = { claude: "Claude", copilot: "Copilot" };

export function shortName(provider) {
  return SHORT_NAMES[provider.id] ?? provider.name;
}
