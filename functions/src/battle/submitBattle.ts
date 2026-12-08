import * as admin from "firebase-admin";
import { onCall, HttpsError } from "firebase-functions/v2/https";
import {
  GEMINI_API_KEY,
  CLAUDE_API_KEY,
  TICKET_COSTS,
} from "../utils/config";
import { aiKey } from "../ai/apiKey";
import { configuredModel } from "../ai/models";
import { callGemini, callClaude } from "../utils/ai";
import {
  assemblePrompt,
  formatBattleUserMessage,
  fetchRemoteConfigData,
  withoutJapaneseNotes,
  ENGLISH_ONLY,
} from "../utils/prompt";
import { deductTickets, addTickets, getUser, ensureUserDoc } from "../utils/firestore";
import { ParsedOutcome, parseOutcome, parseWinRate, stripResultMarkers } from "../utils/outcome";
import { containsInappropriateContent } from "../utils/contentFilter";
import { checkRaceStats } from "../utils/race";
import { readAiLimits } from "../limits/aiLimits";
import { reserveAiCall } from "../limits/reserveAiCall";

interface BattleRequest {
  playerStrategy: string;
  raceStats: Record<string, number>;
  scenarioId: string;
  gameMode: string;
  modelChoice: "gemini" | "claude";
  raceName?: string;
  worldviewKey?: string;
  locale?: string;
}

function maxTokensForMode(gameMode: string): number {
  switch (gameMode) {
  case "practice":
    return 1024;
  case "tabletop":
    return 1024;
  case "pvp":
    return 1024;
  case "epic":
    return 16384;
  case "normal":
  case "boss":
  case "history_puzzle":
  default:
    return 8192;
  }
}

/**
 * submitBattle — the core AI battle judging function.
 *
 * Prompt construction order (spec-compliant):
 *   [System prompt]
 *   1. common_judgment
 *   2. worldview_description
 *   3. mode_addons
 *   4. commander_definition
 *   + output contract (anti-leak + [[RESULT:...]] marker)
 *   [User message]
 *   5. player_stats
 *   6. player_strategy
 */
export const submitBattle = onCall(
  { secrets: [GEMINI_API_KEY, CLAUDE_API_KEY], timeoutSeconds: 120 },
  async (request) => {
    if (!request.auth) {
      throw new HttpsError("unauthenticated", "Authentication required.");
    }
    const uid = request.auth.uid;
    const data = request.data as BattleRequest;

    if (!data.playerStrategy || data.playerStrategy.trim().length === 0) {
      throw new HttpsError("invalid-argument", "Strategy is required.");
    }
    const strategyLen = data.playerStrategy.trim().length;
    if (strategyLen < 5) {
      throw new HttpsError("invalid-argument", "Strategy is too short.");
    }
    if (strategyLen > 2000) {
      throw new HttpsError("invalid-argument", "Strategy exceeds 2000 characters.");
    }
    if (!data.scenarioId || !data.gameMode) {
      throw new HttpsError("invalid-argument", "scenarioId and gameMode are required.");
    }

    if (containsInappropriateContent(data.playerStrategy)) {
      throw new HttpsError("invalid-argument", "CONTENT_FILTER_BLOCKED");
    }
    if (data.raceName && containsInappropriateContent(data.raceName)) {
      throw new HttpsError("invalid-argument", "CONTENT_FILTER_BLOCKED");
    }

    // Race stats: 30-point budget, 0–10 per stat (the same check as PvP).
    if (data.raceStats) {
      checkRaceStats(data.raceStats);
    }

    await ensureUserDoc(uid);
    const gameMode = data.gameMode;

    // Epic and Boss are perks. The app hides them from players without the
    // perk, but only this check enforces it, and a subscription that ends must
    // take Epic away (B31). Same rules as the app (game_mode_providers.dart):
    // Epic needs any paid tier (Commander, ¥500, or higher); Boss needs
    // isBossEnabled. Checked before any ticket is charged.
    if (gameMode === "epic" || gameMode === "boss") {
      const user = await getUser(uid);
      const allowed = gameMode === "epic"
        ? (user.subscriptionTier ?? "free") !== "free"
        : user.isBossEnabled === true;
      if (!allowed) {
        throw new HttpsError("permission-denied", "MODE_LOCKED");
      }
    }
    // Flash-Lite only for short practice/tabletop. history_puzzle needs a real report.
    const useLiteModel = gameMode === "practice" || gameMode === "tabletop";
    const isFreeMode = useLiteModel || gameMode === "history_puzzle";
    const modelChoice = useLiteModel ? "gemini" : (data.modelChoice ?? "gemini");

    const rcData = await fetchRemoteConfigData();
    const rcCosts = rcData.ticket_costs ?? {};
    // Prefer mode-specific cost (boss/epic/normal/pvp), then model keys, then defaults.
    const cost = isFreeMode
      ? (rcCosts["practice"] ?? TICKET_COSTS.practice)
      : modelChoice === "claude"
        ? (rcCosts["claude"] ?? TICKET_COSTS.claude)
        : (rcCosts[gameMode] ??
           rcCosts["gemini"] ??
           (TICKET_COSTS as Record<string, number>)[gameMode] ??
           TICKET_COSTS.gemini);

    const devUids: string[] = (rcData as { dev_uids?: string[] }).dev_uids ?? [];
    const isDevUser = devUids.includes(uid);
    if (cost > 0 && !isDevUser) {
      await deductTickets(uid, cost);
    }

    const worldviewKey = data.worldviewKey ?? "1830_fantasy";
    const basePrompt = await assemblePrompt(worldviewKey, data.scenarioId, gameMode);
    // Pin the output language at both ends.
    //
    // Only the Japanese branch existed. English players got no language
    // instruction at all, and the assembled prompt is largely worldview text
    // written by the client - which is Japanese even in the English fields.
    // With nothing telling it otherwise the model follows the language of its
    // own system prompt, so an English player got English on one battle and
    // Japanese on the next. Observed on device: an English normal battle came
    // back in English, and the epic chronicle right after it came back in
    // Japanese.
    //
    // This does not make the prompt English. It stops the language of the
    // report from depending on it.
    const systemPrompt = data.locale === "ja"
      ? `${basePrompt}\n\n必ず日本語で回答してください。結果マーカー [[RESULT:...]] はそのまま英語形式で出力してください。`
      : `${withoutJapaneseNotes(basePrompt)}\n\n${ENGLISH_ONLY}`;
    const userMessage = formatBattleUserMessage(
      data.playerStrategy,
      data.raceStats,
      data.raceName,
    );

    // The daily AI limits (src/limits): this battle is counted now, just before
    // the AI. A battle that charges no ticket also counts against the free limit.
    // A refusal gives back the tickets taken above.
    try {
      await reserveAiCall(uid, { free: !(cost > 0), dev: isDevUser }, readAiLimits(rcData.ai_daily_limits));
    } catch (err) {
      await refundTickets(uid, cost, isDevUser);
      if (err instanceof HttpsError) throw err;
      console.error("AI limit check failed:", err);
      throw new HttpsError("internal", "AI service error. Please try again.");
    }

    let reportText: string;
    try {
      const maxTokens = maxTokensForMode(gameMode);
      // The key: the newest one saved in the PC admin (src/ai/apiKey.ts). The
      // model: the admin's choice in model_config, else the default (src/ai/models.ts).
      if (modelChoice === "claude") {
        reportText = await callClaude(
          await aiKey("claude"),
          systemPrompt,
          userMessage,
          configuredModel(rcData.model_config, "claude"),
          maxTokens,
        );
      } else {
        reportText = await callGemini(
          await aiKey("gemini"),
          systemPrompt,
          userMessage,
          configuredModel(rcData.model_config, useLiteModel ? "gemini_flash_lite" : "gemini_flash"),
          maxTokens,
        );
      }
    } catch (err) {
      console.error("AI call failed:", err);
      await refundTickets(uid, cost, isDevUser);
      throw new HttpsError("internal", "AI service error. Please try again.");
    }

    if (!reportText || !reportText.trim()) {
      console.error("AI returned empty report", { worldviewKey, gameMode, uid });
      await refundTickets(uid, cost, isDevUser);
      throw new HttpsError("internal", "AI returned an empty report. Please try again.");
    }

    // Tabletop gives an estimated win rate, not a winner. Its outcome stays "draw" so app
    // builds from before winRate (1.0.0+5) keep working; newer ones show winRate instead.
    const isTabletop = gameMode === "tabletop";
    const winRate = isTabletop ? parseWinRate(reportText) : null;
    const parsed: ParsedOutcome | null = isTabletop
      ? (winRate === null ? null : { outcome: "draw" })
      : parseOutcome(reportText);
    if (!parsed) {
      console.error(`Failed to parse the ${isTabletop ? "win rate" : "battle outcome"}. Raw (truncated):`,
        reportText.substring(0, 500));
      await refundTickets(uid, cost, isDevUser);
      throw new HttpsError(
        "internal",
        "OUTCOME_PARSE_FAILED: Could not determine battle result. Please try again.",
      );
    }

    // Strip structured markers from all player-facing text. Tabletop shows only its win
    // rate, in a line written here: the AI may tell a story around the number, and the
    // old 80-character cut stopped that story mid-sentence (3 Dec 2026).
    const displayReport = winRate !== null
      ? winRateLine(winRate, data.locale)
      : dropReportTitle(stripResultMarkers(reportText));

    if (!displayReport) {
      console.error("Report empty after stripping markers");
      await refundTickets(uid, cost, isDevUser);
      throw new HttpsError("internal", "AI returned an empty report. Please try again.");
    }

    const shortSummary = winRate !== null ? displayReport : extractShortSummary(displayReport);

    // Awaited: Cloud Functions may freeze work still running after the
    // response is sent, which is how wins went uncounted. Both helpers catch
    // their own errors, so a failed write never fails the battle.
    await Promise.all([updateLastLogin(uid), updateWinLoss(uid, parsed.outcome)]);

    return {
      reportText: displayReport,
      outcome: parsed.outcome,
      shortSummary,
      ticketsConsumed: cost,
      worldviewKey,
      ...(parsed.survivalDays !== undefined
        ? { survivalDays: parsed.survivalDays }
        : {}),
      ...(winRate !== null ? { winRate } : {}),
    };
  },
);

/** Tabletop's answer as the player sees it: the estimated win rate, in the player's language. */
export function winRateLine(rate: number, locale?: string): string {
  return locale === "ja" ? `推定勝率：${rate}%` : `Estimated win rate: ${rate}%`;
}

async function refundTickets(uid: string, cost: number, isDevUser: boolean) {
  if (cost > 0 && !isDevUser) {
    try {
      await addTickets(uid, cost);
      console.log(`Refunded ${cost} ticket(s) to ${uid}.`);
    } catch (refundErr) {
      console.error("Ticket refund failed:", refundErr);
    }
  }
}

/**
 * The title the AI put above its report, and the text below it. Null when the report starts with
 * the story.
 *
 * Most reports start with one, without any marks: "Battle Report", 「戦闘報告」, or the heading of the
 * first part ("Deployment and Opening Maneuvers", 「生存日誌：」; all on live, Dec 2026). A title is a short
 * first line that is not a sentence, with more text after it. It is marked as a heading (#, or all
 * bold), stands alone (a blank line below it) or stands right above the text. The last needs a line
 * that is much longer: in wrapped text all lines are about as long, and the first one just breaks off.
 */
export function splitTitle(report: string): { title: string; rest: string } | null {
  const m = /^\s*(\S[^\n]*)\n([\s\S]*)$/.exec(report);
  if (!m) return null;
  const line = m[1].trim();
  const rest = m[2];
  const isMarked = /^#{1,6}\s/.test(line) || /^\*\*[^*]+\*\*$/.test(line);
  const isAlone = /^[ \t\u3000\r]*\n/.test(rest);
  const isAboveText = /^[\s\p{P}\p{S}]*[\p{Lu}\p{Lo}\p{N}]/u.test(rest) &&
    rest.split("\n").some((l) => l.length > 2 * line.length);
  const isHeading = isMarked || isAlone || isAboveText;
  const title = line.replace(/^#+\s+|\s+#+$|[*_`]/g, "").trim();
  const isSentence = /[.!?…,;。！？][)\]"'”’」』）]*$|[、。]/.test(title);
  if (!rest.trim() || !isHeading || isSentence || title.length > 80 || !/[\p{L}\p{N}]/u.test(title)) {
    return null;
  }
  return { title, rest: rest.replace(/^(?:[ \t\u3000]*\r?\n)+/, "") };
}

/** Words that only say it is a report: "Air Battle Simulation Report", 「戦闘報告」. Not 「損害報告」 (the losses). */
const REPORT_WORDS = "(?:(?:[\\w'’-]+\\s+){0,5}(?:report|narrative)|" +
  "(?:公式|最終|戦闘|戦況|作戦|航空|空中|制空|海上|攻城|防衛|空戦|海戦|会戦|戦|結果|経過|詳細|シミュレーション|[\\s・])*" +
  "(?:報告書?|レポート|詳報))";
const ONLY_REPORT_WORDS = new RegExp(`^[\\s\\p{P}\\p{S}]*${REPORT_WORDS}[\\s\\p{P}\\p{S}]*$`, "iu");
const REPORT_WORDS_FIRST = new RegExp(`^(\\s*(?:#{1,6}\\s+|\\*\\*)?)${REPORT_WORDS}\\s*[:：–—-]\\s*(?=[^\\s*])`, "i");

/**
 * Without a title that only says it is a report: the app shows its own heading ("Battle Report",
 * 「戦闘レポート」) above the text, so the words stood there twice. "Battle Narrative" (a part's name in
 * the client's rules) goes too. A title that says more stays: "The Siege of Aldric", and "The Western
 * Road" of "Battle Report: The Western Road".
 */
export function dropReportTitle(report: string): string {
  const top = splitTitle(report);
  if (!top) return report;
  return ONLY_REPORT_WORDS.test(top.title) ? top.rest : report.replace(REPORT_WORDS_FIRST, "$1");
}

export function extractShortSummary(report: string): string {
  // The summary is the story's first sentence, so titles above it are skipped:
  // the card read "Battle Report High above the shattered cloud deck..." (8 Dec 2026).
  let story = report;
  for (let top = splitTitle(story); top; top = splitTitle(story)) story = top.rest;
  // The report is markdown, but the result card shows the summary as plain
  // text: it read "# BATTLE REPORT ## ..." with literal ** (B22). So heading
  // lines and rules are skipped, list marks and emphasis marks removed, and
  // line breaks joined.
  const text = story
    .split("\n")
    .filter((line) => !/^\s*(#{1,6}\s|([-*_])\2{2,}\s*$)/.test(line))
    .map((line) => line.replace(/^\s*[-*]\s+/, ""))
    .join(" ")
    .replace(/\*+|`/g, "")
    .replace(/\s+/g, " ")
    .trim();
  // First sentence, trimmed to 120 characters on a word boundary.
  //
  // This used to cut at exactly 120 characters, which lands mid-word: the
  // result banner read "...but high Life (8) and Streng". Back up to the last
  // space so the summary ends on a whole word. A string with no space in the
  // first 120 characters is a script that does not use them (Japanese), where
  // cutting at the character boundary is already correct. A comma before the
  // cut goes too: the card ended "freezing air,…" (8 Dec 2026).
  const firstSentence = text.split(/[.!？。]/)[0].trim();
  if (firstSentence.length <= 120) return firstSentence;
  const clipped = firstSentence.substring(0, 120);
  const lastSpace = clipped.lastIndexOf(" ");
  return (lastSpace > 60 ? clipped.substring(0, lastSpace) : clipped).replace(/[\s,;:、：–—-]+$/, "") + "…";
}

async function updateLastLogin(uid: string) {
  try {
    await admin.firestore()
      .collection("users")
      .doc(uid)
      .update({ lastLoginAt: Date.now() });
  } catch {
    // Non-critical
  }
}

async function updateWinLoss(uid: string, outcome: string) {
  try {
    const ref = admin.firestore().collection("users").doc(uid);
    if (outcome === "win") {
      await ref.update({ totalWins: admin.firestore.FieldValue.increment(1) });
    } else if (outcome === "loss") {
      await ref.update({ totalLosses: admin.firestore.FieldValue.increment(1) });
    }
  } catch (err) {
    console.warn("updateWinLoss failed:", err);
  }
}
