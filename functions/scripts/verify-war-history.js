/**
 * Offline verification: generateWarHistory never keeps tickets for a chronicle it didn't write.
 *
 * The client found (19 Nov 2026) that calling it without raceStats took 3 tickets, then failed with a
 * 500 and kept them: the inputs were checked only partly, and only an AI error gave the tickets back.
 * Now the inputs are checked before any charge, and any failure after the charge gives them back, once.
 *
 * Firestore, Auth and the AI are stubbed, so this runs with no emulator, no credentials and no network.
 * The callable is driven through firebase-functions-test, end to end.
 *
 * Also (3 Dec 2026): the chronicle comes back without markdown heading marks; the client saw a "#" on
 * its first line. And a tabletop record's chronicle is told as a war game with its win rate, not as
 * a stalemate.
 *
 * Also (4 Dec 2026): "---" separator lines and "**" marks go too; a 最後の日 chronicle ended with
 * "---" and "**生存日数: 1日**", and the client asked to remove both.
 *
 * Run: npm run verify:warhistory
 */
process.env.GCLOUD_PROJECT = "demo-steelverdict";
process.env.CLAUDE_API_KEY = "test-key";

const admin = require("firebase-admin");
const ft = require("firebase-functions-test")();

let docs = {};
const db = {
  collection: () => ({
    doc: (id) => ({
      id,
      get: async () => ({ exists: docs[id] !== undefined, data: () => docs[id] }),
      create: async (data) => { docs[id] = data; },
    }),
  }),
  runTransaction: async (fn) => fn({
    get: async (ref) => ({ exists: docs[ref.id] !== undefined, data: () => docs[ref.id] }),
    update: (ref, patch) => { docs[ref.id] = { ...docs[ref.id], ...patch }; },
  }),
};
// Both are getter-only properties on the namespace: plain assignment no-ops.
Object.defineProperty(admin, "firestore", { value: () => db, configurable: true, writable: true });
Object.defineProperty(admin, "auth", { value: () => ({ getUser: async (uid) => ({ uid }) }), configurable: true, writable: true });

// The AI and the world's prompt, replaced before the function is loaded.
const ai = require("../lib/utils/ai");
const prompt = require("../lib/utils/prompt");
let aiResult = "";
let aiCalls = 0;
let aiModel = null;
let aiUser = "";
ai.callClaude = async (_key, _system, user, model) => {
  aiCalls++;
  aiModel = model;
  aiUser = user;
  if (aiResult instanceof Error) throw aiResult;
  return aiResult;
};
prompt.assemblePrompt = async () => "";
// The daily AI limits have their own checks (verify-ai-limits.js); here every
// chronicle is within them.
require("../lib/limits/reserveAiCall").reserveAiCall = async () => {};

const { generateWarHistory, stripHeadingMarks, stripMarkdownMarks } = require("../lib/history/generateWarHistory");
const wrapped = ft.wrap(generateWarHistory);

const VALID = {
  battleTitle: "決戦", playerStrategy: "左翼から包囲する", raceStats: { 攻撃: 8, 防御: 6 },
  raceName: "鉄の軍団", opponentName: "敵", outcome: "win", locale: "ja",
};

function reset(tickets, tier = "free") {
  docs = { u1: { uid: "u1", ticketCount: tickets, subscriptionTier: tier } };
  aiResult = "戦史の本文。";
  aiCalls = 0;
}

let fail = 0;
function check(name, actual, expected) {
  if (JSON.stringify(actual) === JSON.stringify(expected)) {
    console.log(`  ok   ${name}`);
  } else {
    fail++;
    console.log(`  FAIL ${name} - expected ${JSON.stringify(expected)}, got ${JSON.stringify(actual)}`);
  }
}
async function call(data) {
  try {
    const result = await wrapped({ auth: { uid: "u1", token: {} }, data });
    return { code: "ok", result };
  } catch (e) {
    return { code: e.code || e.message };
  }
}

(async () => {
  console.log("\ngenerateWarHistory: tickets are taken only for a chronicle that was written\n");

  reset(10);
  let r = await call(VALID);
  check("written -> ok", r.code, "ok");
  check("written -> 3 tickets taken", docs.u1.ticketCount, 7);
  check("written -> the text comes back", r.result?.chronicleText, "戦史の本文。");
  check("no 戦史 model set: Claude Haiku", aiModel, "claude-haiku-4-5-20251001");

  reset(10);
  const { raceStats, ...noStats } = VALID;
  r = await call(noStats);
  check("no raceStats (the client's call) -> invalid-argument", r.code, "invalid-argument");
  check("no raceStats -> no ticket taken", docs.u1.ticketCount, 10);
  check("no raceStats -> the AI isn't asked", aiCalls, 0);

  for (const [label, data] of [
    ["raceStats not an object", { ...VALID, raceStats: "8,6" }],
    ["no playerStrategy", { ...VALID, playerStrategy: "" }],
    ["raceName not text", { ...VALID, raceName: 42 }],
  ]) {
    reset(10);
    r = await call(data);
    check(`${label} -> invalid-argument, no ticket taken`, [r.code, docs.u1.ticketCount], ["invalid-argument", 10]);
  }

  reset(10);
  aiResult = new Error("Claude 529 overloaded");
  r = await call(VALID);
  check("AI error -> internal", r.code, "internal");
  check("AI error -> the 3 tickets given back, once", docs.u1.ticketCount, 10);

  reset(10);
  aiResult = "   ";
  r = await call(VALID);
  check("empty text -> internal", r.code, "internal");
  check("empty text -> the 3 tickets given back, once", docs.u1.ticketCount, 10);

  reset(10);
  aiResult = new TypeError("something unexpected");
  r = await call(VALID);
  check("any other failure after the charge -> internal", r.code, "internal");
  check("any other failure -> the 3 tickets given back, once", docs.u1.ticketCount, 10);

  reset(2);
  r = await call(VALID);
  check("2 tickets -> resource-exhausted, nothing taken", [r.code, docs.u1.ticketCount], ["resource-exhausted", 2]);

  reset(0, "sub3000");
  r = await call(VALID);
  check("Warlord (sub3000) -> free, written", [r.code, docs.u1.ticketCount, r.result?.ticketsConsumed], ["ok", 0, 0]);

  // The client (3 Dec 2026): the chronicle's first line showed a markdown "#".
  reset(10);
  aiResult = "# 初出撃戦闘記録 〜暁の翼対無法者飛行隊\n\n雲海を背景に、航空戦が始まった。";
  r = await call(VALID);
  check("a '# title' first line -> the # goes, the title stays", r.result?.chronicleText,
    "初出撃戦闘記録 〜暁の翼対無法者飛行隊\n\n雲海を背景に、航空戦が始まった。");

  reset(10);
  aiResult = "#";
  r = await call(VALID);
  check("only a '#' -> counts as empty: internal, the 3 tickets given back", [r.code, docs.u1.ticketCount], ["internal", 10]);

  for (const [label, input, expected] of [
    ["a heading further down, with a closing run", "本文。\n## 第二章 ##\n続き。", "本文。\n第二章\n続き。"],
    ["no space after the mark", "#タイトル\n本文。", "タイトル\n本文。"],
    ["full-width ＃ after an indent", "　＃ 見出し\n本文。", "見出し\n本文。"],
    ["CRLF line ends are kept", "# Title\r\nBody", "Title\r\nBody"],
    ["a # inside a line is kept", "雲海の上で。\n第3小隊 #2 が前進した。C#も。", "雲海の上で。\n第3小隊 #2 が前進した。C#も。"],
    ["text without headings is unchanged", "一行目。\n\n二行目。", "一行目。\n\n二行目。"],
  ]) {
    check(`stripHeadingMarks: ${label}`, stripHeadingMarks(input), expected);
  }

  // The client (4 Dec 2026): a 最後の日 chronicle ended with a "---" line and "**" around its lines.
  reset(10);
  aiResult = "この夜は人類の衰退の第一章が記録された瞬間であった。\n\n---\n\n**生存日数: 1日**\n\n" +
    "**最終遺言: スーパーの冷たい床に横たわる彼は、懐中電灯を握りしめたまま、動かなくなった。**";
  r = await call(VALID);
  check("the client's chronicle end -> the --- line and the ** go, the words stay, 3 tickets taken",
    [r.code, docs.u1.ticketCount, r.result?.chronicleText],
    ["ok", 7, "この夜は人類の衰退の第一章が記録された瞬間であった。\n\n生存日数: 1日\n\n" +
      "最終遺言: スーパーの冷たい床に横たわる彼は、懐中電灯を握りしめたまま、動かなくなった。"]);

  reset(10);
  aiResult = "# **記録** #\n\n本文。";
  r = await call(VALID);
  check("a bold heading -> both kinds of marks go", r.result?.chronicleText, "記録\n\n本文。");

  reset(10);
  aiResult = "---\n\n****\n";
  r = await call(VALID);
  check("only marks -> counts as empty: internal, the 3 tickets given back", [r.code, docs.u1.ticketCount], ["internal", 10]);

  const kept = "侵入者――他の生存者――が来た。\n5 * 3 の陣形。\n- 第一陣\n左翼 -- 右翼 — 中央、彼は---走った。";
  for (const [label, input, expected] of [
    ["a --- line between paragraphs -> one blank line stays", "前半。\n\n---\n\n後半。", "前半。\n\n後半。"],
    ["***, * * *, ___ and longer --- lines, spaces around too",
      "一。\n***\n二。\n* * *\n三。\n___\n四。\n  - - - -  \n五。\n----------\n六。", "一。\n二。\n三。\n四。\n五。\n六。"],
    ["a --- under a title (a markdown heading) -> the title stays", "第一章\n---\n本文。", "第一章\n本文。"],
    ["bold and bold-italic marks inside a line", "**生存日数: 1日** と ***最後の言葉***。", "生存日数: 1日 と 最後の言葉。"],
    ["an unclosed ** (a reply cut short)", "本文。\n\n**最終遺言: 彼は", "本文。\n\n最終遺言: 彼は"],
    ["a single *, a list line and dashes inside sentences are kept", kept, kept],
    ["a --- first or last line leaves no blank line", "---\n本文。\n\n---", "本文。"],
    ["CRLF line ends are kept", "前半。\r\n\r\n---\r\n\r\n**後半。**", "前半。\r\n\r\n後半。"],
    ["three or more blank lines become one", "A。\n\n\n\nB。", "A。\n\nB。"],
    ["text without marks is unchanged (indented lines too)", "　一行目。\n\n　二行目。", "　一行目。\n\n　二行目。"],
  ]) {
    check(`stripMarkdownMarks: ${label}`, stripMarkdownMarks(input), expected);
  }

  // テーブルトップ (3 Dec 2026): a tabletop record has an estimated win rate and the outcome "draw";
  // its chronicle must not tell of a stalemate.
  const outcomeLine = () => aiUser.split("\n").find((l) => l.startsWith("Outcome: "));
  reset(10);
  await call({ ...VALID, outcome: "draw", winRate: 70 });
  check("a tabletop record (draw + winRate 70) -> told as a war game at 70%, not a stalemate", outcomeLine(),
    "Outcome: NOT FOUGHT: a tabletop war game put the commander's chance of victory at 70%");
  for (const [label, winRate] of [["150", 150], ["-5", -5], ["70.5", 70.5], ["the text \"70\"", "70"]]) {
    reset(10);
    await call({ ...VALID, outcome: "draw", winRate });
    check(`winRate ${label} is not a win rate -> STALEMATE as before`, outcomeLine(), "Outcome: STALEMATE");
  }
  reset(10);
  await call({ ...VALID, outcome: "draw", winRate: 0 });
  check("winRate 0 is a win rate", outcomeLine(),
    "Outcome: NOT FOUGHT: a tabletop war game put the commander's chance of victory at 0%");
  reset(10);
  await call(VALID);
  check("no winRate (a normal win) -> VICTORY as before", outcomeLine(), "Outcome: VICTORY");

  // Last: the config read here is then cached for 5 minutes.
  reset(10);
  docs.game_config = { model_config: { war_history: "claude-sonnet-4-5" } };
  r = await call(VALID);
  check("the 戦史 model set in the PC admin is used", [r.code, aiModel], ["ok", "claude-sonnet-4-5"]);

  ft.cleanup();
  console.log(fail ? `\n${fail} check(s) FAILED\n` : "\nall checks passed\n");
  process.exit(fail ? 1 : 0);
})();
