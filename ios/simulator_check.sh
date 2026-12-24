#!/bin/bash
# Opens the app on Apple's iPhone and iPad simulators and keeps pictures of its first screens.
# Codemagic's workflow "ios-simulator" runs it on a Mac after "flutter build ios --simulator".
#
# It taps nothing and signs in to nothing: the app stops at the sign-in page by itself.
# Pictures, the app's messages, crash reports and result.txt go to build/simulator_check.
# It always ends well, so that these files are kept; result.txt says how it went.

set -u
app=build/ios/iphonesimulator/Runner.app
bundle_id=app.steelverdict.game
out=build/simulator_check
crash_folder="$HOME/Library/Logs/DiagnosticReports"
# How the app writes its errors ("Hive box open error: ..."), then Flutter's own two.
error_texts="flutter: .*(error|failed|timed out): |Unhandled Exception|EXCEPTION CAUGHT BY"
problems=0

rm -rf build/simulator_check
mkdir -p "$out"

say() { echo "$*" | tee -a "$out/result.txt"; }

problem() {
  problems=$((problems + 1))
  say "PROBLEM $*"
}

# Runs a command for at most $1 seconds: a stuck simulator must not use up the build minutes.
# (macOS has no "timeout".)
limit() { perl -e 'alarm shift; exec @ARGV or die "cannot run $ARGV[0]\n"' "$@"; }

simctl() {
  local seconds=$1
  shift
  limit "$seconds" xcrun simctl "$@" 2>> "$out/simctl.txt"
}

picture() {
  simctl 60 io "$1" screenshot "$out/$2.png" > /dev/null || problem "$2: no picture"
}

# Opens the app in one language, takes pictures while it starts, leaves it and comes back.
open_app() {
  local phone=$1 name=$2 language=$3 region=$4
  local label="$name-$language" passed=0 second pid back

  simctl 30 terminate "$phone" "$bundle_id" > /dev/null # Still open in the language before, if any.
  # Flutter's own switch has to come first: it reads none after the first other word.
  pid=$(simctl 120 launch "$phone" "$bundle_id" --disable-vm-service-publication \
    -AppleLanguages "($language)" -AppleLocale "$region")
  pid=${pid##*: } # "app.steelverdict.game: 1234"
  if [ -z "$pid" ]; then
    problem "$label: the app did not open"
    return
  fi

  # The app itself waits up to 27 seconds for a slow connection before it shows the sign-in page.
  for second in 3 10 20 40; do
    sleep $((second - passed))
    passed=$second
    picture "$phone" "$label-$(printf %02d "$second")s"
    if ! ps -p "$pid" > /dev/null; then
      problem "$label: the app closed within $second seconds"
      return
    fi
  done

  simctl 60 launch "$phone" com.apple.Preferences > /dev/null
  sleep 5
  picture "$phone" "$label-left"
  back=$(simctl 60 launch "$phone" "$bundle_id")
  sleep 5
  picture "$phone" "$label-back"
  if [ "${back##*: }" != "$pid" ] || ! ps -p "$pid" > /dev/null; then
    problem "$label: the app closed when it was left for another app"
    return
  fi
  say "$label: opened, still running after 40 seconds and after leaving it and coming back"
}

# check NAME SIMULATOR LANGUAGE...
check() {
  local name=$1 type=$2 phone messages language
  shift 2
  say "== $name: $type"

  phone=$(simctl 60 create "$name" "$type" | grep -oE "[0-9A-F]{8}(-[0-9A-F]{4}){3}-[0-9A-F]{12}")
  if [ -z "$phone" ]; then
    problem "$name: this Mac has no such simulator"
    simctl 60 list devicetypes | grep -E "iPhone|iPad"
    return
  fi
  if ! simctl 300 bootstatus "$phone" -b > /dev/null; then
    problem "$name: the simulator did not start"
  elif ! simctl 120 install "$phone" "$app"; then
    problem "$name: the app could not be installed"
  else
    xcrun simctl spawn "$phone" log stream --style compact \
      --predicate 'process == "Runner"' > "$out/$name-messages.txt" 2>&1 &
    messages=$!
    sleep 3
    for language in "$@"; do
      case $language in
        ja) open_app "$phone" "$name" ja ja_JP ;;
        en) open_app "$phone" "$name" en en_US ;;
      esac
    done
    sleep 2
    kill "$messages" 2> /dev/null
    wait "$messages" 2> /dev/null
    read_messages "$name"
  fi
  simctl 60 shutdown "$phone"
  simctl 60 delete "$phone"
}

# Shows what the app itself wrote and looks for its error texts and Flutter's.
read_messages() {
  local file="$out/$1-messages.txt"
  if ! grep -qaF "Runner[" "$file"; then
    say "$1: no messages of the app could be read"
    return
  fi
  grep -aE "flutter: |ERROR:flutter" "$file" | cut -c1-300 | head -40
  if grep -aqE "$error_texts" "$file"; then
    problem "$1: errors in the app's messages ($1-messages.txt)"
  fi
}

check small "iPhone SE (3rd generation)" ja
check phone "iPhone 17" ja en
check ipad "iPad (A16)" en # The app is for iPhones, but Apple's reviewers also open those on an iPad.

[ "$problems" -eq 0 ] || sleep 15 # macOS needs a moment to write a crash report.
for report in "$crash_folder"/Runner*; do
  [ -f "$report" ] || continue
  cp "$report" "$out/"
  problem "crash report $(basename "$report")"
  grep -E '"(exception|termination|asi)"' "$report" | cut -c1-600
done

if [ "$problems" -eq 0 ]; then
  say "RESULT: OK, the app opened and kept running everywhere"
else
  say "RESULT: $problems problem(s), see above"
fi
