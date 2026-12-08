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
  ["a Japanese title", "戦闘レポート\n\n夜明けに敵が動いた。"],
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

console.log(fail ? `\n${fail} check(s) FAILED\n` : "\nall checks passed\n");
process.exit(fail ? 1 : 0);
