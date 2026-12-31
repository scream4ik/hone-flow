#!/usr/bin/env bash
# Runs hone-flow against stubs of claude, hone, runpane and nc: no model, no network. The cases run side by side.
set -u
here="$(cd "$(dirname "$0")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/bin"
ln -s "$here/../hone-flow" "$tmp/bin/hone-flow"  # through a symlink, as people install it

# flow <case> [VAR=value ...] -- [arguments]: one run in the repository of the case
flow() {
  local name="$1" vars; shift
  vars=(TEST=1)
  while [ "$1" != -- ]; do vars+=("$1"); shift; done
  shift
  export CASE="$tmp/$name"
  mkdir -p "$CASE/repo"
  [ -d "$CASE/repo/.git" ] || git init -q "$CASE/repo"
  (cd "$CASE/repo" && env -u PANE_PANEL_ID PATH="$here/stubs:$PATH" CLAUDE_CONFIG_DIR="$CASE/config" \
    HONE_FLOW_HONE="$here/stubs/hone" PANE_RUNPANE_BIN="$here/stubs/runpane" HONE_FLOW_POLL=0.5 \
    PANE_INSTANCE=test "${vars[@]}" "$tmp/bin/hone-flow" "$@" >> "$CASE/out" 2>&1)
}

fail() { echo "  $1"; return 1; }
phases() { sed -E 's#.*/hone:([a-z]+).*#\1#; s#.*--resume.*#resumed#' "$CASE/claude.log" | tr '\n' ' '; }
ran() { [ "$(phases)" = "$1 " ] || fail "expected the sessions '$1', got '$(phases)'"; }
said() { grep -qF -- "$1" "$CASE/$2" 2>/dev/null || fail "'$1' is not in $2"; }
silent() { ! grep -qF -- "$1" "$CASE/$2" 2>/dev/null || fail "'$1' is in $2"; }

t_runs_all_phases() {
  flow "$1" -- requirements 'fix the "$HOME" login' &&
    ran "requirements architect development" && said '/hone:requirements fix the "$HOME" login' claude.log &&
    said "--model haiku --effort high" claude.log
}
t_stops_at_requirements_that_are_not_ready() {
  ! flow "$1" STATUS=NEEDS_CLARIFICATION -- && ran "requirements" && said "not IMPLEMENTATION_READY" out
}
t_stops_at_a_plan_with_problems() { ! flow "$1" HONE_RC=1 -- architect task && ran "architect" && said "check-plan" out; }
t_resumes_an_unfinished_phase() {
  flow "$1" QUIT_AT=1 -- && ran "requirements" && flow "$1" -- &&
    ran "requirements resumed architect development"
}
t_does_not_mix_a_new_task_into_an_unfinished_phase() {
  flow "$1" QUIT_AT=1 -- architect one && ! flow "$1" -- architect two && ran "architect" &&
    flow "$1" QUIT_AT=2 -- --new architect two && ran "architect architect"
}
t_does_not_guess_that_a_plan_is_approved() {
  mkdir -p "$tmp/$1/repo/plans" && echo plan > "$tmp/$1/repo/plans/implementation-plan.md"
  ! flow "$1" -- && said "whether you approved it" out && [ ! -f "$CASE/claude.log" ]
}
t_types_exit_in_pane() {
  flow "$1" PANE_PANEL_ID=p1 WAIT=40 -- && ran "requirements architect development" &&
    silent "nobody typed" claude.log && [ "$(grep -c -- '--text /exit' "$CASE/runpane.log")" = 2 ]
}
t_types_exit_when_pane_does_not_see_the_input_box() {
  flow "$1" PANE_PANEL_ID=p1 WAIT=40 BOX= -- && ran "requirements architect development" &&
    silent "nobody typed" claude.log && [ "$(grep -c -- '--text /exit' "$CASE/runpane.log")" = 2 ]
}
t_leaves_typed_text_alone_that_only_the_screen_shows() {
  flow "$1" PANE_PANEL_ID=p1 WAIT=12 BOX="wait, one more" -- architect task && silent "panels input" runpane.log
}
t_names_the_tab_and_the_session_after_the_phase() {
  flow "$1" PANE_PANEL_ID=p1 WAIT=40 -- && sleep 1 &&
    said '"args":["p1",{"title":"flow: requirements"}]' nc.log && said '{"title":"flow: architect"}' nc.log &&
    said '{"title":"flow: development"}' nc.log && said "-test/daemon.sock" nc.log &&
    said "--name architect · repo" claude.log
}
t_goes_on_when_pane_does_not_rename_the_tab() {
  flow "$1" PANE_PANEL_ID=p1 WAIT=40 NC_RC=1 -- && ran "requirements architect development" && silent "nc" out
}
t_renames_nothing_outside_pane() { flow "$1" -- && [ ! -f "$CASE/nc.log" ]; }
t_gives_the_flags_after_two_dashes_to_every_session() {
  flow "$1" -- requirements fix login -- --add-dir "../my docs" --remote-control &&
    ran "requirements architect development" && said "/hone:requirements fix login" claude.log &&
    silent "login --" claude.log &&
    [ "$(grep -c -- '--add-dir ../my docs --remote-control --session-id' "$CASE/claude.log")" = 3 ]
}
t_gives_the_flags_to_a_resumed_session() {
  flow "$1" QUIT_AT=1 -- && flow "$1" QUIT_AT=2 -- -- --remote-control && ran "requirements resumed" &&
    said "--remote-control --resume" claude.log
}
t_keeps_the_flags_of_a_task_that_goes_on() {
  local dir='../my "docs" $HOME `x`'
  flow "$1" QUIT_AT=1 -- requirements one -- --add-dir "$dir" --remote-control && flow "$1" -- &&
    ran "requirements resumed architect development" && said "with --add-dir $dir --remote-control" out &&
    [ "$(grep -cF -- "--add-dir $dir --remote-control --" "$CASE/claude.log")" = 4 ]
}
t_replaces_the_saved_flags() {
  flow "$1" QUIT_AT=1 -- architect one -- --verbose && flow "$1" QUIT_AT=2 -- -- --chrome &&
    flow "$1" QUIT_AT=3 -- && [ "$(grep -c -- --verbose "$CASE/claude.log")" = 1 ] &&
    [ "$(grep -c -- '--chrome --resume' "$CASE/claude.log")" = 2 ]
}
t_drops_the_saved_flags_after_two_empty_dashes() {
  flow "$1" QUIT_AT=1 -- architect one -- --verbose && flow "$1" QUIT_AT=2 -- -- && flow "$1" QUIT_AT=3 -- &&
    ran "architect resumed resumed" && [ "$(grep -c -- --verbose "$CASE/claude.log")" = 1 ]
}
t_starts_a_new_task_without_the_saved_flags() {
  flow "$1" QUIT_AT=1 -- architect one -- --verbose && flow "$1" QUIT_AT=2 -- requirements two &&
    flow "$1" QUIT_AT=3 -- --new requirements three && ran "architect requirements requirements" &&
    [ "$(grep -c -- --verbose "$CASE/claude.log")" = 1 ]
}
t_goes_on_with_a_state_file_without_flags() {
  flow "$1" QUIT_AT=1 -- architect one && sed -i.bak '/^flags=/d' "$CASE/repo/.git/hone-flow" &&
    flow "$1" QUIT_AT=2 -- && ran "architect resumed" && silent "syntax" out && silent ", with" out
}
t_refuses_flags_that_break_the_flow() {
  local f
  for f in --cloud --cloud=x --resume -p --worktree --bare --append-system-prompt-file; do
    ! flow "$1" -- architect task -- --verbose "$f" || fail "$f was taken" || return 1
    said "$f does not work here" out || return 1
  done
  [ ! -f "$CASE/claude.log" ]
}
t_leaves_typed_text_alone_in_pane() {
  flow "$1" PANE_PANEL_ID=p1 WAIT=12 TYPED=true -- architect task && silent "panels input" runpane.log
}
t_keeps_the_session_of_a_bad_plan_in_pane() {
  flow "$1" PANE_PANEL_ID=p1 WAIT=12 HONE_RC=1 -- architect task
  ran "architect" 2>/dev/null; silent "panels input" runpane.log && said "notify" runpane.log
}

cases="$(declare -F | sed -n 's/^declare -f t_//p')"
for c in $cases; do
  ( if "t_$c" "$c" > "$tmp/$c.log" 2>&1; then echo ok > "$tmp/$c.result"; fi ) &
done
wait
failed=0
for c in $cases; do
  if [ -f "$tmp/$c.result" ]; then
    echo "ok    $c"
  else
    echo "FAIL  $c"; cat "$tmp/$c.log" "$tmp/$c/out" 2>/dev/null; failed=1
  fi
done
exit "$failed"
