#!/usr/bin/env bash
# Runs hone-flow against stubs of claude, gh, hone, runpane and nc: no model, no network. The cases run side by side.
set -u
here="$(cd "$(dirname "$0")" && pwd)"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/hone-flow.XXXXXX")" || exit 1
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
    HONE_FLOW_HONE="$here/stubs/hone" PANE_RUNPANE_BIN="$here/stubs/runpane" HONE_FLOW_POLL=0.5 HONE_FLOW_CLOUD_POLL=0.3 HONE_FLOW_PR_POLL=0.5 \
    PANE_INSTANCE=test "${vars[@]}" perl -e 'alarm 40; exec @ARGV' "$tmp/bin/hone-flow" "$@" >> "$CASE/out" 2>&1)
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

# cloud_repo <case>: a repository with an origin and the scripts that a project brings for its cloud sessions
cloud_repo() {
  CASE="$tmp/$1"
  mkdir -p "$CASE/repo/scripts"
  git init -q --bare "$CASE/origin.git"
  cd "$CASE/repo" && git init -q -b develop && git remote add origin "$CASE/origin.git"
  git config user.name t && git config user.email t@t && echo plans/ > .gitignore
  cat > scripts/cloud-checkpoint.sh <<'S'
#!/usr/bin/env bash
set -e
b=$(git branch --show-current); export GIT_INDEX_FILE=$(git rev-parse --absolute-git-dir)/ckpt
git read-tree HEAD; git add -f plans
c=$(git commit-tree "$(git write-tree)" -p HEAD -m "chore: checkpoint of $b")
git push -q -f origin "$c:refs/heads/cloud-checkpoint/$b"; git update-ref refs/worktree/cloud-checkpoint "$c"
S
  printf '#!/bin/sh\n' > scripts/cloud-message.sh
  chmod +x scripts/*
  git add -A && git commit -qm base && git push -q -u origin develop && git switch -q -c feat/x
  cd - >/dev/null
}
# cloud_says <case> <n> <kind> <json>: a message that the cloud session sends after the n-th text it was given
cloud_says() { printf '%s\t%s\n' "$3" "$4" >> "$tmp/$1/cloud-$2"; }
readonly QUESTION='{"title":"A or B?","context":"why","choices":[{"label":"A"},{"label":"B"}]}'
origin_has() { git ls-remote --exit-code "$CASE/origin.git" "refs/heads/$1" >/dev/null || fail "origin has no $1"; }
origin_lacks() { ! git ls-remote --exit-code "$CASE/origin.git" "refs/heads/$1" >/dev/null || fail "origin has $1"; }
state() { [ "$(sed -n "s/^$1=//p" "$CASE/repo/.git/hone-flow")" = "$2" ] || fail "$1 is not '$2'"; }

t_runs_development_in_the_cloud_and_brings_it_back() {
  cloud_repo "$1"; echo "OPEN MERGEABLE https://pr/1" > "$CASE/pr"
  cloud_says "$1" 1 question "$QUESTION"; cloud_says "$1" 1 stopped '{"text":"I wait","heard":[]}'
  cloud_says "$1" 2 stopped '{"text":"I still wait","heard":[]}'
  cloud_says "$1" 2 stopped '{"text":"**done** with `x`","heard":["MARK"]}'
  flow "$1" REPLIES='{"answer":"B","note":"fast"}' -- --cloud architect task &&
    said "/hone:architect task" claude.log && said "Work on the branch feat/x" claude.log &&
    said "pull request to develop" claude.log && said "--model haiku --effort high --permission-mode auto" claude.log &&
    said 'cloud session started on cloud-checkpoint/feat/x with a plan' claude.log &&
    said '-p My answer to "A or B?": B. fast [answer ' claude.log && silent "wait" runpane.log &&
    said "--context done with x" runpane.log &&
    said "feat/x is ready" runpane.log && said "--teleport session_1" claude.log && state cloud no &&
    state session home-1 && [ ! -e "$CASE/repo.cloud-start" ] && origin_has feat/x &&
    flow "$1" -- && said "--resume home-1" claude.log && [ "$(grep -c "Work on the branch" "$CASE/claude.log")" = 1 ]
}
t_goes_on_watching_the_same_cloud_session() {
  cloud_repo "$1"; cloud_says "$1" 1 failed '{"text":"rate_limit"}'
  flow "$1" REPLIES='{"answer":"Stop watching"}' -- --cloud architect task && said "an error stopped" runpane.log &&
    state cloud started && echo "OPEN MERGEABLE https://pr/1" > "$CASE/pr" && cloud_says "$1" now stopped '{"text":"done"}' &&
    (cd "$CASE/repo" && "$here/stubs/claude" say-now) && flow "$1" -- &&
    [ "$(grep -c "Work on the branch" "$CASE/claude.log")" = 1 ] && state session home-1
}
t_asks_in_the_terminal_without_pane() {
  cloud_repo "$1"; echo "OPEN MERGEABLE https://pr/1" > "$CASE/pr"
  cloud_says "$1" 1 question "$QUESTION"; cloud_says "$1" 2 stopped '{"text":"done"}'
  echo "neither" | flow "$1" REPLIES='{"unavailable":"off","next":"x"}' -- --cloud architect task &&
    said '-p My answer to "A or B?": neither [answer ' claude.log && said "A or B?" out
}
t_tries_again_to_bring_a_cloud_session_back() {
  cloud_repo "$1"; echo "OPEN MERGEABLE https://pr/1" > "$CASE/pr"; cloud_says "$1" 1 stopped '{"text":"done"}'
  ! flow "$1" TELEPORT_RC=1 -- --cloud architect task && said "could not be brought here" out &&
    state cloud session_1 && flow "$1" -- && state session home-1 &&
    [ "$(grep -c "Work on the branch" "$CASE/claude.log")" = 1 ]
}
t_brings_a_cloud_session_back_again_when_nothing_was_written_here() {
  cloud_repo "$1"; echo "OPEN MERGEABLE https://pr/1" > "$CASE/pr"; cloud_says "$1" 1 stopped '{"text":"done"}'
  flow "$1" SILENT=1 -- --cloud architect task && state cloud session_1 && flow "$1" -- && state session home-1
}
t_shows_the_start_of_a_long_message() {
  local long; long="$(printf 'word %.0s' $(seq 1 100))"
  cloud_repo "$1"; echo "OPEN MERGEABLE https://pr/1" > "$CASE/pr"; cloud_says "$1" 1 stopped "{\"text\":\"$long\"}"
  flow "$1" -- --cloud architect task && said "word word… --headline" runpane.log &&
    [ "$(grep -o word "$CASE/runpane.log" | wc -l)" -lt 50 ] && said "$long" repo/.git/hone-flow.message.md
}
t_says_when_hone_is_not_installed() {
  ! flow "$1" HONE_FLOW_HONE= HOME="$tmp" -- architect task && said "claude plugin install hone@hone" out &&
    [ ! -f "$CASE/claude.log" ]
}
t_says_what_the_cloud_needs() {
  ! flow "$1" -- --cloud architect task && said "needs scripts/cloud-checkpoint.sh" out && [ ! -f "$CASE/claude.log" ] &&
    cloud_repo "$1-base" && git -C "$CASE/repo" switch -q develop && ! flow "$1-base" -- --cloud architect task &&
    said "develop is the base branch" out && [ ! -f "$CASE/claude.log" ]
}
t_starts_a_new_task_without_the_cloud() {
  cloud_repo "$1"; flow "$1" QUIT_AT=1 -- --cloud architect one && state cloud yes &&
    flow "$1" QUIT_AT=2 -- && state cloud yes && flow "$1" QUIT_AT=3 -- --new architect two && state cloud no
}
t_has_conflicts_resolved_and_tidies_up_after_the_merge() {
  cloud_repo "$1"; mkdir -p "$CASE/repo/plans"; echo "OPEN CONFLICTING https://pr/1" > "$CASE/pr"
  git -C "$CASE/repo" push -q origin HEAD:refs/heads/cloud-checkpoint/feat/x HEAD:refs/heads/cloud-messages/feat/x
  (sleep 5; echo "OPEN MERGEABLE https://pr/1" > "$CASE/pr"; sleep 2; echo "MERGED UNKNOWN https://pr/1" > "$CASE/pr") &
  flow "$1" PANE_PANEL_ID=p1 DEV_WAIT=10 HONE_FLOW_CONFLICT_PROMPT=/fix-it -- development; wait
  [ "$(grep -c -- '--text /fix-it' "$CASE/runpane.log")" = 1 ] && said "the conflicts are resolved" runpane.log &&
    origin_lacks cloud-checkpoint/feat/x && origin_lacks cloud-messages/feat/x
}
t_tells_when_the_agent_does_not_resolve_the_conflicts() {
  cloud_repo "$1"; echo "OPEN CONFLICTING https://pr/1" > "$CASE/pr"
  flow "$1" PANE_PANEL_ID=p1 DEV_WAIT=9 -- development
  [ "$(grep -c "conflicts of https://pr/1 are not resolved" "$CASE/runpane.log")" = 1 ] &&
    [ "$(grep -c -- '--text The pull request' "$CASE/runpane.log")" = 1 ]
}
t_leaves_conflicts_alone_when_told_to() {
  cloud_repo "$1"; echo "OPEN CONFLICTING https://pr/1" > "$CASE/pr"
  flow "$1" PANE_PANEL_ID=p1 DEV_WAIT=4 HONE_FLOW_CONFLICT_PROMPT= -- development; silent "panels input" runpane.log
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
