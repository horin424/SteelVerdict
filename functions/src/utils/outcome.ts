export type Outcome = "win" | "loss" | "draw" | "survival";

export interface ParsedOutcome {
  outcome: Outcome;
  /** Present when outcome === "survival". */
  survivalDays?: number;
}

/**
 * Parses the battle outcome out of an AI-written report.
 *
 * Preferred format (instructed in prompt.ts):
 *   [[RESULT:VICTORY]] | [[RESULT:DEFEAT]] | [[RESULT:DRAW]]
 *   [[RESULT:SURVIVAL|days=17]]
 *
 * Legacy: trailing VICTORY / DEFEAT / STALEMATE (EN) or 勝利 / 敗北 / 引き分け (JA).
 *
 * IMPORTANT: an unparseable response is NOT a draw. Callers must treat
 * `null` as a parsing error (refund + retry), never silently store a draw.
 */

const RESULT_MARKER =
  /\[\[\s*RESULT\s*:\s*(VICTORY|DEFEAT|DRAW|STALEMATE|SURVIVAL|WIN|LOSS)(?:\s*[|,]\s*days\s*=\s*(\d+))?\s*\]\]/i;

// Standalone keywords, used for legacy trailing-line detection.
const STANDALONE: Array<[RegExp, Outcome]> = [
  [/^(VICTORY|WIN|WON|TRIUMPH)$/i, "win"],
  [/^(DEFEAT|DEFEATED|LOSS|LOST)$/i, "loss"],
  [/^(STALEMATE|DRAW|TIE|INCONCLUSIVE)$/i, "draw"],
  [/^(勝利|勝ち|大勝)$/u, "win"],
  [/^(敗北|敗戦|負け|惨敗)$/u, "loss"],
  [/^(引き分け|引分|痛み分け|膠着)$/u, "draw"],
];

// In-text keywords — last match wins. Used only as legacy fallback.
const IN_TEXT: Array<[RegExp, Outcome]> = [
  [/\b(VICTORY|VICTORIOUS|TRIUMPHED)\b/gi, "win"],
  [/\b(DEFEAT|DEFEATED|ROUTED|ANNIHILATED)\b/gi, "loss"],
  [/\b(STALEMATE|INCONCLUSIVE)\b/gi, "draw"],
  [/(勝利|大勝)/gu, "win"],
  [/(敗北|敗戦|惨敗)/gu, "loss"],
  [/(引き分け|引分|痛み分け|膠着)/gu, "draw"],
];

/** Strips markdown emphasis, list bullets and trailing punctuation from a line. */
function bareLine(line: string): string {
  return line
    .replace(/[*_#>`\-\s]/gu, "")
    .replace(/[.!?:。！？：]+$/u, "")
    .trim();
}

/**
 * Returns the parsed outcome, or null if nothing reliable was found.
 * Does NOT default to draw.
 */
export function parseOutcome(text: string): ParsedOutcome | null {
  if (!text || !text.trim()) return null;

  // Rule 0 — structured marker (highest confidence). Prefer the last marker.
  let markerMatch: RegExpExecArray | null = null;
  RESULT_MARKER.lastIndex = 0;
  let m: RegExpExecArray | null;
  const markerRe = new RegExp(RESULT_MARKER.source, "gi");
  while ((m = markerRe.exec(text)) !== null) {
    markerMatch = m;
  }
  if (markerMatch) {
    const token = markerMatch[1].toUpperCase();
    if (token === "SURVIVAL") {
      const days = markerMatch[2] ? parseInt(markerMatch[2], 10) : undefined;
      return { outcome: "survival", survivalDays: Number.isFinite(days) ? days : undefined };
    }
    if (token === "VICTORY" || token === "WIN") return { outcome: "win" };
    if (token === "DEFEAT" || token === "LOSS") return { outcome: "loss" };
    if (token === "DRAW" || token === "STALEMATE") return { outcome: "draw" };
  }

  // Rule 1 — a trailing line that is nothing but the verdict.
  const lines = text
    .split(/\r?\n/)
    .map((l) => l.trim())
    .filter((l) => l.length > 0);

  for (const line of lines.slice(-4).reverse()) {
    // Skip the structured marker line itself if still present.
    if (RESULT_MARKER.test(line)) continue;
    const bare = bareLine(line);
    if (!bare) continue;
    for (const [re, outcome] of STANDALONE) {
      if (re.test(bare)) return { outcome };
    }
  }

  // Rule 2 — last keyword anywhere in the text (legacy only).
  let bestIndex = -1;
  let bestOutcome: Outcome | null = null;
  for (const [re, outcome] of IN_TEXT) {
    re.lastIndex = 0;
    let match: RegExpExecArray | null;
    while ((match = re.exec(text)) !== null) {
      if (match.index >= bestIndex) {
        bestIndex = match.index;
        bestOutcome = outcome;
      }
      if (match.index === re.lastIndex) re.lastIndex++;
    }
  }

  if (bestOutcome !== null) return { outcome: bestOutcome };

  // Rule 3 — unparseable. Caller must error, not invent a draw.
  return null;
}

/**
 * Tabletop's marker (prompt.ts OUTPUT_CONTRACT_TABLETOP): [[RESULT:WINRATE|rate=70]].
 * Not a RESULT_MARKER: "WIN" there must be followed by "]]".
 */
const WIN_RATE_MARKER =
  /\[\[\s*RESULT\s*:\s*WIN[ _-]?RATE\s*[|,]\s*rate\s*=\s*([0-9０-９]{1,3}(?:[.．][0-9０-９]+)?)\s*[%％]?\s*\]\]/gi;

// The win rate written out, for an answer without the marker: 「勝率：70%」, "Win rate: 70%".
const WIN_RATE_TEXT =
  /(?:勝率|win\s*rate|chance\s+of\s+(?:victory|winning))[^0-9０-９\n]{0,12}([0-9０-９]{1,3}(?:[.．][0-9０-９]+)?)\s*[%％]/gi;

/** The value of the last match of `re` in `text` as a whole percent, or null if none or not 0–100. */
function lastPercent(re: RegExp, text: string): number | null {
  let raw: string | null = null;
  re.lastIndex = 0;
  let m: RegExpExecArray | null;
  while ((m = re.exec(text)) !== null) raw = m[1];
  if (raw === null) return null;
  // Full-width digits and point, as a Japanese answer may write them.
  const ascii = raw.replace(/[０-９．]/g, (c) => (c === "．" ? "." : String(c.charCodeAt(0) - 0xff10)));
  const n = Number(ascii);
  return Number.isFinite(n) && n >= 0 && n <= 100 ? Math.round(n) : null;
}

/**
 * Tabletop's estimated win rate as a whole percent (0–100), or null when the answer gives none:
 * the last marker, else the last "勝率 … N%" / "win rate … N%" in the text. Null is a parsing
 * error for the caller (refund + retry), like parseOutcome's.
 */
export function parseWinRate(text: string): number | null {
  if (!text) return null;
  return lastPercent(WIN_RATE_MARKER, text) ?? lastPercent(WIN_RATE_TEXT, text);
}

/** Remove structured result markers from player-facing report text. */
export function stripResultMarkers(text: string): string {
  return text
    .replace(new RegExp(RESULT_MARKER.source, "gi"), "")
    .replace(WIN_RATE_MARKER, "")
    .replace(/\n{3,}/g, "\n\n")
    .trim();
}
