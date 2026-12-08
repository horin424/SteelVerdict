/**
 * Offline verification: an English player's battle and chronicle are asked for in English only (8 Dec 2026).
 *
 * Two battles and a chronicle played in English on live had Japanese in them. The judging rules are the
 * client's own text, one for all languages, and hold notes for Japanese reports (「損害報告」, 「自軍の損失：2%」);
 * "Always write your entire response in English." did not stop the AI from copying them. The chronicle had
 * no English line at all, so its title, losses and closing words were Japanese. Now those notes are left
 * out for an English player and both prompts end with ENGLISH_ONLY (utils/prompt.ts). What a Japanese
 * player's AI is told is unchanged.
 *
 * submitBattle and generateWarHistory are driven end to end through firebase-functions-test, with the
 * client's rule lines in a stubbed game_config. Firestore, tickets, limits and the AI are stubs, so this
 * runs with no emulator, no credentials, no network and no AI spend. It checks what the AI is told; only a
 * battle on live shows what it answers.
 *
 * Run: npm run build && npm run verify:english
 */
process.env.GEMINI_API_KEY = "not-used-the-ai-call-is-stubbed";
process.env.CLAUDE_API_KEY = "not-used-the-ai-call-is-stubbed";
process.env.GCLOUD_PROJECT = "demo-steelverdict";

const admin = require("firebase-admin");
const ft = require("firebase-functions-test")();

let fail = 0;
function check(name, actual, expected) {
  if (JSON.stringify(actual) === JSON.stringify(expected)) {
    console.log(`  ok   ${name}`);
  } else {
    fail++;
    console.log(`  FAIL ${name} - expected ${JSON.stringify(expected)}, got ${JSON.stringify(actual)}`);
  }
}

// The client's 制空戦 rule lines as they are on live (8 Dec 2026), and as an English player's AI gets them.
const LANGUAGE = "* Language: write every heading and label in the output language too";
const RULES = [
  "Output (in input language):",
  `${LANGUAGE} (no English headings or labels in a Japanese report).`,
  "* Casualty report: % aircraft lost for both sides (in Japanese: a 「損害報告」 heading, then e.g. 「自軍の損失：2%」" +
    "「敵軍の損失：35%」; never \"Casualty Report\" or \"Loss\").",
  "* [Blank line]",
].join("\n");
const RULES_EN = [
  "Output (in input language):",
  `${LANGUAGE} (no English headings or labels in a Japanese report).`,
  "* Casualty report: % aircraft lost for both sides.",
  "* [Blank line]",
].join("\n");
const JAPANESE = /[\u3000-\u30ff\u4e00-\u9fff\uff00-\uffef]/;
const config = {
  worldviews: { aces_high: { common_judgment: RULES, worldview_description: "WORLD" } },
  scenarios: { aces_001: { commander_definition: "COMMANDER" } },
  mode_addons: { normal: "NORMAL ADDON", epic: "EPIC ADDON" },
  ticket_costs: {}, model_config: {}, dev_uids: [],
};
const db = {
  collection: (name) => ({
    doc: () => ({
      get: async () => ({ exists: name === "system_config", data: () => config }),
      update: async () => {},
    }),
  }),
};
const firestoreStub = () => db;
firestoreStub.FieldValue = { increment: (n) => n };
// A getter-only property on the namespace: plain assignment no-ops.
Object.defineProperty(admin, "firestore", { value: firestoreStub, configurable: true, writable: true });

const users = require("../lib/utils/firestore");
users.ensureUserDoc = async () => {};
users.getUser = async () => ({ uid: "u1", ticketCount: 10, subscriptionTier: "sub3000", isBossEnabled: true });
users.deductTickets = async () => 10;
users.addTickets = async () => 10;
require("../lib/limits/reserveAiCall").reserveAiCall = async () => {};

const ai = require("../lib/utils/ai");
let aiSystem = "";
let aiAnswer = "";
ai.callGemini = async (_key, system) => { aiSystem = system; return aiAnswer; };
ai.callClaude = async (_key, system) => { aiSystem = system; return aiAnswer; };

const { ENGLISH_ONLY, withoutJapaneseNotes } = require("../lib/utils/prompt");
const battle = ft.wrap(require("../lib/battle/submitBattle").submitBattle);
const chronicle = ft.wrap(require("../lib/history/generateWarHistory").generateWarHistory);

const auth = { uid: "u1", token: {} };
const BATTLE = {
  playerStrategy: "Climb high and wait with the sun behind us.", scenarioId: "aces_001", gameMode: "normal",
  raceStats: { durability: 5 }, raceName: "Wings of Dawn", worldviewKey: "aces_high",
};
const CHRONICLE = {
  battleTitle: "First Sortie", playerStrategy: "Climb high.", raceStats: { durability: 5 }, raceName: "Wings of Dawn",
  opponentName: "Rogue Squadron", outcome: "win", scenarioId: "aces_001", worldviewKey: "aces_high",
};
const JA_BATTLE = "\n\n必ず日本語で回答してください。結果マーカー [[RESULT:...]] はそのまま英語形式で出力してください。";
const JA_CHRONICLE = "\n必ず日本語で執筆してください。";

(async () => {
  console.log("\nEnglish players: the AI is told to write everything in English\n");

  check("the line covers titles, headings, labels and the closing line",
    ["title", "heading", "label", "closing line"].filter((w) => !ENGLISH_ONLY.includes(w)), []);
  check("the line says the rules' Japanese examples are for Japanese reports only",
    ENGLISH_ONLY.includes("Any Japanese heading or example in the rules above is for Japanese reports only"), true);
  check("the line itself has no Japanese in it", JAPANESE.test(ENGLISH_ONLY), false);

  aiAnswer = "Dawn broke over the clouds. They came.\n[[RESULT:VICTORY]]";
  for (const [label, locale] of [["en", "en"], ["no language sent", undefined]]) {
    await battle({ auth, data: { ...BATTLE, locale } });
    check(`battle, ${label}: the rules without the Japanese note, the English line last, no Japanese anywhere`,
      [aiSystem.startsWith(RULES_EN), aiSystem.endsWith(`\n\n${ENGLISH_ONLY}`), JAPANESE.test(aiSystem)], [true, true, false]);
  }
  aiAnswer = "The morning mist clung to the valley.";
  for (const [label, locale] of [["en", "en"], ["no language sent", undefined]]) {
    await chronicle({ auth, data: { ...CHRONICLE, locale } });
    check(`chronicle, ${label}: the rules without the Japanese note, the English line last, no Japanese anywhere`,
      [aiSystem.startsWith(RULES_EN), aiSystem.endsWith(`\n${ENGLISH_ONLY}`), JAPANESE.test(aiSystem)], [true, true, false]);
  }

  check("最後の日's note goes too", withoutJapaneseNotes(`${LANGUAGE} (no English headings or labels in a Japanese report: ` +
    "e.g. 「生存日数：7日」, never \"Survival Record\", \"Days Survived\" or \"Final Reflection\").\n* Next"), `${LANGUAGE}.\n* Next`);
  for (const [label, rules] of [
    ["a note about Japanese reports without Japanese text", `${LANGUAGE} (no English headings in a Japanese report).`],
    ["Japanese text in brackets that is part of the rules", "Strength (筋力) beats Speed (移動速度、回避)."],
    ["rules written in Japanese", "判定は厳格に行うこと（例：「損害報告」）。"],
    ["other brackets", "Plans fail if a stat is low (e.g., poor Acceleration)."],
  ]) {
    check(`the rules are unchanged: ${label}`, withoutJapaneseNotes(rules), rules);
  }

  console.log("\nJapanese players: as before\n");

  aiAnswer = "黎明の空に、編隊が展開する。敵は退いた。\n[[RESULT:VICTORY]]";
  let r = await battle({ auth, data: { ...BATTLE, locale: "ja" } });
  check("battle, ja: the client's rules word for word, the Japanese line last, no English line",
    [aiSystem.startsWith(RULES), aiSystem.endsWith(JA_BATTLE), aiSystem.includes(ENGLISH_ONLY)], [true, true, false]);
  check("battle, ja: the report and its summary", [r.reportText, r.shortSummary],
    ["黎明の空に、編隊が展開する。敵は退いた。", "黎明の空に、編隊が展開する"]);
  aiAnswer = "戦史記録「初出撃」\n\n黎明時刻、編隊は高度を取った。";
  r = await chronicle({ auth, data: { ...CHRONICLE, locale: "ja" } });
  check("chronicle, ja: the client's rules word for word, the Japanese line last, no English line",
    [aiSystem.startsWith(RULES), aiSystem.endsWith(JA_CHRONICLE), aiSystem.includes(ENGLISH_ONLY)], [true, true, false]);
  check("chronicle, ja: its title stays", r.chronicleText, aiAnswer);

  console.log("\nThe title above an English report\n");

  aiAnswer = "Battle Report\n\nHigh above the shattered cloud deck, the patrol climbs. They wait.\n\nThe trap springs.\n\n[[RESULT:VICTORY]]";
  r = await battle({ auth, data: { ...BATTLE, locale: "en" } });
  check("the player gets the report without \"Battle Report\", and a summary that starts with the story",
    [r.outcome, r.reportText, r.shortSummary],
    ["win", "High above the shattered cloud deck, the patrol climbs. They wait.\n\nThe trap springs.",
      "High above the shattered cloud deck, the patrol climbs"]);
  aiAnswer = "Battle Report\n\n[[RESULT:DEFEAT]]";
  r = await battle({ auth, data: { ...BATTLE, locale: "en" } });
  check("a report that is nothing but a title is not emptied", [r.outcome, r.reportText, r.shortSummary],
    ["loss", "Battle Report", "Battle Report"]);

  ft.cleanup();
  console.log(fail ? `\n${fail} check(s) FAILED\n` : "\nall checks passed\n");
  process.exit(fail ? 1 : 0);
})().catch((e) => {
  console.error(e);
  process.exit(1);
});
