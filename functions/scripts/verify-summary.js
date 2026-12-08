/**
 * Offline verification of the battle summary (B22).
 *
 * The result card shows submitBattle's shortSummary as plain text. It was the
 * report's first sentence as written, markdown and all, so the card read
 * "# BATTLE REPORT ## The Siege ..." with literal **. Heading lines and rules
 * are now skipped and the marks removed.
 *
 * Also (8 Dec 2026, live): English reports start with a title without marks
 * ("Battle Report", "Air Battle Simulation Report"), so the card read "Battle
 * Report High above the ..." and the report said "Battle Report" twice, under
 * the app's own heading. The summary now starts with the story, and a title
 * that only says it is a report is taken off the report.
 *
 * And the same day, after the check on live: a heading right above the text ran
 * into the summary ("Deployment and Opening Maneuvers The Iron Gulls ..."), a
 * Japanese report said 「戦闘報告」 under the app's 「戦闘レポート」, and a summary
 * cut after a comma ended "air,…".
 *
 * Run: npm run verify:summary
 */
process.env.GEMINI_API_KEY = "not-used";
process.env.CLAUDE_API_KEY = "not-used";
process.env.GCLOUD_PROJECT = "demo-steelverdict";

const { extractShortSummary, splitTitle, dropReportTitle } = require("../lib/battle/submitBattle");

let fail = 0;
function check(name, actual, expected) {
  if (actual === expected) {
    console.log(`  ok   ${name}`);
  } else {
    fail++;
    console.log(`  FAIL ${name} - expected ${JSON.stringify(expected)}, got ${JSON.stringify(actual)}`);
  }
}

console.log("\n(B22) the summary on the result card is plain text\n");

check("headings skipped, bold marks removed",
  extractShortSummary("# BATTLE REPORT\n## The Siege of Aldric\n\nThe **left flank** held. Then the rain came.", "normal"),
  "The left flank held");
check("a list mark is not part of the sentence",
  extractShortSummary("# REPORT\n- Your cavalry broke through. More followed.", "normal"),
  "Your cavalry broke through");
check("a rule line is skipped",
  extractShortSummary("---\n*Dawn.* The walls fell.", "normal"),
  "Dawn");
check("Japanese heading and bold",
  extractShortSummary("# 戦闘報告\n\n**左翼**が崩れた。敵は退いた。", "normal"),
  "左翼が崩れた");
check("lines are joined with a space, not kept as breaks",
  extractShortSummary("The army\nadvanced at dawn. Later.", "normal"),
  "The army advanced at dawn");
check("plain text is unchanged",
  extractShortSummary("Victory at dawn. The enemy fled.", "normal"),
  "Victory at dawn");
// Tabletop has no summary of its own since 3 Dec 2026: its summary is its win-rate line
// (verify-tabletop.js).
const long = "word ".repeat(40).trim() + ".";
const cut = extractShortSummary(long, "normal");
check("a long sentence still ends on a whole word", cut.endsWith("word…"), true);

console.log("\n(8 Dec 2026) a title the AI puts above the report\n");

// The first lines of the two English battles played on live.
const LIVE_1 = "Battle Report\n\nHigh above the shattered cloud deck, the dawn patrol of the Wings of Dawn ascents " +
  "into the thin, freezing air. The formation climbs steadily.\n\nThe trap springs.";
const LIVE_2 = "Air Battle Simulation Report\n\nThe deployment vector for Wings of Dawn placed the formation at a " +
  "commanding ceiling, utilizing the blinding glare of the stellar descent to mask their approach. Below, the mercenaries came.";
check("live battle 1: the summary starts with the story", extractShortSummary(LIVE_1),
  "High above the shattered cloud deck, the dawn patrol of the Wings of Dawn ascents into the thin, freezing air");
check("live battle 2: the same, cut on a whole word", extractShortSummary(LIVE_2),
  "The deployment vector for Wings of Dawn placed the formation at a commanding ceiling, utilizing the blinding glare of…");
check("live battle 1: \"Battle Report\" is taken off the report, the rest is unchanged", dropReportTitle(LIVE_1),
  LIVE_1.slice("Battle Report\n\n".length));
check("live battle 2: \"Air Battle Simulation Report\" too", dropReportTitle(LIVE_2),
  LIVE_2.slice("Air Battle Simulation Report\n\n".length));
for (const title of [
  "BATTLE REPORT", "Battle Report:", "# Battle Report", "**Official After-Action Report**", "Report", "Battle Narrative",
]) {
  check(`"${title}" is taken off`, dropReportTitle(`${title}\n\nDawn broke.`), "Dawn broke.");
}
check("a marked title needs no blank line below it",
  dropReportTitle("# BATTLE REPORT\n## The Siege of Aldric\n\nDawn broke."), "## The Siege of Aldric\n\nDawn broke.");
for (const [title, expected] of [
  ["Battle Report: The Western Road", "The Western Road"],
  ["**Battle Report: Wings of Dawn vs. Rogue Squadron**", "**Wings of Dawn vs. Rogue Squadron**"],
  ["# After-Action Report - First Sortie", "# First Sortie"],
]) {
  check(`"${title}" keeps what it says`, dropReportTitle(`${title}\n\nDawn broke.`), `${expected}\n\nDawn broke.`);
}
for (const [label, report] of [
  ["a title that says more", "The Siege of Aldric\n\nDawn broke."],
  ["a title with a name in it", "Battle of Britain: After-Action Report\n\nDawn broke."],
  ["a first sentence with the word", "The scouts brought a report.\n\nDawn broke."],
  ["a first sentence that starts like one", "Battle report: the enemy fled at dawn.\n\nWe held."],
  ["a wrapped line", "The scouts brought the report\nbefore dawn. The army moved."],
  ["a title and nothing else", "Battle Report\n\n"],
  ["one line", "Battle Report"],
  ["a Japanese report, indented", "　黎明の空に、暁の翼の編隊が展開する。\n\n　敵は退いた。"],
]) {
  check(`the report is unchanged: ${label}`, dropReportTitle(report), report);
}
for (const [label, report, expected] of [
  ["a title that says more", "The Siege of Aldric\n\nDawn broke. They came.", "Dawn broke"],
  ["two titles", "Battle Report\n\nWings of Dawn vs. Rogue Squadron\n\nDawn broke. They came.", "Dawn broke"],
  ["a bold title without a blank line", "**The Siege of Aldric**\nDawn broke. They came.", "Dawn broke"],
  ["a label with a colon", "Battle Narrative:\n\nDawn broke. They came.", "Dawn broke"],
  ["a diary's day", "Day 1\n\nThe water is gone. We wait.", "The water is gone"],
  ["a Japanese title", "戦闘レポート\n\n夜明けに敵が動いた。味方は待つ。", "夜明けに敵が動いた"],
  ["a title with Windows line ends", "Battle Report\r\n\r\nDawn broke. They came.", "Dawn broke"],
  ["a title below blank lines", "\n\nBattle Report\n\nDawn broke. They came.", "Dawn broke"],
]) {
  check(`the summary skips ${label}`, extractShortSummary(report), expected);
}
const march = "The army " + "marched on ".repeat(7) + "north";
for (const [label, report, expected] of [
  ["a short first sentence", "Dawn broke.\n\nThey came.", "Dawn broke"],
  ["a short first line of speech", "“Hold the line!”\n\nThey held.", "“Hold the line"],
  ["a Japanese line with a comma and no 。", "夜明け、敵が動く\n\n味方は待つ。", "夜明け、敵が動く 味方は待つ"],
  ["a first line of over 80 characters", `${march}\n\nThey came.`, `${march} They came`],
  ["a report of one line", "Battle Report", "Battle Report"],
]) {
  check(`the summary keeps ${label}`, extractShortSummary(report), expected);
}
check("a rule line is not a title", splitTitle("---\n\nDawn broke."), null);

console.log("\n(8 Dec 2026, after the check on live) a heading right above the text, a Japanese title, the cut\n");

// The first lines of three battles played on live.
const NAVAL_STORY = "The Iron Gulls squadron sailed into the grey expanse of the open sea, arrayed in a disciplined line with " +
  "the stern wind at their backs. The fleet commander maintained a deliberate distance.";
const NAVAL = `Deployment and Opening Maneuvers\n${NAVAL_STORY}\n\nThe Artillery Exchange\nAs the enemy vanguard pressed forward.`;
const ACES_JA_STORY = "黎明の空に展開した我が部隊は、厳格な統制のもとで高高度への陣取りを完了した。太陽を背負う位置取りは、" +
  "眼下の雲海をさまよう傭兵部隊の視界を完全に奪っていた。";
const ACES_JA = `戦闘報告\n\n${ACES_JA_STORY}\n\n損害報告\n自軍の損失：1%\n敵軍の損失：68%`;
const ACES = "Wings of Dawn vs. Mercenary Band\n\nThe engagement opened over the fractured mountain ridges as the Wings of Dawn " +
  "ascended into the thin, freezing air, placing the blinding glare of the sun directly at their backs.";
check("Naval: the summary starts below the heading", extractShortSummary(NAVAL),
  "The Iron Gulls squadron sailed into the grey expanse of the open sea, arrayed in a disciplined line with the stern wind…");
check("Naval: the report keeps the heading", dropReportTitle(NAVAL), NAVAL);
check("Aces High in Japanese: 「戦闘報告」 is taken off, the losses keep their label", dropReportTitle(ACES_JA),
  ACES_JA.slice("戦闘報告\n\n".length));
check("Aces High in Japanese: the summary is the same as before", extractShortSummary(dropReportTitle(ACES_JA)),
  "黎明の空に展開した我が部隊は、厳格な統制のもとで高高度への陣取りを完了した");
check("Aces High: no comma before the cut", extractShortSummary(ACES),
  "The engagement opened over the fractured mountain ridges as the Wings of Dawn ascended into the thin, freezing air…");

for (const title of [
  "戦闘レポート", "戦闘報告書", "【戦闘報告】", "# 航空戦闘シミュレーション報告", "**海戦 詳細レポート：**", "報告",
]) {
  check(`"${title}" is taken off`, dropReportTitle(`${title}\n\n${ACES_JA_STORY}`), ACES_JA_STORY);
}
for (const [label, report, expected] of [
  ["\"Battle Report\" right above the text", `Battle Report\n${NAVAL_STORY}`, NAVAL_STORY],
  ["「戦闘報告：」 right above the text", `戦闘報告：\n${ACES_JA_STORY}`, ACES_JA_STORY],
  ["「戦闘報告」 before more words", `戦闘報告：暁の翼の初陣\n\n${ACES_JA_STORY}`, `暁の翼の初陣\n\n${ACES_JA_STORY}`],
]) {
  check(`taken off: ${label}`, dropReportTitle(report), expected);
}
for (const [label, report] of [
  ["a Japanese title that says more", `暁の翼の初陣\n\n${ACES_JA_STORY}`],
  ["a report about something", `暁の翼 初陣報告\n\n${ACES_JA_STORY}`],
  ["the losses first", `損害報告\n\n自軍の損失：1%\n\n${ACES_JA_STORY}`],
  ["a diary's title", `生存日誌：\n\n${ACES_JA_STORY}`],
  ["a first sentence with the word", `斥候が報告した。\n\n${ACES_JA_STORY}`],
  ["bold report words before more words", `**Battle Report:** The Western Road\n\n${NAVAL_STORY}`],
]) {
  check(`the report is unchanged: ${label}`, dropReportTitle(report), report);
}
const NAVAL_SUMMARY = extractShortSummary(NAVAL_STORY);
const ACES_JA_SUMMARY = extractShortSummary(ACES_JA_STORY);
for (const [label, report, expected] of [
  ["a heading in small letters", `Opening moves\n${NAVAL_STORY}`, NAVAL_SUMMARY],
  ["a numbered heading", `1. Deployment\n${NAVAL_STORY}`, NAVAL_SUMMARY],
  ["a title and a heading", `Clash at Sea\n\nDeployment:\n${NAVAL_STORY}`, NAVAL_SUMMARY],
  ["several short lines", `Player: Iron Gulls\nEnemy: Raiding Squadron\nSea: Calm\n\n${NAVAL_STORY}`, NAVAL_SUMMARY],
  ["a heading above speech", `Dawn\n“Hold the line,” said the admiral of the Iron Gulls. They held.`,
    "“Hold the line,” said the admiral of the Iron Gulls"],
  ["a Japanese heading", `序盤の展開\n${ACES_JA_STORY}`, ACES_JA_SUMMARY],
  ["a Japanese label", `生存日数：4日\n${ACES_JA_STORY}`, ACES_JA_SUMMARY],
]) {
  check(`the summary skips ${label}, right above the text`, extractShortSummary(report), expected);
}
for (const [label, report, expected] of [
  ["wrapped text, also with a name at the start of a line",
    "The scouts of the northern watch came back and said\nAldric was on the western road with his whole host. War.",
    "The scouts of the northern watch came back and said Aldric was on the western road with his whole host"],
  ["wrapped Japanese text", "霧の中を敵の先鋒が静かに進み砦の前で\n足を止めた。守備隊は動かない。", "霧の中を敵の先鋒が静かに進み砦の前で 足を止めた"],
  ["a line that breaks off in front of a long one", `The fleet of the\n${"iron gulls ".repeat(9)}sailed. War.`,
    `The fleet of the ${"iron gulls ".repeat(9)}`.trim() + "…"],
  ["a line that ends in a comma", "At dawn,\nAldric and his whole host came down the western road. War.",
    "At dawn, Aldric and his whole host came down the western road"],
]) {
  check(`the summary keeps ${label}`, extractShortSummary(report), expected);
}
for (const mark of [",", ";", ":", " –", " -"]) {
  check(`no "${mark}" before the cut`, extractShortSummary(`${"w".repeat(99)} held${mark} ${"v".repeat(30)}.`), `${"w".repeat(99)} held…`);
}
check("no 「、」 before the cut", extractShortSummary(`${"兵".repeat(119)}、${"馬".repeat(9)}。`), `${"兵".repeat(119)}…`);

console.log(fail ? `\n${fail} check(s) FAILED\n` : "\nall checks passed\n");
process.exit(fail ? 1 : 0);
