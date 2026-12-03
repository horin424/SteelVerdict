/**
 * Offline verification: テーブルトップ (tabletop) returns a clean estimated win rate (3 Dec 2026).
 *
 * The client saw テーブルトップ always end in 引き分け, with the text cut mid-sentence. Tabletop
 * only estimates a win rate, so the old prompt made the AI end with [[RESULT:DRAW]], and the
 * server cut the answer at 80 characters; the client's own tabletop addon asks for a dramatic
 * story, so the AI told one and the cut stopped it. Now the AI ends with
 * [[RESULT:WINRATE|rate=N]], the server returns winRate (0-100) and shows only the line
 * 「推定勝率：N%」 / "Estimated win rate: N%". The outcome stays "draw" for app builds
 * from before winRate.
 *
 * Part 1: parseWinRate and stripResultMarkers (utils/outcome.ts).
 * Part 2: the prompt for tabletop and for a normal battle (utils/prompt.ts), from a stubbed
 *         game_config that holds the client's tabletop addon.
 * Part 3: submitBattle end to end through firebase-functions-test.
 *
 * Firestore, the ticket helpers, the AI and the daily AI limits are stubbed, so this runs
 * with no emulator, no credentials, no network and no AI spend.
 *
 * Run: npm run build && npm run verify:tabletop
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

// ── Part 1: parseWinRate ─────────────────────────────────────────────────────────

const { parseWinRate, parseOutcome, stripResultMarkers } = require("../lib/utils/outcome");

function part1() {
  console.log("\nparseWinRate: the marker\n");
  check("the marker the prompt asks for", parseWinRate("勝率：70%\n[[RESULT:WINRATE|rate=70]]"), 70);
  check("spaces, WIN_RATE, a comma and a % inside", parseWinRate("[[ RESULT : WIN_RATE , rate = 35% ]]"), 35);
  check("lower case", parseWinRate("[[result:winrate|rate=100]]"), 100);
  check("0 is a win rate", parseWinRate("[[RESULT:WINRATE|rate=0]]"), 0);
  check("full-width digits", parseWinRate("[[RESULT:WINRATE|rate=７０]]"), 70);
  check("a decimal is rounded", parseWinRate("[[RESULT:WINRATE|rate=66.6]]"), 67);
  check("two markers: the last one", parseWinRate("[[RESULT:WINRATE|rate=20]]\n[[RESULT:WINRATE|rate=60]]"), 60);
  check("a marker over 100 is not used; the text is", parseWinRate("勝率：40%\n[[RESULT:WINRATE|rate=150]]"), 40);
  check("a marker over 100 and nothing else: none", parseWinRate("[[RESULT:WINRATE|rate=150]]"), null);

  console.log("\nparseWinRate: no marker\n");
  check("a story with 「勝率は約65％」 (full-width ％)",
    parseWinRate("高地の弓兵が敵騎兵の突撃を受け止め、側面からの反撃が決まる。勝率は約65％と見込まれる。"), 65);
  check("\"Win rate: 70%\"", parseWinRate("Win rate: 70%"), 70);
  check("\"chance of victory ... 55%\"", parseWinRate("The chance of victory is about 55%."), 55);
  check("two win rates in the text: the last one", parseWinRate("勝率は30%から、増援で勝率70%へ上がる。"), 70);
  check("losses in % are not a win rate", parseWinRate("自軍の損失：2%、敵軍の損失：35%"), null);
  check("a win rate without % is not read", parseWinRate("勝率は7割。"), null);
  check("[[RESULT:DRAW]] alone: none", parseWinRate("互角の戦い。\n[[RESULT:DRAW]]"), null);
  check("empty: none", parseWinRate(""), null);

  console.log("\nthe other markers\n");
  check("the win-rate marker is not read as a VICTORY by parseOutcome",
    parseOutcome("Held.\n[[RESULT:WINRATE|rate=70]]\n[[RESULT:DEFEAT]]"), { outcome: "loss" });
  check("stripResultMarkers removes the win-rate marker too",
    stripResultMarkers("Held the ridge.\n[[RESULT:WINRATE|rate=70]]\n[[RESULT:VICTORY]]"), "Held the ridge.");
}

// ── Firestore: game_config for part 2, the lastLoginAt / win-loss writes in part 3 ──────

const CLIENT_TABLETOP_ADDON =
  "Narrate the battle as a dramatic tabletop wargame session. Use vivid, story-driven language.";
let config = {
  worldviews: { w1: { common_judgment: "JUDGE", worldview_description: "WORLD" } },
  scenarios: {},
  mode_addons: { tabletop: CLIENT_TABLETOP_ADDON, normal: "NORMAL ADDON" },
  ticket_costs: {},
  model_config: {},
  dev_uids: [],
};
let writes = [];
const db = {
  collection: (name) => ({
    doc: (id) => ({
      get: async () => ({ exists: name === "system_config", data: () => config }),
      update: async (patch) => { writes.push({ name, id, fields: Object.keys(patch) }); },
    }),
  }),
};
const firestoreStub = () => db;
firestoreStub.FieldValue = { increment: (n) => n };
// A getter-only property on the namespace: plain assignment no-ops.
Object.defineProperty(admin, "firestore", { value: firestoreStub, configurable: true, writable: true });

// ── Part 2: the prompt ──────────────────────────────────────────────────────────────

const promptModule = require("../lib/utils/prompt");

async function part2() {
  console.log("\nthe prompt (assemblePrompt)\n");
  const tabletop = await promptModule.assemblePrompt("w1", "s1", "tabletop");
  check("tabletop: the world's rules and the client's addon are kept",
    [tabletop.includes("JUDGE"), tabletop.includes(CLIENT_TABLETOP_ADDON)], [true, true]);
  check("tabletop: the rules come after the addon and win over it",
    tabletop.indexOf("OUTPUT RULES") > tabletop.indexOf(CLIENT_TABLETOP_ADDON) &&
      tabletop.includes("they override any other instruction about the output"), true);
  check("tabletop: asks for one short win-rate line and no story",
    [tabletop.includes("ONLY one short line with the estimated win rate"), tabletop.includes("No story")], [true, true]);
  check("tabletop: ends with the win-rate marker, a whole number 0 to 100",
    tabletop.trim().endsWith("where N is the estimated win rate in percent, a whole number from 0 to 100.") &&
      tabletop.includes("[[RESULT:WINRATE|rate=N]]"), true);
  check("tabletop: no [[RESULT:DRAW]] any more", tabletop.includes("[[RESULT:DRAW]]"), false);
  const normal = await promptModule.assemblePrompt("w1", "s1", "normal");
  check("normal: the battle rules, no win-rate marker",
    [normal.includes("[[RESULT:VICTORY]]"), normal.includes("WINRATE")], [true, false]);
}

// ── Part 3: submitBattle ──────────────────────────────────────────────────────────

const fsModule = require("../lib/utils/firestore");
let charged = [];
let refunded = [];
fsModule.ensureUserDoc = async () => {};
fsModule.getUser = async () => ({ uid: "u1", ticketCount: 10, subscriptionTier: "free", isBossEnabled: false });
fsModule.deductTickets = async (uid, cost) => { charged.push(cost); return 10; };
fsModule.addTickets = async (uid, amount) => { refunded.push(amount); return 10; };

const aiModule = require("../lib/utils/ai");
let aiAnswer = "";
let aiSystem = "";
aiModule.callGemini = async (_key, system) => { aiSystem = system; return aiAnswer; };
aiModule.callClaude = async (_key, system) => { aiSystem = system; return aiAnswer; };

// The daily AI limits have their own checks (verify-ai-limits.js); here every battle is within them.
require("../lib/limits/reserveAiCall").reserveAiCall = async () => {};

async function play(gameMode, answer, { locale = "ja", cost } = {}) {
  aiAnswer = answer;
  charged = [];
  refunded = [];
  writes = [];
  config = { ...config, ticket_costs: cost === undefined ? {} : { practice: cost } };
  // The prompt itself was checked in part 2; here the battle gets a fixed one.
  promptModule.assemblePrompt = async () => "PROMPT";
  promptModule.fetchRemoteConfigData = async () => config;
  const run = ft.wrap(require("../lib/battle/submitBattle").submitBattle);
  try {
    const r = await run({
      auth: { uid: "u1", token: {} },
      data: { playerStrategy: "Hold the ridge and wait for dawn.", scenarioId: "s1", gameMode, raceStats: { strength: 5 }, locale },
    });
    return { ok: r };
  } catch (e) {
    return { error: e.message };
  }
}

async function part3() {
  console.log("\nsubmitBattle: tabletop\n");
  let r = await play("tabletop", "勝率：70%\n[[RESULT:WINRATE|rate=70]]");
  check("ja: the win rate line, outcome draw, winRate 70, no ticket", r.ok, {
    reportText: "推定勝率：70%", outcome: "draw", shortSummary: "推定勝率：70%", ticketsConsumed: 0, worldviewKey: "1830_fantasy", winRate: 70,
  });
  check("ja: the language pin is still added", aiSystem.endsWith("結果マーカー [[RESULT:...]] はそのまま英語形式で出力してください。"), true);
  check("a tabletop battle is not counted as a win or loss (only lastLoginAt written)",
    writes.map((w) => w.fields), [["lastLoginAt"]]);

  const story = "The war game opens at dawn. ".repeat(12) + "Win rate: 65%\n[[RESULT:WINRATE|rate=65]]";
  r = await play("tabletop", story, { locale: "en" });
  check("en, a story around the number: only the line, not the story, not cut",
    [r.ok.reportText, r.ok.shortSummary, r.ok.winRate], ["Estimated win rate: 65%", "Estimated win rate: 65%", 65]);

  r = await play("tabletop", "敵の騎兵は強力だが、高地の弓兵が持ちこたえる。勝率は約40％。");
  check("no marker, 「勝率は約40％」 in the text: winRate 40", [r.ok.reportText, r.ok.winRate], ["推定勝率：40%", 40]);

  r = await play("tabletop", "A fierce battle on the ridge.\n[[RESULT:DRAW]]", { cost: 1 });
  check("no win rate at all: OUTCOME_PARSE_FAILED, the ticket given back",
    [r.error, charged, refunded], ["OUTCOME_PARSE_FAILED: Could not determine battle result. Please try again.", [1], [1]]);

  console.log("\nsubmitBattle: the other modes are unchanged\n");
  r = await play("normal", "The ridge held until dawn.\n[[RESULT:VICTORY]]");
  check("normal: the AI's report, outcome win, no winRate", r.ok, {
    reportText: "The ridge held until dawn.", outcome: "win", shortSummary: "The ridge held until dawn", ticketsConsumed: 1, worldviewKey: "1830_fantasy",
  });
  r = await play("normal", "Held.\n[[RESULT:WINRATE|rate=70]]\n[[RESULT:DEFEAT]]");
  check("normal with a stray win-rate marker: removed from the report, no winRate, outcome loss",
    [r.ok.reportText, r.ok.outcome, "winRate" in r.ok], ["Held.", "loss", false]);
  r = await play("practice", "Short and sharp.\n[[RESULT:VICTORY]]");
  check("practice: unchanged", [r.ok.reportText, r.ok.outcome, "winRate" in r.ok], ["Short and sharp.", "win", false]);
}

(async () => {
  console.log("\nテーブルトップ: a clean estimated win rate\n");
  part1();
  await part2();
  await part3();
  console.log(fail ? `\n${fail} check(s) FAILED\n` : "\nall checks passed\n");
  ft.cleanup();
  process.exit(fail ? 1 : 0);
})().catch((e) => {
  console.error(e);
  process.exit(1);
});
