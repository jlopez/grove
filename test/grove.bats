#!/usr/bin/env bats
# Smoke tests for the grove CLI. cmux/worktrunk-dependent flows aren't exercised
# here (no cmux in CI); those are validated manually. See README "How it works".

GROVE="${BATS_TEST_DIRNAME}/../bin/grove"

# Isolate the machine-wide config layer so a real ~/.config/grove/config.json
# on the dev box can't leak into config/style assertions.
setup() {
  export XDG_CONFIG_HOME="$BATS_TEST_TMPDIR/xdg"
}

@test "version prints a version string" {
  run "$GROVE" version
  [ "$status" -eq 0 ]
  [[ "$output" == *"grove v"* ]]
}

@test "help prints usage" {
  run "$GROVE" help
  [ "$status" -eq 0 ]
  [[ "$output" == *"Usage:"* ]]
}

@test "no args prints usage" {
  run "$GROVE"
  [ "$status" -eq 0 ]
  [[ "$output" == *"grove"* ]]
}

@test "unknown command fails" {
  run "$GROVE" frobnicate
  [ "$status" -ne 0 ]
}

@test "go without a branch fails" {
  run "$GROVE" go
  [ "$status" -ne 0 ]
  [[ "$output" == *"usage: grove go"* ]]
}

@test "go rejects an unknown option" {
  run "$GROVE" go --frobnicate some-branch
  [ "$status" -ne 0 ]
  [[ "$output" == *"unknown option"* ]]
}

@test "go --base requires a value" {
  run "$GROVE" go --base
  [ "$status" -ne 0 ]
  [[ "$output" == *"--base needs a ref"* ]]
}

@test "go -h prints the new usage with --base/--no-fetch" {
  run "$GROVE" go -h
  [ "$status" -eq 0 ]
  [[ "$output" == *"--base"* ]]
  [[ "$output" == *"--no-fetch"* ]]
}

@test "go accepts the --base=<ref> form (not rejected as an unknown option)" {
  # Run from a non-git temp dir so it bails at repo-identity BEFORE touching wt
  # or cmux — we only assert the parser CONSUMED --base=@ (didn't treat it as an
  # unknown option or as a missing-value error), mirroring the restyle tests.
  cd "$BATS_TEST_TMPDIR"
  run "$GROVE" go --base=@ some-branch
  [ "$status" -ne 0 ]                        # bails (no git repo / no cmux)
  [[ "$output" != *"unknown option"* ]]      # =-form was parsed, not rejected
  [[ "$output" != *"needs a ref"* ]]         # value was extracted, not missing
}

@test "rm -h prints usage" {
  run "$GROVE" rm -h
  [ "$status" -eq 0 ]
  [[ "$output" == *"usage: grove rm"* ]]
}

@test "rm -h and help document --path (#49 point 4)" {
  run "$GROVE" rm -h
  [[ "$output" == *"--path <worktree>"* ]]
  run "$GROVE" help
  [[ "$output" == *"[--path <worktree>]"* ]]
}

@test "rm rejects an unknown option" {
  run "$GROVE" rm --frobnicate
  [ "$status" -ne 0 ]
  [[ "$output" == *"unknown option"* ]]
}

@test "help documents grove rm teardown" {
  run "$GROVE" help
  [ "$status" -eq 0 ]
  [[ "$output" == *"grove rm"* ]]
}

@test "rm rejects a second positional argument (doesn't silently drop trailing tokens)" {
  run "$GROVE" rm feature/x extra
  [ "$status" -ne 0 ]
  [[ "$output" == *"unexpected argument"* ]]
}

@test "rm accepts a flag after the branch (doesn't drop a post-branch --force)" {
  # The parser must not stop at the first positional: `grove rm <branch> --force`
  # must honor --force, not drop it. Run from a non-git tmpdir so it's the PARSER
  # under test — it bails later at repo-identity, but must not reject the flag.
  cd "$BATS_TEST_TMPDIR"
  run "$GROVE" rm feature/x --force
  [ "$status" -ne 0 ]                        # bails (no git repo / no deps)
  [[ "$output" != *"unexpected argument"* ]] # branch + trailing flag both parsed
  [[ "$output" != *"unknown option"* ]]
}

@test "rm accepts -D and --no-fetch (wt passthrough + freshness opt-out parse)" {
  cd "$BATS_TEST_TMPDIR"
  run "$GROVE" rm -D --no-fetch feature/x
  [ "$status" -ne 0 ]                        # bails (no git repo / no deps)
  [[ "$output" != *"unknown option"* ]]
  [[ "$output" != *"unexpected argument"* ]]
}

@test "doctor runs and reports sections" {
  run "$GROVE" doctor
  # status may be non-zero if deps are missing (expected in CI); just check output
  [[ "$output" == *"grove doctor"* ]]
  [[ "$output" == *"Required:"* ]]
}

@test "help documents per-repo styling and restyle" {
  run "$GROVE" help
  [ "$status" -eq 0 ]
  [[ "$output" == *"grove restyle"* ]]
  [[ "$output" == *".grove.json"* ]]
}

@test "restyle rejects an unknown option" {
  run "$GROVE" restyle --frobnicate
  [ "$status" -ne 0 ]
}

@test "restyle --color requires a value" {
  run "$GROVE" restyle --color
  [ "$status" -ne 0 ]
}

@test "restyle --color rejects a non-hex value" {
  run "$GROVE" restyle --color notacolor
  [ "$status" -ne 0 ]
  [[ "$output" == *"#RRGGBB"* ]]
}

# --- unit tests on the styling functions (sourced; no cmux needed) -----------

@test "grove_color_for is deterministic and returns a palette hex" {
  set +eu
  source "$GROVE"
  local a b
  a=$(grove_color_for "my-repo"); b=$(grove_color_for "my-repo")
  [ "$a" = "$b" ]                                  # same name → same color
  [[ "$a" =~ ^#[0-9A-Fa-f]{6}$ ]]                  # valid hex
  printf '%s\n' "${GROVE_PALETTE[@]}" | grep -qx "$a"   # is a real palette cell
}

@test "grove_color_for differs across distinct repo names" {
  set +eu
  source "$GROVE"
  # at least a couple of these should differ (sanity, not a collision proof)
  local c1 c2 c3
  c1=$(grove_color_for "alpha"); c2=$(grove_color_for "bravo"); c3=$(grove_color_for "charlie")
  [ "$c1" != "$c2" ] || [ "$c2" != "$c3" ] || [ "$c1" != "$c3" ]
}

@test "resolve_style: no .grove.json → deterministic color, no icon" {
  set +eu
  source "$GROVE"
  local d; d="$BATS_TEST_TMPDIR/norc"; mkdir -p "$d"
  grove_resolve_style "norc" "$d"
  [ "$STYLE_COLOR" = "$(grove_color_for "norc")" ]
  [ -z "$STYLE_ICON" ]
}

@test "resolve_style: explicit color + icon are honored" {
  set +eu
  source "$GROVE"
  local d; d="$BATS_TEST_TMPDIR/explicit"; mkdir -p "$d"
  printf '%s\n' '{ "color": "#123ABC", "icon": "leaf.fill" }' > "$d/.grove.json"
  grove_resolve_style "explicit" "$d"
  [ "$STYLE_COLOR" = "#123ABC" ]
  [ "$STYLE_ICON" = "leaf.fill" ]
}

@test "resolve_style: inherit → clear sentinel" {
  set +eu
  source "$GROVE"
  local d; d="$BATS_TEST_TMPDIR/inherit"; mkdir -p "$d"
  printf '%s\n' '{ "color": "inherit" }' > "$d/.grove.json"
  grove_resolve_style "inherit" "$d"
  [ "$STYLE_COLOR" = "INHERIT" ]
}

@test "resolve_style: invalid JSON falls back to deterministic" {
  set +eu
  source "$GROVE"
  local d; d="$BATS_TEST_TMPDIR/bad"; mkdir -p "$d"
  printf '%s\n' '{ not json' > "$d/.grove.json"
  grove_resolve_style "bad" "$d"
  [ "$STYLE_COLOR" = "$(grove_color_for "bad")" ]
}

@test "write_style: creates and merges .grove.json, preserving keys" {
  set +eu
  source "$GROVE"
  local d; d="$BATS_TEST_TMPDIR/write"; mkdir -p "$d"
  grove_write_style "$d" "#ABCDEF" "" >/dev/null
  [ "$(jq -r '.color' "$d/.grove.json")" = "#ABCDEF" ]
  grove_write_style "$d" "" "star.fill" >/dev/null    # add icon, keep color
  [ "$(jq -r '.color' "$d/.grove.json")" = "#ABCDEF" ]
  [ "$(jq -r '.icon'  "$d/.grove.json")" = "star.fill" ]
}

@test "write_style: icon 'none' deletes the key, keeps color" {
  set +eu
  source "$GROVE"
  local d; d="$BATS_TEST_TMPDIR/del"; mkdir -p "$d"
  printf '%s\n' '{ "color": "#111111", "icon": "leaf.fill" }' > "$d/.grove.json"
  grove_write_style "$d" "" "none" >/dev/null
  [ "$(jq -r '.color' "$d/.grove.json")" = "#111111" ]
  [ "$(jq 'has("icon")' "$d/.grove.json")" = "false" ]
}

@test "grove_random_color returns a palette hex" {
  set +eu
  source "$GROVE"
  local c; c=$(grove_random_color)
  [[ "$c" =~ ^#[0-9A-Fa-f]{6}$ ]]
  printf '%s\n' "${GROVE_PALETTE[@]}" | grep -qx "$c"
}

@test "restyle --color random passes validation (no validation error)" {
  # Run from a non-git temp dir so it bails at repo-identity BEFORE writing
  # any .grove.json or touching cmux — we only assert validation accepted it.
  cd "$BATS_TEST_TMPDIR"
  run "$GROVE" restyle --color random
  [ "$status" -ne 0 ]                       # bails (no git repo / no cmux)
  [[ "$output" != *"must be #RRGGBB"* ]]    # but NOT a validation rejection
}

@test "restyle --color rejects a bogus keyword" {
  cd "$BATS_TEST_TMPDIR"
  run "$GROVE" restyle --color chartreuse
  [ "$status" -ne 0 ]
  [[ "$output" == *"must be #RRGGBB"* ]]
}

# --- layered config store ----------------------------------------------------

@test "config_get: absent keypath → empty; present scalar is read" {
  set +eu
  source "$GROVE"
  local d; d="$BATS_TEST_TMPDIR/cfg"; mkdir -p "$d"
  printf '%s\n' '{ "color": "#ABCDEF" }' > "$d/.grove.json"
  grove_config_load "$d"
  [ "$(grove_config_get color)" = "#ABCDEF" ]
  [ -z "$(grove_config_get nope)" ]
}

@test "config_get: dotted keypath reads nested scalars" {
  set +eu
  source "$GROVE"
  local d; d="$BATS_TEST_TMPDIR/nested"; mkdir -p "$d"
  printf '%s\n' '{ "agent": { "command": "claude" } }' > "$d/.grove.json"
  grove_config_load "$d"
  [ "$(grove_config_get agent.command)" = "claude" ]
}

@test "config: .grove.local.json wins over .grove.json (last layer wins)" {
  set +eu
  source "$GROVE"
  local d; d="$BATS_TEST_TMPDIR/layer"; mkdir -p "$d"
  printf '%s\n' '{ "color": "#111111", "icon": "leaf.fill" }' > "$d/.grove.json"
  printf '%s\n' '{ "color": "#222222" }'                      > "$d/.grove.local.json"
  grove_config_load "$d"
  [ "$(grove_config_get color)" = "#222222" ]   # overridden by local
  [ "$(grove_config_get icon)"  = "leaf.fill" ] # untouched key persists
}

@test "config: XDG layer is the lowest precedence" {
  set +eu
  source "$GROVE"
  local d; d="$BATS_TEST_TMPDIR/xdglayer"; mkdir -p "$d" "$XDG_CONFIG_HOME/grove"
  printf '%s\n' '{ "color": "#000001", "icon": "globe" }' > "$XDG_CONFIG_HOME/grove/config.json"
  printf '%s\n' '{ "color": "#000002" }'                  > "$d/.grove.json"
  grove_config_load "$d"
  [ "$(grove_config_get color)" = "#000002" ]   # repo file beats machine default
  [ "$(grove_config_get icon)"  = "globe" ]     # but XDG-only key still shows
}

@test "config_get: ENV_VAR override wins when set non-empty" {
  set +eu
  source "$GROVE"
  local d; d="$BATS_TEST_TMPDIR/env"; mkdir -p "$d"
  printf '%s\n' '{ "agent": { "command": "claude" } }' > "$d/.grove.json"
  grove_config_load "$d"
  [ "$(GROVE_COMMAND=echo grove_config_get agent.command GROVE_COMMAND)" = "echo" ]
  [ "$(GROVE_COMMAND=""   grove_config_get agent.command GROVE_COMMAND)" = "claude" ]  # empty ⇒ no override
}

@test "config_get_array: emits elements; non-array → nothing" {
  set +eu
  source "$GROVE"
  local d; d="$BATS_TEST_TMPDIR/arr"; mkdir -p "$d"
  printf '%s\n' '{ "args": ["--a", "--b"], "color": "#abcdef" }' > "$d/.grove.json"
  grove_config_load "$d"
  local got; got=$(grove_config_get_array args | tr '\n' ',')
  [ "$got" = "--a,--b," ]
  [ -z "$(grove_config_get_array color)" ]   # scalar ⇒ nothing
}

@test "build_launch: default command, no args, no prompt" {
  set +eu
  source "$GROVE"
  GROVE_CONFIG_JSON='{}'
  [ "$(grove_build_launch)" = "claude" ]
}

@test "build_launch: command + args + prompt file → read-and-reclaim line" {
  set +eu
  source "$GROVE"
  local d; d="$BATS_TEST_TMPDIR/launch"; mkdir -p "$d"
  printf '%s\n' '{ "agent": { "command": "aider", "args": ["--model", "gpt 4"] } }' > "$d/.grove.json"
  grove_config_load "$d"
  local f="$d/pfile"; : > "$f"
  [ "$(grove_build_launch "$f")" = "p=\$(cat -- $f) && rm -f -- $f && aider --model gpt\\ 4 \"\$p\"" ]
}

@test "build_launch: GROVE_COMMAND overrides agent.command" {
  set +eu
  source "$GROVE"
  local d; d="$BATS_TEST_TMPDIR/launchenv"; mkdir -p "$d"
  printf '%s\n' '{ "agent": { "command": "claude" } }' > "$d/.grove.json"
  grove_config_load "$d"
  local f="$d/pfile"; : > "$f"
  [ "$(GROVE_COMMAND=echo grove_build_launch "$f")" = "p=\$(cat -- $f) && rm -f -- $f && echo \"\$p\"" ]
}

@test "prompt_tmpfile: verbatim content, private, outside any worktree" {
  set +eu
  source "$GROVE"
  local prompt=$'line one\nline "two" with $dollars and \\backslashes'
  local f; f=$(TMPDIR="$BATS_TEST_TMPDIR" grove_prompt_tmpfile "$prompt")
  [ -f "$f" ]
  case "$f" in "$BATS_TEST_TMPDIR"/grove-prompt.??????) ;; *) false ;; esac
  [ "$(cat "$f")" = "$prompt" ]
  # mktemp creates 0600 — the prompt is not world-readable
  [ "$(ls -l "$f" | cut -c1-10)" = "-rw-------" ]
  rm -f -- "$f"
}

@test "build_launch: typed line length is prompt-length-invariant (issue #26)" {
  set +eu
  source "$GROVE"
  GROVE_CONFIG_JSON='{}'
  local short long huge
  short=$(TMPDIR="$BATS_TEST_TMPDIR" grove_prompt_tmpfile "hi")
  huge=$(printf 'x%.0s' $(seq 1 10000))   # 10KB — far past the ~1KB pty line cap
  long=$(TMPDIR="$BATS_TEST_TMPDIR" grove_prompt_tmpfile "$huge")
  [ "${#huge}" -eq 10000 ]
  [ "$(grove_build_launch "$short" | wc -c)" -eq "$(grove_build_launch "$long" | wc -c)" ]
  rm -f -- "$short" "$long"
}

@test "build_launch: executing the line hands the prompt over and reclaims the file" {
  set +eu
  source "$GROVE"
  GROVE_CONFIG_JSON='{}'
  local prompt='multi word prompt with "quotes"'
  local f; f=$(TMPDIR="$BATS_TEST_TMPDIR" grove_prompt_tmpfile "$prompt")
  local launch; launch=$(GROVE_COMMAND=echo grove_build_launch "$f")
  [ "$(bash -c "$launch")" = "$prompt" ]   # echo "$p" prints the prompt verbatim
  [ ! -e "$f" ]                            # …and the temp file was reclaimed
}

@test "config_load: invalid layer is skipped, valid layers still merge" {
  set +eu
  source "$GROVE"
  local d; d="$BATS_TEST_TMPDIR/badlayer"; mkdir -p "$d"
  printf '%s\n' '{ not json'             > "$d/.grove.json"        # bad → skipped
  printf '%s\n' '{ "color": "#cccccc" }' > "$d/.grove.local.json" # good → kept
  grove_config_load "$d"
  [ "$(grove_config_get color)" = "#cccccc" ]
}

# --- cmux attachment gate (issue #2) -----------------------------------------
# grove_title_in_group is the pure matcher behind the fail-fast cmux gate; it
# needs only jq, so it's unit-testable without cmux. Fixtures mirror the real
# `workspace-group list --json` / `workspace list --json` shapes.

_groups_json() {
  cat <<'JSON'
{ "groups": [
  { "name": "grove", "member_workspace_refs": ["workspace:19", "workspace:34"] },
  { "name": "other", "member_workspace_refs": ["workspace:50"] }
] }
JSON
}
_ws_json() {
  cat <<'JSON'
{ "workspaces": [
  { "ref": "workspace:19", "title": "grove",                    "custom_title": "grove" },
  { "ref": "workspace:34", "title": "fix/gh-2-reopen-workspace", "custom_title": "renamed-tab" },
  { "ref": "workspace:50", "title": "feature/x",                "custom_title": "feature/x",
    "current_directory": "/repos/wt/other-feature" },
  { "ref": "workspace:61", "title": "strayed",                  "custom_title": "strayed",
    "current_directory": "/repos/wt/strayed" }
] }
JSON
}

@test "title_in_group: matches a member workspace's title in the repo group" {
  set +eu
  source "$GROVE"
  run grove_title_in_group "$(_groups_json)" "$(_ws_json)" grove "fix/gh-2-reopen-workspace"
  [ "$status" -eq 0 ]
}

@test "title_in_group: matches a member at index 0 of member_workspace_refs" {
  # jq-truthiness guard: index($r)==0 is truthy in jq, so an index-0 member
  # must still match (workspace:19 is the first member ref of group 'grove').
  set +eu
  source "$GROVE"
  run grove_title_in_group "$(_groups_json)" "$(_ws_json)" grove "grove"
  [ "$status" -eq 0 ]
}

@test "title_in_group: matches on custom_title when title has drifted" {
  # workspace:34's title is the branch but custom_title was renamed; the reverse
  # case (custom_title == branch, title drifted) must also match.
  set +eu
  source "$GROVE"
  local ws='{ "workspaces": [ { "ref": "workspace:34", "title": "claude", "custom_title": "fix/gh-2-reopen-workspace" } ] }'
  run grove_title_in_group "$(_groups_json)" "$ws" grove "fix/gh-2-reopen-workspace"
  [ "$status" -eq 0 ]
}

@test "title_in_group: missing member_workspace_refs → no match (fails closed)" {
  set +eu
  source "$GROVE"
  local groups='{ "groups": [ { "name": "grove" } ] }'
  run grove_title_in_group "$groups" "$(_ws_json)" grove "grove"
  [ "$status" -ne 0 ]
}

@test "title_in_group: malformed listings (no keys) → no match, no jq crash" {
  set +eu
  source "$GROVE"
  run grove_title_in_group '{}' '{}' grove "grove"
  [ "$status" -ne 0 ]
}

@test "title_in_group: no match when no member has that title" {
  set +eu
  source "$GROVE"
  run grove_title_in_group "$(_groups_json)" "$(_ws_json)" grove "feature/nope"
  [ "$status" -ne 0 ]
}

@test "title_in_group: scoped to the repo group (cross-repo same name doesn't match)" {
  set +eu
  source "$GROVE"
  # 'feature/x' is attached, but only in the 'other' group — not in 'grove'.
  run grove_title_in_group "$(_groups_json)" "$(_ws_json)" grove "feature/x"
  [ "$status" -ne 0 ]
}

@test "title_in_group: no group for the repo → no match (first grove go)" {
  set +eu
  source "$GROVE"
  run grove_title_in_group '{ "groups": [] }' "$(_ws_json)" grove "grove"
  [ "$status" -ne 0 ]
}

# grove_ref_in_group is the value-returning sibling used by `grove rm` to find
# the tab to close; it prints the matched member's ref (or nothing), reusing the
# same fixtures/scoping as title_in_group above.

@test "ref_in_group: returns the ref of the matched member workspace" {
  set +eu
  source "$GROVE"
  local r; r=$(grove_ref_in_group "$(_groups_json)" "$(_ws_json)" grove "fix/gh-2-reopen-workspace")
  [ "$r" = "workspace:34" ]
}

@test "ref_in_group: matches on custom_title when title has drifted" {
  set +eu
  source "$GROVE"
  local ws='{ "workspaces": [ { "ref": "workspace:34", "title": "claude", "custom_title": "fix/gh-2-reopen-workspace" } ] }'
  local r; r=$(grove_ref_in_group "$(_groups_json)" "$ws" grove "fix/gh-2-reopen-workspace")
  [ "$r" = "workspace:34" ]
}

@test "ref_in_group: no match → empty (missing/renamed tab is safe to skip)" {
  set +eu
  source "$GROVE"
  [ -z "$(grove_ref_in_group "$(_groups_json)" "$(_ws_json)" grove "feature/nope")" ]
}

@test "ref_in_group: scoped to the repo group (cross-repo same name → empty)" {
  set +eu
  source "$GROVE"
  # 'feature/x' is attached only in the 'other' group, not in 'grove'.
  [ -z "$(grove_ref_in_group "$(_groups_json)" "$(_ws_json)" grove "feature/x")" ]
}

@test "ref_in_group: malformed listings → empty, no jq crash" {
  set +eu
  source "$GROVE"
  [ -z "$(grove_ref_in_group '{}' '{}' grove "grove")" ]
}

# --- GROVE_* env stamp matcher (issue #18) -----------------------------------
# grove_workspace_for is the shared matcher (grove go's attach gate + grove rm's
# close-target lookup): title first, then a `cmux workspace env` sweep keyed on
# the stamped GROVE_WORKTREE_PATH — repo-group members first, then every other
# workspace, so a tab dragged out of its group is still found (the stamp is a
# machine-unique worktree path, so the wide sweep can't cross-repo false-match).
# The sweep is exercised with a
# stubbed cmux serving per-ref env JSON in the real `workspace env --json`
# shape ({count, env: {...}, window_ref, workspace_ref}); reuses the gate
# fixtures above (group 'grove' = workspace:19+34, 'other' = workspace:50,
# grouped nowhere = workspace:61).

_env_setup() { # populates $ESTUB — a cmux stub serving `workspace env <ref> --json`
  ESTUB="$BATS_TEST_TMPDIR/envstub"
  mkdir -p "$ESTUB/bin"
  # Every invocation is logged BEFORE any validation, so the no-cmux-call tests
  # below can assert the log's absence — a stub that merely fails would be
  # swallowed by the sweep's `|| continue` and prove nothing.
  cat > "$ESTUB/bin/cmux" <<SH
#!/usr/bin/env bash
printf '%s\n' "\$*" >> "$ESTUB/calls.log"
[ "\$1 \$2" = "workspace env" ] || exit 1
cat "$ESTUB/env-\${3//:/-}.json" 2>/dev/null   # no file for a ref → exit 1
SH
  chmod +x "$ESTUB/bin/cmux"
  # workspace:19 = unstamped header (empty env, e.g. pre-#18 legacy tab)
  cat > "$ESTUB/env-workspace-19.json" <<'JSON'
{ "count": 0, "env": {}, "window_ref": "window:1", "workspace_ref": "workspace:19" }
JSON
  # workspace:34 = grove-stamped; title has drifted from its branch
  cat > "$ESTUB/env-workspace-34.json" <<'JSON'
{ "count": 3,
  "env": { "GROVE_WORKTREE_PATH": "/repos/wt/renamed",
           "GROVE_REPO_PATH": "/repos/grove", "GROVE_VERSION": "0.1.0" },
  "window_ref": "window:1", "workspace_ref": "workspace:34" }
JSON
  # workspace:50 = stamped too, but a member of group 'other', not 'grove'
  cat > "$ESTUB/env-workspace-50.json" <<'JSON'
{ "count": 3,
  "env": { "GROVE_WORKTREE_PATH": "/repos/wt/other-feature",
           "GROVE_REPO_PATH": "/repos/other", "GROVE_VERSION": "0.1.0" },
  "window_ref": "window:1", "workspace_ref": "workspace:50" }
JSON
  # workspace:61 = stamped, but a member of NO group (dragged out / dissolved)
  cat > "$ESTUB/env-workspace-61.json" <<'JSON'
{ "count": 3,
  "env": { "GROVE_WORKTREE_PATH": "/repos/wt/strayed",
           "GROVE_REPO_PATH": "/repos/grove", "GROVE_VERSION": "0.1.0" },
  "window_ref": "window:1", "workspace_ref": "workspace:61" }
JSON
}

@test "group_member_refs: lists the repo group's member refs, one per line" {
  set +eu
  source "$GROVE"
  local out; out=$(grove_group_member_refs "$(_groups_json)" grove)
  [ "$out" = "$(printf 'workspace:19\nworkspace:34')" ]
}

@test "group_member_refs: unknown group / malformed listing → empty" {
  set +eu
  source "$GROVE"
  [ -z "$(grove_group_member_refs "$(_groups_json)" nope)" ]
  [ -z "$(grove_group_member_refs '{}' grove)" ]
  [ -z "$(grove_group_member_refs 'not json' grove)" ]
}

@test "env_sweep_refs: members first, then cwd-matching strangers, then the rest" {
  set +eu
  source "$GROVE"
  # The order is the sweep's cost model: the repo group's members are the cheap
  # common case; a tab dragged out of its group usually still sits in its
  # worktree, so the cwd-matching stranger (workspace:61) goes ahead of the
  # rest and the true match costs about one extra env call.
  local out; out=$(grove_env_sweep_refs "$(_groups_json)" "$(_ws_json)" grove /repos/wt/strayed)
  [ "$out" = "$(printf 'workspace:19\nworkspace:34\nworkspace:61\nworkspace:50')" ]
}

@test "env_sweep_refs: malformed listings → empty (fails closed)" {
  set +eu
  source "$GROVE"
  [ -z "$(grove_env_sweep_refs 'not json' "$(_ws_json)" grove /repos/wt/strayed)" ]
  [ -z "$(grove_env_sweep_refs '{}' '{}' grove /repos/wt/strayed)" ]
}

@test "env_sweep_refs: a workspace without a ref is dropped, never emitted as 'null'" {
  set +eu
  source "$GROVE"
  # jq -r prints a null ref as the literal string "null", which the sweep's
  # [ -n "$ref" ] guard would NOT catch — it would burn a `workspace env null`
  # call. Refless entries are filtered out of the ordering instead.
  local ws='{ "workspaces": [ { "title": "ghost" },
                              { "ref": "workspace:61", "current_directory": "/x" } ] }'
  [ "$(grove_env_sweep_refs '{ "groups": [] }' "$ws" grove /x)" = "workspace:61" ]
}

# --- grove rm's strayed-tab close guards (pure halves) -----------------------
# The close path for a tab found OUTSIDE the repo group (the widened sweep's
# new reach) makes two pure decisions: is the tab still a member (the "tab had
# left group" annotation keys on this), and does it anchor some OTHER group
# (then the close is refused — dissolving a group grove doesn't manage). The
# cmux side of the close stays manually validated, per this repo's testing
# policy; these pin the decisions themselves.

@test "member_of_group: member → yes; stranger, unknown group, malformed → no" {
  set +eu
  source "$GROVE"
  grove_member_of_group "$(_groups_json)" grove workspace:34
  ! grove_member_of_group "$(_groups_json)" grove workspace:61
  ! grove_member_of_group "$(_groups_json)" nope workspace:34
  ! grove_member_of_group '{}' grove workspace:34
}

_anchor_guard_groups_json() {
  cat <<'JSON'
{ "groups": [
  { "ref": "workspace_group:1", "name": "grove",
    "anchor_workspace_ref": "workspace:19",
    "member_workspace_refs": ["workspace:19", "workspace:34"] },
  { "ref": "workspace_group:2", "name": "hold",
    "anchor_workspace_ref": "workspace:50",
    "member_workspace_refs": ["workspace:50"] }
] }
JSON
}

@test "anchor_of_other_group: names the other group a strayed tab anchors" {
  set +eu
  source "$GROVE"
  [ "$(grove_anchor_of_other_group "$(_anchor_guard_groups_json)" grove workspace:50)" = "hold" ]
}

@test "anchor_of_other_group: the repo group's own anchor is not 'other'" {
  set +eu
  source "$GROVE"
  # workspace:19 anchors the repo's OWN group — that is issue #22's re-anchor
  # path, not this refusal's business.
  [ -z "$(grove_anchor_of_other_group "$(_anchor_guard_groups_json)" grove workspace:19)" ]
}

@test "anchor_of_other_group: a tab that anchors nothing → empty" {
  set +eu
  source "$GROVE"
  [ -z "$(grove_anchor_of_other_group "$(_anchor_guard_groups_json)" grove workspace:34)" ]
}

@test "anchor_of_other_group: a NAMELESS group still triggers the refusal" {
  set +eu
  source "$GROVE"
  # A group with no usable name must yield SOME identifier — an empty match
  # here would skip the refusal and dissolve the group on close.
  local g='{ "groups": [ { "ref": "workspace_group:9", "anchor_workspace_ref": "workspace:50" } ] }'
  [ "$(grove_anchor_of_other_group "$g" grove workspace:50)" = "workspace_group:9" ]
}

@test "anchor_of_other_group: malformed listing → empty (fails closed)" {
  set +eu
  source "$GROVE"
  [ -z "$(grove_anchor_of_other_group 'not json' grove workspace:50)" ]
}

@test "env_ref_sweep: matches the stamped GROVE_WORKTREE_PATH (skips unstamped)" {
  set +eu
  source "$GROVE"
  _env_setup
  # workspace:19 (empty env) is swept first and skipped; workspace:34 matches.
  local r; r=$(grove_env_ref_sweep "$ESTUB/bin/cmux" "$(_groups_json)" "$(_ws_json)" grove /repos/wt/renamed)
  [ "$r" = "workspace:34" ]
}

@test "env_ref_sweep: empty canon-path → nothing, and no cmux calls at all" {
  set +eu
  source "$GROVE"
  _env_setup
  # An empty key must short-circuit before any sweep: the recording stub proves
  # cmux was never invoked (calls.log is written on EVERY invocation).
  [ -z "$(grove_env_ref_sweep "$ESTUB/bin/cmux" "$(_groups_json)" "$(_ws_json)" grove "")" ]
  [ ! -e "$ESTUB/calls.log" ]
}

@test "env_ref_sweep: reaches a stamped tab in ANOTHER group (moved-out tab)" {
  set +eu
  source "$GROVE"
  _env_setup
  # workspace:50 carries this exact stamp but sits in group 'other' — a tab
  # dragged out of its repo group. The old group-scoped sweep missed it, so
  # `grove rm` reported "no cmux workspace attached" while the tab stayed
  # open (the 2026-09-02 incident). The stamp is a machine-unique worktree
  # path — another repo's tab can never carry this one — so the wider sweep
  # is safe and must find it.
  local r; r=$(grove_env_ref_sweep "$ESTUB/bin/cmux" "$(_groups_json)" "$(_ws_json)" grove /repos/wt/other-feature)
  [ "$r" = "workspace:50" ]
}

@test "env_ref_sweep: reaches a stamped tab in NO group at all" {
  set +eu
  source "$GROVE"
  _env_setup
  # workspace:61 belongs to no group (dragged loose, or its group dissolved).
  local r; r=$(grove_env_ref_sweep "$ESTUB/bin/cmux" "$(_groups_json)" "$(_ws_json)" grove /repos/wt/strayed)
  [ "$r" = "workspace:61" ]
}

@test "env_ref_sweep: failed env read is skipped, nothing matches → empty" {
  set +eu
  source "$GROVE"
  _env_setup
  rm "$ESTUB/env-workspace-19.json"   # sweep hits a failing env read first
  [ -z "$(grove_env_ref_sweep "$ESTUB/bin/cmux" "$(_groups_json)" "$(_ws_json)" grove /repos/wt/nope)" ]
}

@test "workspace_for: title hit returns the ref with zero env sweeps" {
  set +eu
  source "$GROVE"
  _env_setup
  # A title hit must never reach the env sweep: the recording stub proves cmux
  # was never invoked (a merely-failing stub would be swallowed by the sweep's
  # `|| continue` and could not distinguish "not called" from "called, failed").
  local r
  r=$(grove_workspace_for "$ESTUB/bin/cmux" "$(_groups_json)" "$(_ws_json)" grove "fix/gh-2-reopen-workspace" /repos/wt/renamed)
  [ "$r" = "workspace:34" ]
  [ ! -e "$ESTUB/calls.log" ]
}

@test "workspace_for: title miss falls back to the env stamp (rename incident)" {
  set +eu
  source "$GROVE"
  _env_setup
  # The motivating incident: branch renamed after grove go, so no title in the
  # group matches the new name — but the worktree path survived the rename.
  local r
  r=$(grove_workspace_for "$ESTUB/bin/cmux" "$(_groups_json)" "$(_ws_json)" grove "feature/gh-450-renamed" /repos/wt/renamed)
  [ "$r" = "workspace:34" ]
}

@test "workspace_for: title miss + tab dragged out of the group → found by stamp" {
  set +eu
  source "$GROVE"
  _env_setup
  # The 2026-09-02 incident end to end: the tab's title still equals its branch
  # ('feature/x'), but the tab sits in group 'other' — so the group-scoped
  # title match rightly misses (branch names DO collide across repos) and the
  # widened env sweep recovers it by its stamp.
  local r
  r=$(grove_workspace_for "$ESTUB/bin/cmux" "$(_groups_json)" "$(_ws_json)" grove "feature/x" /repos/wt/other-feature)
  [ "$r" = "workspace:50" ]
}

@test "workspace_for: both title and env miss → empty (fail-safe, legacy tabs)" {
  set +eu
  source "$GROVE"
  _env_setup
  [ -z "$(grove_workspace_for "$ESTUB/bin/cmux" "$(_groups_json)" "$(_ws_json)" grove "feature/nope" /repos/wt/nope)" ]
}

# --- orphan adoption after group dissolution (issue #23) ---------------------
# grove_orphan_candidates is the pure half of the adoption sweep: it lists
# "ref<TAB>cwd" for every workspace in NO group. Fixtures mirror the real
# listing shapes (anchors also appear in member_workspace_refs).

_adopt_groups_json() {
  cat <<'JSON'
{ "groups": [
  { "ref": "workspace_group:1", "name": "grove",
    "anchor_workspace_ref": "workspace:10",
    "member_workspace_refs": ["workspace:10", "workspace:11"] },
  { "ref": "workspace_group:2", "name": "other",
    "anchor_workspace_ref": "workspace:20",
    "member_workspace_refs": ["workspace:21"] }
] }
JSON
}
_adopt_ws_json() {
  cat <<'JSON'
{ "workspaces": [
  { "ref": "workspace:10", "title": "grove",     "current_directory": "/repos/grove" },
  { "ref": "workspace:11", "title": "feature/a", "current_directory": "/repos/wt/a" },
  { "ref": "workspace:20", "title": "other",     "current_directory": "/repos/other" },
  { "ref": "workspace:30", "title": "feature/b", "current_directory": "/repos/wt/b" },
  { "ref": "workspace:31", "title": "feature/c", "current_directory": "/repos/wt/c" }
] }
JSON
}

# --- rm anchor guard (issue #22) ---------------------------------------------
# Pure matchers behind the anchor guard: grove rm must not close a workspace
# that still anchors its group (closing the anchor dissolves the group). The
# jq-only pieces are unit-tested here; the cmux re-anchor calls are manual-only.

_anchor_groups_json() {
  cat <<'JSON'
{ "groups": [
  { "name": "grove", "ref": "workspace_group:7",
    "anchor_workspace_ref": "workspace:34",
    "member_workspace_refs": ["workspace:19", "workspace:34"] },
  { "name": "other", "ref": "workspace_group:9",
    "anchor_workspace_ref": "workspace:50",
    "member_workspace_refs": ["workspace:50"] }
] }
JSON
}
_anchor_ws_json() {
  cat <<'JSON'
{ "workspaces": [
  { "ref": "workspace:19", "title": "grove",     "current_directory": "/repos/grove" },
  { "ref": "workspace:34", "title": "fix/gh-22", "current_directory": "/repos/wt/fix-gh-22" },
  { "ref": "workspace:50", "title": "feature/x", "current_directory": "/repos/grove" }
] }
JSON
}

@test "orphan_candidates: lists only workspaces in no group, with their cwd" {
  set +eu
  source "$GROVE"
  local out; out=$(grove_orphan_candidates "$(_adopt_groups_json)" "$(_adopt_ws_json)")
  [ "$out" = "$(printf 'workspace:30\t/repos/wt/b\nworkspace:31\t/repos/wt/c')" ]
}

@test "orphan_candidates: an anchor not listed among members is still grouped" {
  # workspace:20 is only the ANCHOR of group 'other' (not in its member refs) —
  # it must not be offered for adoption.
  set +eu
  source "$GROVE"
  local out; out=$(grove_orphan_candidates "$(_adopt_groups_json)" "$(_adopt_ws_json)")
  [[ "$out" != *"workspace:20"* ]]
}

@test "orphan_candidates: no groups at all → every workspace is a candidate" {
  set +eu
  source "$GROVE"
  local out; out=$(grove_orphan_candidates '{ "groups": [] }' "$(_adopt_ws_json)")
  [ "$(printf '%s\n' "$out" | wc -l | tr -d ' ')" = "5" ]
}

@test "orphan_candidates: missing cwd → empty field, malformed listings → empty" {
  set +eu
  source "$GROVE"
  local ws='{ "workspaces": [ { "ref": "workspace:30" } ] }'
  [ "$(grove_orphan_candidates '{ "groups": [] }' "$ws")" = "$(printf 'workspace:30\t')" ]
  [ -z "$(grove_orphan_candidates '{}' '{}')" ]        # missing keys fail closed
  [ -z "$(grove_orphan_candidates 'not json' '{}')" ]  # malformed groups fail closed
}

# grove_adopt_orphans is the I/O half: stub cmux (serves the fixtures, records
# `workspace-group add` calls) and wt (serves this repo's worktree list) to
# verify the sweep attaches exactly the right workspaces — no real cmux needed.

_adopt_setup() { # populates $STUB — a fake repo layout + cmux/wt stubs on PATH
  STUB="$BATS_TEST_TMPDIR/adopt"
  mkdir -p "$STUB/bin" "$STUB/repo-main" "$STUB/wt-a" "$STUB/wt-b" "$STUB/elsewhere"
  ln -s "$STUB/wt-a" "$STUB/link-a"   # symlinked cwd must still match (pwd -P)
  cat > "$STUB/bin/cmux" <<SH
#!/usr/bin/env bash
case "\$1 \$2" in
  "workspace-group list") cat "$STUB/groups.json" ;;
  "workspace list")       cat "$STUB/workspaces.json" ;;
  "workspace-group add")  echo "\$*" >> "$STUB/adds.log" ;;
esac
SH
  cat > "$STUB/bin/wt" <<SH
#!/usr/bin/env bash
cat "$STUB/wt.json"
SH
  chmod +x "$STUB/bin/cmux" "$STUB/bin/wt"
  cat > "$STUB/wt.json" <<JSON
[ { "branch": "main",      "path": "$STUB/repo-main" },
  { "branch": "feature/a", "path": "$STUB/wt-a" },
  { "branch": "feature/b", "path": "$STUB/wt-b" } ]
JSON
  cat > "$STUB/groups.json" <<'JSON'
{ "groups": [ { "ref": "workspace_group:1", "name": "myrepo",
                "anchor_workspace_ref": "workspace:1",
                "member_workspace_refs": ["workspace:1", "workspace:2"] } ] }
JSON
  cat > "$STUB/workspaces.json" <<JSON
{ "workspaces": [
  { "ref": "workspace:1", "current_directory": "$STUB/repo-main" },
  { "ref": "workspace:2", "current_directory": "$STUB/wt-a" },
  { "ref": "workspace:3", "current_directory": "$STUB/link-a" },
  { "ref": "workspace:4", "current_directory": "$STUB/elsewhere" },
  { "ref": "workspace:5", "current_directory": "$STUB/repo-main" },
  { "ref": "workspace:6", "current_directory": "$STUB/gone" }
] }
JSON
}

@test "adopt_orphans: attaches exactly this repo's ungrouped worktree workspaces" {
  set +eu
  source "$GROVE"
  _adopt_setup
  # The call-site contract: <canon-repo> arrives already canonicalized (pwd -P),
  # exactly as grove_go computes it in the primary-checkout guard.
  local canon_main; canon_main=$(cd "$STUB/repo-main" && pwd -P)
  PATH="$STUB/bin:$PATH" \
    grove_adopt_orphans "$STUB/bin/cmux" myrepo workspace_group:1 "$canon_main" 2>/dev/null
  # workspace:2 grouped → untouched; :3 orphan via symlink → adopted (pwd -P);
  # :4 other repo → skipped; :5 orphan at MAIN checkout → skipped (header's job);
  # :6 vanished dir → skipped.
  [ -f "$STUB/adds.log" ]
  [ "$(cat "$STUB/adds.log")" = "workspace-group add --group workspace_group:1 --workspace workspace:3" ]
}

@test "adopt_orphans: nothing to adopt → no add calls (idempotent re-run)" {
  set +eu
  source "$GROVE"
  _adopt_setup
  # Everything grouped: promote workspace:3..6 into the group too.
  cat > "$STUB/groups.json" <<'JSON'
{ "groups": [ { "ref": "workspace_group:1", "name": "myrepo",
                "anchor_workspace_ref": "workspace:1",
                "member_workspace_refs": ["workspace:1", "workspace:2", "workspace:3",
                                          "workspace:4", "workspace:5", "workspace:6"] } ] }
JSON
  PATH="$STUB/bin:$PATH" \
    grove_adopt_orphans "$STUB/bin/cmux" myrepo workspace_group:1 "$STUB/repo-main" 2>/dev/null
  [ ! -f "$STUB/adds.log" ]
}

@test "adopt_orphans: reads wt >= 0.77's schema-2 listing (items[].worktree.path)" {
  set +eu
  source "$GROVE"
  _adopt_setup
  cat > "$STUB/wt.json" <<JSON
{ "schema": 2, "items": [
  { "branch": "main",      "worktree": { "path": "$STUB/repo-main", "main": true } },
  { "branch": "feature/a", "worktree": { "path": "$STUB/wt-a" } },
  { "branch": "feature/b", "worktree": { "path": "$STUB/wt-b" } },
  { "branch": "no-wt" } ] }
JSON
  local canon_main; canon_main=$(cd "$STUB/repo-main" && pwd -P)
  PATH="$STUB/bin:$PATH" \
    grove_adopt_orphans "$STUB/bin/cmux" myrepo workspace_group:1 "$canon_main" 2>/dev/null
  [ "$(cat "$STUB/adds.log")" = "workspace-group add --group workspace_group:1 --workspace workspace:3" ]
}

@test "worktree_path: resolves a branch under both wt JSON shapes; none → empty" {
  set +eu
  source "$GROVE"
  _adopt_setup
  PATH="$STUB/bin:$PATH"
  [ "$(grove_worktree_path feature/a)" = "$STUB/wt-a" ]
  [ -z "$(grove_worktree_path nope)" ]
  cat > "$STUB/wt.json" <<JSON
{ "schema": 2, "items": [
  { "branch": "feature/a", "worktree": { "path": "$STUB/wt-a" } },
  { "branch": "no-wt", "worktree": null } ] }
JSON
  [ "$(grove_worktree_path feature/a)" = "$STUB/wt-a" ]
  [ -z "$(grove_worktree_path no-wt)" ]
  [ -z "$(grove_worktree_path nope)" ]
}

@test "worktree_path: branch-only (path null) and detached (branch null) rows never match" {
  set +eu
  source "$GROVE"
  _adopt_setup
  PATH="$STUB/bin:$PATH"
  # Schema 1 with `[list] branches = true`: a worktree-less branch has path null.
  cat > "$STUB/wt.json" <<JSON
[ { "branch": "lonely", "path": null, "kind": "branch" },
  { "branch": null,     "path": "$STUB/wt-b" } ]
JSON
  [ -z "$(grove_worktree_path lonely)" ]
  [ -z "$(grove_worktree_path null)" ]
  cat > "$STUB/wt.json" <<JSON
{ "schema": 2, "items": [ { "branch": null, "worktree": { "path": "$STUB/wt-b" } } ] }
JSON
  [ -z "$(grove_worktree_path null)" ]
}

@test "worktree_path: a failing wt is a non-zero exit (the callers' || die contract)" {
  set +eu
  source "$GROVE"
  _adopt_setup
  printf '#!/usr/bin/env bash\nexit 1\n' > "$STUB/bin/wt"
  PATH="$STUB/bin:$PATH"
  run grove_worktree_path feature/a
  [ "$status" -ne 0 ]
}

@test "group_ref: returns the ref of the named group; unknown → empty" {
  set +eu
  source "$GROVE"
  [ "$(grove_group_ref "$(_anchor_groups_json)" grove)" = "workspace_group:7" ]
  [ -z "$(grove_group_ref "$(_anchor_groups_json)" nope)" ]
}

@test "group_ref: malformed listing → empty, no jq crash" {
  set +eu
  source "$GROVE"
  [ -z "$(grove_group_ref '{}' grove)" ]
  [ -z "$(grove_group_ref 'not json' grove)" ]
}

@test "group_anchor_ref: returns the group's anchor workspace ref" {
  set +eu
  source "$GROVE"
  [ "$(grove_group_anchor_ref "$(_anchor_groups_json)" grove)" = "workspace:34" ]
}

@test "group_anchor_ref: unknown group / missing key / malformed → empty" {
  set +eu
  source "$GROVE"
  [ -z "$(grove_group_anchor_ref "$(_anchor_groups_json)" nope)" ]
  [ -z "$(grove_group_anchor_ref '{ "groups": [ { "name": "grove" } ] }' grove)" ]
  [ -z "$(grove_group_anchor_ref 'not json' grove)" ]
}

@test "member_at_cwd: finds the group member at the main checkout" {
  set +eu
  source "$GROVE"
  local r
  r=$(grove_member_at_cwd "$(_anchor_groups_json)" "$(_anchor_ws_json)" grove /repos/grove workspace:34)
  [ "$r" = "workspace:19" ]
}

@test "member_at_cwd: skips the workspace being closed" {
  set +eu
  source "$GROVE"
  # workspace:19 is the only 'grove' member at that cwd; skipping it must yield
  # empty even though workspace:50 (another group) sits at the same cwd.
  [ -z "$(grove_member_at_cwd "$(_anchor_groups_json)" "$(_anchor_ws_json)" grove /repos/grove workspace:19)" ]
}

@test "member_at_cwd: non-member at the cwd never matches (group-scoped)" {
  set +eu
  source "$GROVE"
  # workspace:50 lives at /repos/grove but belongs to 'other', not 'grove'.
  local ws='{ "workspaces": [ { "ref": "workspace:50", "title": "feature/x", "current_directory": "/repos/grove" } ] }'
  [ -z "$(grove_member_at_cwd "$(_anchor_groups_json)" "$ws" grove /repos/grove workspace:34)" ]
}

@test "member_at_cwd: no member at the cwd / malformed listings → empty" {
  set +eu
  source "$GROVE"
  [ -z "$(grove_member_at_cwd "$(_anchor_groups_json)" "$(_anchor_ws_json)" grove /repos/elsewhere workspace:34)" ]
  [ -z "$(grove_member_at_cwd '{}' '{}' grove /repos/grove workspace:34)" ]
}

# --- base resolution for new worktrees (issue #14) ---------------------------
# grove_resolve_base sets GROVE_BASE_ARGS (an array) and never hard-fails. The
# escape-hatch and no-origin paths need no network, so they're unit-testable.

@test "resolve_base: --base escape hatch wins, no fetch attempted" {
  set +eu
  source "$GROVE"
  # Run from a non-git temp dir: if it tried to fetch/detect it would error, but
  # the explicit base must short-circuit before any git call.
  cd "$BATS_TEST_TMPDIR"
  grove_resolve_base "@" ""
  [ "${#GROVE_BASE_ARGS[@]}" -eq 2 ]
  [ "${GROVE_BASE_ARGS[0]}" = "--base" ]
  [ "${GROVE_BASE_ARGS[1]}" = "@" ]
}

@test "resolve_base: no origin/HEAD → empty base args (graceful, lets wt default)" {
  set +eu
  source "$GROVE"
  local d; d="$BATS_TEST_TMPDIR/noremote"; mkdir -p "$d"
  git -C "$d" init -q
  cd "$d"
  grove_resolve_base "" ""               # no remote → origin/HEAD unset
  [ "${#GROVE_BASE_ARGS[@]}" -eq 0 ]
}

@test "resolve_base: --no-fetch branches from the local default without fetching" {
  set +eu
  source "$GROVE"
  local d; d="$BATS_TEST_TMPDIR/nofetch"; mkdir -p "$d"
  git -C "$d" init -q -b main
  git -C "$d" config user.email t@t; git -C "$d" config user.name t
  git -C "$d" commit -q --allow-empty -m init
  # Point origin at a bare clone and set origin/HEAD, so def resolves to 'main'.
  local bare; bare="$BATS_TEST_TMPDIR/nofetch.git"; git init -q --bare "$bare"
  git -C "$d" remote add origin "$bare"; git -C "$d" push -q origin main
  git -C "$d" remote set-head origin main
  cd "$d"
  grove_resolve_base "" "1"              # --no-fetch
  [ "${GROVE_BASE_ARGS[0]}" = "--base" ]
  [ "${GROVE_BASE_ARGS[1]}" = "main" ]   # local ref, not origin/main
}

@test "resolve_style: .grove.local.json color overrides committed .grove.json" {
  set +eu
  source "$GROVE"
  local d; d="$BATS_TEST_TMPDIR/styleover"; mkdir -p "$d"
  printf '%s\n' '{ "color": "#111111" }' > "$d/.grove.json"
  printf '%s\n' '{ "color": "#999999" }' > "$d/.grove.local.json"
  grove_resolve_style "styleover" "$d"
  [ "$STYLE_COLOR" = "#999999" ]
}

# ---- sync.paths (untracked files carried into worktrees) --------------------

# A main checkout + a worktree-shaped sibling dir, with sync.paths configured on
# the source side (grove_config_load reads whichever root it's given).
_sync_fixture() {
  SRC="$BATS_TEST_TMPDIR/sync-main"; DST="$BATS_TEST_TMPDIR/sync-wt"
  mkdir -p "$SRC" "$DST"
  git -C "$SRC" init -q -b main
  printf '%s\n' '.env' '.env.local' 'cfg/' > "$SRC/.gitignore"
  git -C "$SRC" add .gitignore
  git -C "$SRC" -c user.email=t@t -c user.name=t commit -qm init
  printf '%s\n' '{ "sync": { "paths": [".env", ".env.local", "cfg/keys"] } }' > "$SRC/.grove.json"
  grove_config_load "$SRC"; grove_sync_resolve_paths "$SRC"
}

@test "sync_path_ok: rejects absolute paths and .. escapes" {
  set +eu
  source "$GROVE"
  grove_sync_path_ok ".env"
  grove_sync_path_ok "cfg/keys/id"
  ! grove_sync_path_ok ""
  ! grove_sync_path_ok "/etc/passwd"
  ! grove_sync_path_ok "../outside"
  ! grove_sync_path_ok "cfg/../../outside"
}

@test "sync_copy: copies files and dirs, creating missing parents" {
  set +eu
  source "$GROVE"
  _sync_fixture
  printf 'SECRET=1\n' > "$SRC/.env"
  mkdir -p "$SRC/cfg/keys"; printf 'k\n' > "$SRC/cfg/keys/id"
  grove_sync_copy "$SRC" "$DST"
  [ "$(cat "$DST/.env")" = "SECRET=1" ]
  [ "$(cat "$DST/cfg/keys/id")" = "k" ]
}

@test "sync_copy: never overwrites an existing destination" {
  set +eu
  source "$GROVE"
  _sync_fixture
  printf 'FROM_MAIN\n' > "$SRC/.env"
  printf 'MINE\n'      > "$DST/.env"
  grove_sync_copy "$SRC" "$DST"
  [ "$(cat "$DST/.env")" = "MINE" ]
}

@test "sync_copy: skips a path that isn't gitignored (it would dirty the worktree)" {
  set +eu
  source "$GROVE"
  _sync_fixture
  printf '%s\n' '{ "sync": { "paths": ["loose.txt"] } }' > "$SRC/.grove.json"
  grove_config_load "$SRC"; grove_sync_resolve_paths "$SRC"
  printf 'LOOSE\n' > "$SRC/loose.txt"        # untracked, but not ignored either
  run grove_sync_copy "$SRC" "$DST"
  [ "$status" -eq 0 ]
  [ ! -e "$DST/loose.txt" ]
  [[ "$output" == *"not gitignored"* ]]
}

@test "sync_copy: skips a tracked path (git already carries it)" {
  set +eu
  source "$GROVE"
  _sync_fixture
  printf 'TRACKED\n' > "$SRC/.env"
  git -C "$SRC" add -f .env
  git -C "$SRC" -c user.email=t@t -c user.name=t commit -qm env
  grove_sync_copy "$SRC" "$DST" 2>/dev/null
  [ ! -e "$DST/.env" ]
}

@test "sync_copy: an absent source is skipped, not fatal" {
  set +eu
  source "$GROVE"
  _sync_fixture
  printf 'X=1\n' > "$SRC/.env"          # .env.local and cfg/keys never created
  run grove_sync_copy "$SRC" "$DST"
  [ "$status" -eq 0 ]
  [ "$(cat "$DST/.env")" = "X=1" ]
}

@test "sync_check: identical copies pass" {
  set +eu
  source "$GROVE"
  _sync_fixture
  printf 'A=1\n' > "$SRC/.env"; printf 'A=1\n' > "$DST/.env"
  run grove_sync_check "$SRC" "$DST"
  [ "$status" -eq 0 ]
}

@test "sync_check --unmask: a differing copy fails and diffs the change" {
  set +eu
  source "$GROVE"
  _sync_fixture
  printf 'A=1\n' > "$SRC/.env"; printf 'A=2\n' > "$DST/.env"
  run grove_sync_check "$SRC" "$DST" "" 1
  [ "$status" -eq 1 ]
  [[ "$output" == *".env differs"* ]]
  [[ "$output" == *"-A=1"* ]]
  [[ "$output" == *"+A=2"* ]]
  [[ "$output" != *"diff --git"* ]]     # git's file headers are stripped
}

@test "sync_check: quiet mode reports the path without the diff" {
  set +eu
  source "$GROVE"
  _sync_fixture
  printf 'A=1\n' > "$SRC/.env"; printf 'A=2\n' > "$DST/.env"
  run grove_sync_check "$SRC" "$DST" 1
  [ "$status" -eq 1 ]
  [[ "$output" == *".env differs"* ]]
  [[ "$output" != *"+A=2"* ]]
}

@test "sync_check: a file only in the worktree is divergence (nothing to fall back on)" {
  set +eu
  source "$GROVE"
  _sync_fixture
  printf 'ONLY_HERE\n' > "$DST/.env"
  run grove_sync_check "$SRC" "$DST"
  [ "$status" -eq 1 ]
  [[ "$output" == *"exists in the worktree but not in the main checkout"* ]]
}

@test "sync_check: a path missing from the worktree is not divergence" {
  set +eu
  source "$GROVE"
  _sync_fixture
  printf 'A=1\n' > "$SRC/.env"          # never copied into DST
  run grove_sync_check "$SRC" "$DST"
  [ "$status" -eq 0 ]
}

@test "sync_check: no sync.paths configured → nothing to check" {
  set +eu
  source "$GROVE"
  GROVE_CONFIG_JSON='{}'
  run grove_sync_check "$BATS_TEST_TMPDIR" "$BATS_TEST_TMPDIR"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

# ---- grove sync (the sync.paths verb) ---------------------------------------

@test "sync -h prints the subcommands" {
  run "$GROVE" sync -h
  [ "$status" -eq 0 ]
  [[ "$output" == *"list|check [--unmask]|add"* ]]
}

@test "sync rejects an unknown subcommand" {
  run "$GROVE" sync frobnicate
  [ "$status" -ne 0 ]
  [[ "$output" == *"unknown subcommand"* ]]
}

@test "sync_list: flags misconfigured paths and returns 1; divergence does not" {
  set +eu
  source "$GROVE"
  _sync_fixture
  printf '%s\n' '{ "sync": { "paths": [".env", "loose.txt", ".gitignore", "gone"] } }' > "$SRC/.grove.json"
  grove_config_load "$SRC"; grove_sync_resolve_paths "$SRC"
  printf 'A=1\n' > "$SRC/.env"; printf 'A=2\n' > "$DST/.env"
  printf 'L\n'   > "$SRC/loose.txt"                    # untracked but not ignored
  run grove_sync_list "$SRC" "$DST"
  [ "$status" -eq 1 ]                                  # .gitignore/loose.txt are config errors
  [[ "$output" == *"differs from the main checkout"* ]] # .env — a state, not an error
  [[ "$output" == *"not gitignored"* ]]
  [[ "$output" == *"tracked by git"* ]]
  [[ "$output" == *"absent from the main checkout"* ]]
}

@test "sync_list: an in-sync path reads as in sync; no dst → plain ok" {
  set +eu
  source "$GROVE"
  _sync_fixture
  printf 'A=1\n' > "$SRC/.env"; printf 'A=1\n' > "$DST/.env"
  printf '%s\n' '{ "sync": { "paths": [".env"] } }' > "$SRC/.grove.json"
  grove_config_load "$SRC"; grove_sync_resolve_paths "$SRC"
  run grove_sync_list "$SRC" "$DST"
  [ "$status" -eq 0 ]
  [[ "$output" == *"in sync"* ]]
  run grove_sync_list "$SRC"          # no worktree side → config status only
  [ "$status" -eq 0 ]
  [[ "$output" != *"in sync"* ]]
}

@test "sync_write: add appends, dedupes, and preserves other keys" {
  set +eu
  source "$GROVE"
  _sync_fixture
  printf '%s\n' '{ "color": "#123456", "sync": { "paths": [".env"] } }' > "$SRC/.grove.json"
  grove_config_load "$SRC"; grove_sync_resolve_paths "$SRC"
  grove_sync_write "$SRC" "" add ".env.local" ".env"
  [ "$(jq -r '.color' "$SRC/.grove.json")" = "#123456" ]
  [ "$(jq -c '.sync.paths' "$SRC/.grove.json")" = '[".env",".env.local"]' ]
}

@test "sync_write: rm drops entries, and emptying the list drops the key" {
  set +eu
  source "$GROVE"
  _sync_fixture
  printf '%s\n' '{ "color": "#123456", "sync": { "paths": [".env", ".env.local"] } }' > "$SRC/.grove.json"
  grove_config_load "$SRC"; grove_sync_resolve_paths "$SRC"
  grove_sync_write "$SRC" "" rm ".env.local"
  [ "$(jq -c '.sync.paths' "$SRC/.grove.json")" = '[".env"]' ]
  grove_sync_write "$SRC" "" rm ".env"
  [ "$(jq -r 'has("sync")' "$SRC/.grove.json")" = "false" ]
  [ "$(jq -r '.color' "$SRC/.grove.json")" = "#123456" ]
}

@test "sync_write: --local carries the effective list forward (arrays replace)" {
  set +eu
  source "$GROVE"
  _sync_fixture
  printf '%s\n' '{ "sync": { "paths": [".env", ".env.local"] } }' > "$SRC/.grove.json"
  grove_config_load "$SRC"; grove_sync_resolve_paths "$SRC"
  grove_sync_write "$SRC" 1 add "mine.txt"
  # The local layer must restate the committed paths — jq's `*` replaces arrays,
  # so a one-element local list would silently supersede the shared one.
  [ "$(jq -c '.sync.paths' "$SRC/.grove.local.json")" = '[".env",".env.local","mine.txt"]' ]
  [ "$(jq -c '.sync.paths' "$SRC/.grove.json")" = '[".env",".env.local"]' ]
}

# ---- the review's failure modes (regression tests) --------------------------

@test "sync_differs: status comes from git, not from whether a diff printed" {
  set +eu
  source "$GROVE"
  local d; d="$BATS_TEST_TMPDIR/differs"; mkdir -p "$d/a" "$d/b"
  printf 'A=1\n' > "$d/a/.env"; printf 'A=1\n' > "$d/b/.env"
  run grove_sync_differs "$d/a/.env" "$d/b/.env"
  [ "$status" -eq 0 ]                          # identical
  printf 'A=2\n' > "$d/b/.env"
  run grove_sync_differs "$d/a/.env" "$d/b/.env"
  [ "$status" -eq 1 ]                          # plain difference
  # A type change: git reports a difference but prints NOTHING. Deciding from
  # output emptiness would call this "in sync" and let grove rm delete it.
  rm -f "$d/b/.env"; mkdir "$d/b/.env"; printf 's\n' > "$d/b/.env/inner"
  run grove_sync_differs "$d/a/.env" "$d/b/.env"
  [ "$status" -eq 1 ]
}

@test "sync_differs: an unreadable file is 'could not compare', never 'same'" {
  [ "$(id -u)" != 0 ] || skip "root reads everything"
  set +eu
  source "$GROVE"
  local d; d="$BATS_TEST_TMPDIR/unreadable"; mkdir -p "$d/a" "$d/b"
  printf 'A=1\n' > "$d/a/.env"; printf 'A=2\n' > "$d/b/.env"; chmod 000 "$d/b/.env"
  run grove_sync_differs "$d/a/.env" "$d/b/.env"
  chmod 644 "$d/b/.env"
  [ "$status" -eq 2 ]
}

@test "sync_check: a textconv diff driver cannot make two files look identical" {
  set +eu
  source "$GROVE"
  _sync_fixture
  # A redacting driver collapses both sides to the same text — the guard must
  # still see a difference, because it asks git for a verdict, not for output.
  printf '.env diff=redact\n' > "$SRC/.gitattributes"
  git -C "$SRC" config diff.redact.textconv 'echo REDACTED'
  printf '%s\n' '{ "sync": { "paths": [".env"] } }' > "$SRC/.grove.json"
  grove_config_load "$SRC"; grove_sync_resolve_paths "$SRC"
  printf 'A=1\n' > "$SRC/.env"; printf 'A=2\n' > "$DST/.env"
  run grove_sync_check "$SRC" "$DST"
  [ "$status" -eq 1 ]
}

@test "sync_check and sync_list agree on divergence (they share one comparison)" {
  set +eu
  source "$GROVE"
  _sync_fixture
  printf '%s\n' '{ "sync": { "paths": [".env"] } }' > "$SRC/.grove.json"
  grove_config_load "$SRC"; grove_sync_resolve_paths "$SRC"
  printf 'A=1\n' > "$SRC/.env"
  local variant
  for variant in same differ type; do
    rm -rf "$DST/.env"
    case "$variant" in
      same)   printf 'A=1\n' > "$DST/.env" ;;
      differ) printf 'A=2\n' > "$DST/.env" ;;
      type)   mkdir "$DST/.env"; printf 's\n' > "$DST/.env/inner" ;;
    esac
    run grove_sync_check "$SRC" "$DST" 1
    local check_said="$status"
    run grove_sync_list "$SRC" "$DST"
    if [ "$variant" = same ]; then
      [ "$check_said" -eq 0 ]; [[ "$output" == *"in sync"* ]]
    else
      [ "$check_said" -eq 1 ]; [[ "$output" == *"differs"* ]]
    fi
  done
}

@test "sync_check: a directory path names each differing file in the diff" {
  set +eu
  source "$GROVE"
  _sync_fixture
  printf '%s\n' '{ "sync": { "paths": ["cfg"] } }' > "$SRC/.grove.json"
  grove_config_load "$SRC"; grove_sync_resolve_paths "$SRC"
  mkdir -p "$SRC/cfg" "$DST/cfg"
  printf 'a=1\n' > "$SRC/cfg/a"; printf 'a=2\n' > "$DST/cfg/a"
  printf 'c=1\n' > "$DST/cfg/c"
  run grove_sync_check "$SRC" "$DST"
  [ "$status" -eq 1 ]
  [[ "$output" == *"a:"* ]]                   # per-file labels, not anonymous hunks
  [[ "$output" == *"c:"* ]]
  [[ "$output" != *"$SRC"* ]]                 # and no absolute paths leaked
}

@test "sync_write: add without --local does not promote local-layer paths" {
  set +eu
  source "$GROVE"
  _sync_fixture
  printf '%s\n' '{ "color": "#112233", "sync": { "paths": [".env"] } }' > "$SRC/.grove.json"
  printf '%s\n' '{ "sync": { "paths": [".env", "personal.key"] } }' > "$SRC/.grove.local.json"
  grove_config_load "$SRC"; grove_sync_resolve_paths "$SRC"
  grove_sync_write "$SRC" "" add ".env.test"
  # personal.key is deliberately personal — writing the committed file must not
  # carry it upward into the layer everyone shares.
  [ "$(jq -c '.sync.paths' "$SRC/.grove.json")" = '[".env",".env.test"]' ]
  [ "$(jq -r '.color' "$SRC/.grove.json")" = "#112233" ]
}

@test "sync_write: warns when a higher layer shadows the write (rm is a no-op)" {
  set +eu
  source "$GROVE"
  _sync_fixture
  printf '%s\n' '{ "sync": { "paths": [".env"] } }' > "$SRC/.grove.json"
  printf '%s\n' '{ "sync": { "paths": [".env"] } }' > "$SRC/.grove.local.json"
  grove_config_load "$SRC"; grove_sync_resolve_paths "$SRC"
  run grove_sync_write "$SRC" "" rm ".env"
  [[ "$output" == *"no effect on the resolved config"* ]]
}

@test "sync_write: refuses to overwrite a malformed target file" {
  set +eu
  source "$GROVE"
  _sync_fixture
  printf '%s\n' '{ "color": "#112233",}' > "$SRC/.grove.json"   # trailing comma
  run grove_sync_write "$SRC" "" add ".env"
  [ "$status" -ne 0 ]
  [[ "$output" == *"not valid JSON"* ]]
  [[ "$(cat "$SRC/.grove.json")" == *'"#112233"'* ]]            # left intact
}

@test "config_get_array: a wrong-typed key degrades to empty, no jq crash" {
  set +eu
  source "$GROVE"
  GROVE_CONFIG_JSON='{"sync":"oops"}'
  run grove_config_get_array "sync.paths"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "sync_path_ok: rejects a leading dash (it would parse as an option)" {
  set +eu
  source "$GROVE"
  ! grove_sync_path_ok "-rf"
  ! grove_sync_path_ok "--local"
}

@test "sync: check/list reject stray arguments instead of ignoring them" {
  run "$GROVE" sync list stray
  [ "$status" -ne 0 ]
  [[ "$output" == *"unexpected argument"* ]]
}

@test "sync_resolve_paths: unions every root, dedupes, preserves GROVE_CONFIG_JSON" {
  set +eu
  source "$GROVE"
  local d; d="$BATS_TEST_TMPDIR/union"; mkdir -p "$d/main" "$d/wt"
  printf '%s\n' '{ "color": "#111111", "sync": { "paths": [".env", "shared"] } }' > "$d/main/.grove.json"
  printf '%s\n' '{ "sync": { "paths": ["personal"] } }' > "$d/main/.grove.local.json"
  printf '%s\n' '{ "sync": { "paths": ["shared", "branch-only"] } }' > "$d/wt/.grove.json"
  grove_config_load "$d/wt"
  local before="$GROVE_CONFIG_JSON"
  grove_sync_resolve_paths "$d/wt" "$d/main"
  # main's effective list is just "personal": its .grove.local.json *replaces*
  # the committed array (jq's `*`), which is why grove_sync_write carries the
  # effective list forward. The union is of effective lists, one per root.
  [ "${GROVE_SYNC_PATHS[*]}" = "shared branch-only personal" ]
  [ "$GROVE_CONFIG_JSON" = "$before" ]     # callers still need their own root's config
}

@test "sync_resolve_paths: the gitignored personal layer survives a worktree root" {
  set +eu
  source "$GROVE"
  # .grove.local.json is gitignored, so it can only ever exist in the main
  # checkout — a worktree-only root would silently resolve to no paths at all,
  # disabling the teardown guard for exactly the 'sync add --local' workflow.
  local d; d="$BATS_TEST_TMPDIR/localonly"; mkdir -p "$d/main" "$d/wt"
  printf '%s\n' '{ "sync": { "paths": [".env"] } }' > "$d/main/.grove.local.json"
  grove_sync_resolve_paths "$d/wt"
  [ "${#GROVE_SYNC_PATHS[@]}" -eq 0 ]      # worktree alone sees nothing…
  grove_sync_resolve_paths "$d/wt" "$d/main"
  [ "${GROVE_SYNC_PATHS[*]}" = ".env" ]    # …the union still finds it
}

@test "sync_check: a mode-only change is reported as a mode change" {
  set +eu
  source "$GROVE"
  _sync_fixture
  # Non-dotenv content: two dotenv files with the same keys and values read as
  # in sync whatever their mode (the guard asks about secrets, not bits).
  printf 'hello\n' > "$SRC/.env"; printf 'hello\n' > "$DST/.env"; chmod +x "$DST/.env"
  run grove_sync_check "$SRC" "$DST" "" 1
  chmod 644 "$DST/.env"
  [ "$status" -eq 1 ]
  [[ "$output" == *"mode changed"* ]]
  [[ "$output" != *"not the same kind of file"* ]]   # the old, factually wrong message
}

@test "sync_check runs correctly under the script's own set -euo pipefail" {
  # Sourcing into a CHILD shell keeps errexit/nounset/pipefail active, which
  # sourcing into the test's own shell cannot (bats needs them off).
  local d; d="$BATS_TEST_TMPDIR/strict"; mkdir -p "$d/main" "$d/wt"
  git -C "$d/main" init -q -b main
  printf '.env\n' > "$d/main/.gitignore"
  git -C "$d/main" add .gitignore
  git -C "$d/main" -c user.email=t@t -c user.name=t commit -qm init
  printf '%s\n' '{ "sync": { "paths": [".env"] } }' > "$d/main/.grove.json"
  seq 1 100 > "$d/main/.env"; seq 101 200 > "$d/wt/.env"     # >40 lines: truncation path
  GROVE="$GROVE" MAIN="$d/main" WT="$d/wt" run bash -c '
    source "$GROVE"
    set -o | grep -qE "^errexit[[:space:]]+on" || { echo "errexit off"; exit 9; }
    grove_sync_resolve_paths "$MAIN"
    rc=0; grove_sync_check "$MAIN" "$WT" || rc=$?
    echo "RC=$rc"'
  [[ "$output" == *"RC=1"* ]]
  [[ "$output" == *"diff truncated"* ]]
  [[ "$output" != *"errexit off"* ]]
}

# ---- bidirectional gap-fill + dotenv merge (issue #34) ----------------------

# A real main checkout + a real linked worktree. Both sides must be inside a git
# repo, because the copy consults `check-ignore` on the *receiving* side too.
_pair_fixture() {
  SRC="$BATS_TEST_TMPDIR/pair-main"; DST="$BATS_TEST_TMPDIR/pair-wt"
  mkdir -p "$SRC"
  git -C "$SRC" init -q -b main
  printf '%s\n' '.env' '.env.local' 'cfg/' '*.bin' 'proj/' > "$SRC/.gitignore"
  git -C "$SRC" add .gitignore
  git -C "$SRC" -c user.email=t@t -c user.name=t commit -qm init
  git -C "$SRC" -c user.email=t@t -c user.name=t worktree add -q -b feat "$DST"
  printf '%s\n' '{ "sync": { "paths": [".env"] } }' > "$SRC/.grove.json"
  grove_config_load "$SRC"; grove_sync_resolve_paths "$SRC"
}

_pair_paths() {   # reconfigure the fixture's sync.paths without rebuilding it
  local json; json=$(printf '"%s",' "$@"); json="[${json%,}]"
  printf '{ "sync": { "paths": %s } }\n' "$json" > "$SRC/.grove.json"
  grove_config_load "$SRC"; grove_sync_resolve_paths "$SRC"
}

@test "sync_exchange: a path only in the worktree seeds the main checkout" {
  set +eu
  source "$GROVE"
  _pair_fixture
  printf 'BORN_HERE=1\n' > "$DST/.env"
  run grove_sync_exchange "$SRC" "$DST"
  [ "$status" -eq 0 ]
  [[ "$output" == *"seeded the main checkout from this worktree"* ]]
  [ "$(cat "$SRC/.env")" = "BORN_HERE=1" ]
  # …and the rm guard now passes, which was the whole point of #34.
  run grove_sync_check "$SRC" "$DST"
  [ "$status" -eq 0 ]
}

@test "sync_exchange: a main-only path is still copied into the worktree" {
  set +eu
  source "$GROVE"
  _pair_fixture
  printf 'FROM_MAIN=1\n' > "$SRC/.env"
  run grove_sync_exchange "$SRC" "$DST"
  [ "$status" -eq 0 ]
  [[ "$output" == *"synced from the main checkout"* ]]
  [ "$(cat "$DST/.env")" = "FROM_MAIN=1" ]
}

@test "sync_exchange: identical sides are a no-op" {
  set +eu
  source "$GROVE"
  _pair_fixture
  printf 'A=1\n' > "$SRC/.env"; printf 'A=1\n' > "$DST/.env"
  run grove_sync_exchange "$SRC" "$DST"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ "$(cat "$SRC/.env")" = "A=1" ]
  [ "$(cat "$DST/.env")" = "A=1" ]
}

@test "sync_exchange: absent from both sides is reported, not fatal" {
  set +eu
  source "$GROVE"
  _pair_fixture
  run grove_sync_exchange "$SRC" "$DST"
  [ "$status" -eq 0 ]
  [[ "$output" == *"present in neither checkout"* ]]
}

@test "sync_exchange: disjoint dotenv keys merge both ways" {
  set +eu
  source "$GROVE"
  _pair_fixture
  printf '# main\nA=1\n'   > "$SRC/.env"
  printf 'B=2\nexport C=3\n' > "$DST/.env"
  run grove_sync_exchange "$SRC" "$DST"
  [ "$status" -eq 0 ]
  [[ "$output" == *"merged dotenv keys"* ]]
  grep -qx 'A=1' "$DST/.env"
  grep -qx 'B=2' "$SRC/.env"
  grep -qx 'export C=3' "$SRC/.env"      # the verbatim line crosses, export and all
  grep -qx '# main' "$SRC/.env"          # each file keeps its own comments/order
  [ "$(head -n1 "$SRC/.env")" = "# main" ]
  # Both sides now hold the same keys, so the guard passes without byte equality.
  run grove_sync_check "$SRC" "$DST"
  [ "$status" -eq 0 ]
}

@test "sync_exchange: the same key with two values is a conflict — exit 1, nothing written" {
  set +eu
  source "$GROVE"
  _pair_fixture
  printf 'A=1\nONLY_MAIN=m\n' > "$SRC/.env"
  printf 'A=2\nONLY_WT=w\n'   > "$DST/.env"
  run grove_sync_exchange "$SRC" "$DST"
  [ "$status" -eq 1 ]
  [[ "$output" == *"sets these keys differently"* ]]
  [[ "$output" == *"A: differs (main 1 chars, worktree 1 chars)"* ]]
  [[ "$output" == *"values are not printed"* ]]
  [ "$(cat "$SRC/.env")" = "$(printf 'A=1\nONLY_MAIN=m')" ]   # untouched…
  [ "$(cat "$DST/.env")" = "$(printf 'A=2\nONLY_WT=w')" ]     # …on both sides
}

@test "sync_exchange: a conflict report leaks no value — not the conflicting one, not its neighbours" {
  set +eu
  source "$GROVE"
  _pair_fixture
  # The conflicting key sits *after* other lines, so a unified diff would carry a
  # neighbour into the hunk header as git's "function context".
  printf 'KEEP=shared-kept-value\nONLY_MAIN=main-only-value\nTOKEN=alphaalphaalpha\n' > "$SRC/.env"
  printf 'KEEP=shared-kept-value\nONLY_WT=wt-only-value\nTOKEN=beta\n'                > "$DST/.env"
  run grove_sync_exchange "$SRC" "$DST"
  [ "$status" -eq 1 ]
  [[ "$output" == *"TOKEN: differs (main 15 chars, worktree 4 chars)"* ]]
  [[ "$output" != *"alphaalphaalpha"* ]]     # the conflicting values
  [[ "$output" != *"beta"* ]]
  [[ "$output" != *"shared-kept-value"* ]]   # a line both sides agree on
  [[ "$output" != *"main-only-value"* ]]     # a line only one side has
  [[ "$output" != *"wt-only-value"* ]]
  [[ "$output" != *"@@"* ]]                  # no diff at all, so no hunk header
}

@test "sync_check: a hunk header never carries git's function context (a neighbouring secret)" {
  set +eu
  source "$GROVE"
  _sync_fixture
  printf 'A=1\nB=2\nC=3\nABS_TOKEN=neighbouring-secret\nD=4\n' > "$SRC/.env"
  printf 'A=1\nB=2\nC=3\nABS_TOKEN=neighbouring-secret\nD=5\n' > "$DST/.env"
  run grove_sync_check "$SRC" "$DST" "" 1        # --unmask: the real diff
  [ "$status" -eq 1 ]
  [[ "$output" == *"@@"* ]]                  # the header itself is still useful
  [[ "$output" == *"-D=4"* ]]                # the change is still shown
  [[ "$output" == *"+D=5"* ]]
  # The context line is legitimately in the body (git's 3 lines of context), but
  # it must not ALSO be pasted onto the @@ header, which is what git does by
  # default and what made it leak into one-line summaries.
  [ "$(printf '%s\n' "$output" | grep -c 'neighbouring-secret')" -eq 1 ]
  [[ "$(printf '%s\n' "$output" | grep '@@')" != *"neighbouring-secret"* ]]
}

@test "sync_exchange: a conflicting path doesn't stop the other paths" {
  set +eu
  source "$GROVE"
  _pair_fixture
  _pair_paths ".env" ".env.local"
  printf 'A=1\n' > "$SRC/.env"; printf 'A=2\n' > "$DST/.env"
  printf 'LATER=1\n' > "$DST/.env.local"
  run grove_sync_exchange "$SRC" "$DST"
  [ "$status" -eq 1 ]
  [ "$(cat "$SRC/.env.local")" = "LATER=1" ]        # the innocent path still synced
}

@test "sync_exchange: a non-dotenv divergence is left alone with a warning" {
  set +eu
  source "$GROVE"
  _pair_fixture
  printf '{ "a": 1 }\n' > "$SRC/.env"
  printf '{ "a": 2 }\n' > "$DST/.env"
  run grove_sync_exchange "$SRC" "$DST"
  [ "$status" -eq 0 ]
  [[ "$output" == *"aren't dotenv"* ]]
  [[ "$output" == *"grove sync check"* ]]
  [ "$(cat "$SRC/.env")" = '{ "a": 1 }' ]
}

@test "sync_exchange: a directory path is filled per entry, in both directions" {
  set +eu
  source "$GROVE"
  _pair_fixture
  _pair_paths "cfg"
  mkdir -p "$SRC/cfg/keys" "$DST/cfg"
  printf 'm\n' > "$SRC/cfg/keys/from-main"
  printf 'w\n' > "$DST/cfg/from-wt"
  run grove_sync_exchange "$SRC" "$DST"
  [ "$status" -eq 0 ]
  [ "$(cat "$DST/cfg/keys/from-main")" = "m" ]      # nested parents created
  [ "$(cat "$SRC/cfg/from-wt")" = "w" ]
}

@test "sync_exchange: a receiving side whose parent directory is missing" {
  set +eu
  source "$GROVE"
  _pair_fixture
  _pair_paths "proj/deep/.env"
  mkdir -p "$DST/proj/deep"; printf 'K=v\n' > "$DST/proj/deep/.env"
  run grove_sync_exchange "$SRC" "$DST"
  [ "$status" -eq 0 ]
  [ "$(cat "$SRC/proj/deep/.env")" = "K=v" ]
}

@test "sync_exchange: a path that isn't gitignored on the receiving side is skipped" {
  set +eu
  source "$GROVE"
  _pair_fixture
  _pair_paths "loose.txt"
  printf 'LOOSE=1\n' > "$DST/loose.txt"             # untracked, but not ignored
  run grove_sync_exchange "$SRC" "$DST"
  [ "$status" -eq 0 ]
  [[ "$output" == *"not gitignored"* ]]
  [ ! -e "$SRC/loose.txt" ]
}

@test "sync_exchange: a symlink is copied, never merged" {
  set +eu
  source "$GROVE"
  _pair_fixture
  printf 'S=1\n' > "$BATS_TEST_TMPDIR/shared.env"
  ln -s "$BATS_TEST_TMPDIR/shared.env" "$DST/.env"
  run grove_sync_exchange "$SRC" "$DST"
  [ "$status" -eq 0 ]
  [ -L "$SRC/.env" ]
  [ "$(cat "$SRC/.env")" = "S=1" ]
}

# ---- the dotenv parser/merger itself ----------------------------------------

@test "dotenv_scan: accepts comments, blanks, export and CRLF; rejects the rest" {
  set +eu
  source "$GROVE"
  local f="$BATS_TEST_TMPDIR/e"
  printf '# c\n\n  export A=1\nB = 2\n' > "$f"
  grove_dotenv_scan "$f"
  [ "${GROVE_DOTENV_VAL[A]}" = "1" ]
  [ "${GROVE_DOTENV_VAL[B]}" = "2" ]
  printf 'A=1\r\nB=2\r\n' > "$f"                    # CRLF
  grove_dotenv_scan "$f"
  [ "${GROVE_DOTENV_VAL[A]}" = "1" ]
  [ "${GROVE_DOTENV_LINE[A]}" = "A=1" ]             # the CR never crosses over
  printf 'A=1\nnot a dotenv line\n' > "$f"
  ! grove_dotenv_scan "$f"
  printf 'A="multi\nline"\n' > "$f"                 # multi-line values: not ours
  ! grove_dotenv_scan "$f"
  printf 'A=1\n' > "$f"; printf '\000' >> "$f"      # binary
  ! grove_dotenv_scan "$f"
  ln -s "$f" "$BATS_TEST_TMPDIR/link.env"
  ! grove_dotenv_scan "$BATS_TEST_TMPDIR/link.env"
  : > "$f"                                          # empty file parses, no keys
  grove_dotenv_scan "$f"
  [ "${#GROVE_DOTENV_KEYS[@]}" -eq 0 ]
}

@test "dotenv_norm: quoting and surrounding space don't make a value different" {
  set +eu
  source "$GROVE"
  [ "$(grove_dotenv_norm 'foo')" = "foo" ]
  [ "$(grove_dotenv_norm '"foo"')" = "foo" ]
  [ "$(grove_dotenv_norm "'foo'")" = "foo" ]
  [ "$(grove_dotenv_norm '  foo  ')" = "foo" ]
  [ "$(grove_dotenv_norm '"a=b#c"')" = 'a=b#c' ]    # = and # inside quotes survive
  [ "$(grove_dotenv_norm '"')" = '"' ]              # a lone quote isn't a pair
}

@test "dotenv_merge: same value written two ways is not a conflict" {
  set +eu
  source "$GROVE"
  local a="$BATS_TEST_TMPDIR/a" b="$BATS_TEST_TMPDIR/b"
  printf 'A=foo\nM=1\n' > "$a"
  printf 'A="foo"\nW=2\n' > "$b"
  grove_dotenv_merge "$a" "$b"
  grep -qx 'W=2' "$a"
  grep -qx 'M=1' "$b"
  [ "$(grep -c '^A=' "$a")" -eq 1 ]                 # the shared key isn't duplicated
  [ "$(grep -c '^A=' "$b")" -eq 1 ]
}

@test "dotenv_merge: a file with no trailing newline gains one before the append" {
  set +eu
  source "$GROVE"
  local a="$BATS_TEST_TMPDIR/a" b="$BATS_TEST_TMPDIR/b"
  printf 'A=1' > "$a"                               # no final newline
  printf 'B=2\n' > "$b"
  grove_dotenv_merge "$a" "$b"
  grep -qx 'A=1' "$a"
  grep -qx 'B=2' "$a"
  [ "$(wc -l < "$a")" -eq 2 ]
}

@test "dotenv_merge: a duplicated key takes its last value, like a loader would" {
  set +eu
  source "$GROVE"
  local a="$BATS_TEST_TMPDIR/a" b="$BATS_TEST_TMPDIR/b"
  printf 'A=1\nA=2\n' > "$a"
  printf 'A=2\n' > "$b"
  grove_dotenv_merge "$a" "$b"                      # last-wins ⇒ no conflict
  [ "$(cat "$b")" = "A=2" ]
}

@test "sync_differs: dotenv files equal up to comments and order read as in sync" {
  set +eu
  source "$GROVE"
  local a="$BATS_TEST_TMPDIR/a" b="$BATS_TEST_TMPDIR/b"
  printf '# mine\nA=1\nB=2\n' > "$a"
  printf 'B="2"\nA=1\n'       > "$b"
  grove_sync_differs "$a" "$b"                      # 0 — same keys, same values
  printf 'B=3\nA=1\n' > "$b"
  ! grove_sync_differs "$a" "$b"                    # a changed value still differs
  printf 'A=1\n' > "$b"
  ! grove_sync_differs "$a" "$b"                    # a missing key still differs
}

# ---- the verb, end to end ---------------------------------------------------

@test "sync add: seeds the main checkout from this worktree immediately" {
  set +eu
  source "$GROVE"
  _pair_fixture
  rm -f "$SRC/.grove.json"
  printf 'BORN_HERE=1\n' > "$DST/.env"
  run bash -c "cd '$DST' && XDG_CONFIG_HOME='$XDG_CONFIG_HOME' '$GROVE' sync add .env"
  [ "$status" -eq 0 ]
  [[ "$output" == *"seeded the main checkout from this worktree"* ]]
  [ "$(cat "$SRC/.env")" = "BORN_HERE=1" ]
  [ "$(jq -c '.sync.paths' "$DST/.grove.json")" = '[".env"]' ]
}

@test "sync: bare sync from the main checkout still refuses" {
  set +eu
  source "$GROVE"
  _pair_fixture
  run bash -c "cd '$SRC' && XDG_CONFIG_HOME='$XDG_CONFIG_HOME' '$GROVE' sync"
  [ "$status" -ne 0 ]
  [[ "$output" == *"not the main checkout"* ]]
}

@test "sync: a conflict exits 1 from the command, not just the helper" {
  set +eu
  source "$GROVE"
  _pair_fixture
  printf 'A=1\n' > "$SRC/.env"; printf 'A=2\n' > "$DST/.env"
  run bash -c "cd '$DST' && XDG_CONFIG_HOME='$XDG_CONFIG_HOME' '$GROVE' sync"
  [ "$status" -eq 1 ]
  [[ "$output" == *"sync incomplete"* ]]
}

@test "sync_exchange: a directory entry whose name contains a newline is one entry" {
  set +eu
  source "$GROVE"
  _pair_fixture
  _pair_paths "cfg"
  mkdir -p "$SRC/cfg" "$DST/cfg"
  printf 'x\n' > "$SRC/cfg/$(printf 'we\nird')"
  run grove_sync_exchange "$SRC" "$DST"
  [ "$status" -eq 0 ]
  [ "$(cat "$DST/cfg/$(printf 'we\nird')")" = "x" ]
  [[ "$output" != *"present in neither"* ]]     # no phantom half-entries
}

@test "sync_exchange: a path git tracks on the receiving side is never resurrected" {
  set +eu
  source "$GROVE"
  _pair_fixture
  _pair_paths ".env"
  printf 'TRACKED=1\n' > "$SRC/.env"
  git -C "$SRC" add -f .env
  git -C "$SRC" -c user.email=t@t -c user.name=t commit -qm env
  rm -f "$SRC/.env"                              # tracked in main, absent on disk
  printf 'MINE=1\n' > "$DST/.env"
  run grove_sync_exchange "$SRC" "$DST"
  [ "$status" -eq 0 ]
  [[ "$output" == *"tracked by git"* ]]
  [ ! -e "$SRC/.env" ]
}

# ---- empty placeholders (#36) -----------------------------------------------

@test "sync_exchange: an empty placeholder in main is filled from the worktree (#36)" {
  set +eu
  source "$GROVE"
  _pair_fixture
  printf '# keys\nA=1\nDEEPINFRA_API_KEY=\nB=2\n' > "$SRC/.env"
  printf 'A=1\nDEEPINFRA_API_KEY=abcdefghijklmnopqrstuvwxyz012345\nB=2\n' > "$DST/.env"
  run grove_sync_exchange "$SRC" "$DST"
  [ "$status" -eq 0 ]
  [[ "$output" == *"filled empty placeholders in the main checkout"* ]]
  [[ "$output" == *"DEEPINFRA_API_KEY (.env)"* ]]
  [[ "$output" != *"abcdefghijklmnopqrstuvwxyz012345"* ]]     # the value travelled, it wasn't printed
  [[ "$output" != *"differs"* ]]
  # Filled in place: same position, the comment above it kept, nothing appended.
  [ "$(cat "$SRC/.env")" = "$(printf '# keys\nA=1\nDEEPINFRA_API_KEY=abcdefghijklmnopqrstuvwxyz012345\nB=2')" ]
  [ "$(cat "$DST/.env")" = "$(printf 'A=1\nDEEPINFRA_API_KEY=abcdefghijklmnopqrstuvwxyz012345\nB=2')" ]
  run grove_sync_check "$SRC" "$DST"                            # and the guard now passes
  [ "$status" -eq 0 ]
}

@test "sync_exchange: an empty placeholder in the worktree is filled from main (#36)" {
  set +eu
  source "$GROVE"
  _pair_fixture
  printf 'TOKEN=real-token-value\n' > "$SRC/.env"
  printf 'TOKEN=\nEXTRA=1\n' > "$DST/.env"
  run grove_sync_exchange "$SRC" "$DST"
  [ "$status" -eq 0 ]
  [[ "$output" == *"filled empty placeholders in this worktree"* ]]
  [[ "$output" == *"TOKEN (.env)"* ]]
  [[ "$output" != *"real-token-value"* ]]
  [ "$(cat "$DST/.env")" = "$(printf 'TOKEN=real-token-value\nEXTRA=1')" ]
  [ "$(cat "$SRC/.env")" = "$(printf 'TOKEN=real-token-value\nEXTRA=1')" ]   # the disjoint key still merged
}

@test "sync_exchange: a quotes-only placeholder (\"\" / '') is empty too (#36)" {
  set +eu
  source "$GROVE"
  _pair_fixture
  printf 'A=""\nB='"''"'\n' > "$SRC/.env"
  printf 'A=aaa\nB=bbb\n'   > "$DST/.env"
  run grove_sync_exchange "$SRC" "$DST"
  [ "$status" -eq 0 ]
  [ "$(cat "$SRC/.env")" = "$(printf 'A=aaa\nB=bbb')" ]
}

@test "sync_exchange: two different non-empty values are still a conflict (#36)" {
  set +eu
  source "$GROVE"
  _pair_fixture
  printf 'A=one\nP=\n' > "$SRC/.env"
  printf 'A=two\nP=filled\n' > "$DST/.env"
  run grove_sync_exchange "$SRC" "$DST"
  [ "$status" -eq 1 ]
  [[ "$output" == *"A: differs (main 3 chars, worktree 3 chars)"* ]]
  [[ "$output" != *"filled empty placeholders"* ]]
  [ "$(cat "$SRC/.env")" = "$(printf 'A=one\nP=')" ]          # a conflict writes nothing, not even the fill
  [ "$(cat "$DST/.env")" = "$(printf 'A=two\nP=filled')" ]
}

@test "dotenv_merge: placeholder edge cases — export kept, CRLF kept, both-empty untouched, trailing comment is not a value" {
  set +eu
  source "$GROVE"
  local a="$BATS_TEST_TMPDIR/pa" b="$BATS_TEST_TMPDIR/pb"
  printf 'export E=\nQ=\r\nBOTH=\nC= # paste here\n' > "$a"
  printf 'E="ee"\nQ=qq\nBOTH=""\nC=cval\n' > "$b"
  grove_dotenv_merge "$a" "$b"
  [ "$(sed -n 1p "$a")" = 'export E="ee"' ]         # the placeholder's export prefix survives
  [ "$(sed -n 2p "$a" | tr -d '\r')" = 'Q=qq' ]
  [[ "$(sed -n 2p "$a")" == *$'\r' ]]                # a CRLF line stays CRLF
  [ "$(sed -n 3p "$a")" = 'BOTH=' ]                  # empty on both sides: nothing to fill, no conflict
  [ "$(sed -n 4p "$a")" = 'C=cval' ]                 # `KEY= # comment` was a placeholder, not a 10-char value
  [ "${GROVE_DOTENV_FILLED_A[*]}" = "E Q C" ]
  [ "${#GROVE_DOTENV_FILLED_B[@]}" -eq 0 ]
  [ "$(wc -l < "$a")" -eq 4 ]                        # nothing appended
}

@test "dotenv_norm: an unquoted trailing comment is dropped, a quoted # is kept" {
  set +eu
  source "$GROVE"
  [ "$(grove_dotenv_norm 'foo # note')" = "foo" ]
  [ "$(grove_dotenv_norm ' # only')" = "" ]
  [ "$(grove_dotenv_norm '#nospace')" = "#nospace" ]   # no whitespace before it: a value, not a comment
  [ "$(grove_dotenv_norm 'a#b')" = "a#b" ]           # no whitespace before it: part of the value
  [ "$(grove_dotenv_norm '"a # b"')" = "a # b" ]
  [ "$(grove_dotenv_norm '"a" # b')" = "a" ]
  [ "$(grove_dotenv_norm '"a"b')" = '"a"b' ]         # not a clean quote pair: kept whole
  [ "$(grove_dotenv_norm "''")" = "" ]
}

@test "dotenv_replace: a missing final newline stays missing; indentation of the placeholder is kept" {
  set +eu
  source "$GROVE"
  local a="$BATS_TEST_TMPDIR/ra" b="$BATS_TEST_TMPDIR/rb"
  printf 'A=1\n  export B=' > "$a"; printf '   B=bee\n' > "$b"
  grove_dotenv_merge "$a" "$b"
  [ "$(cat "$a")" = "$(printf 'A=1\n  export B=bee')" ]
  [ -n "$(tail -c1 "$a")" ]                          # still no trailing newline
}

@test "sync_check: masked mode never mistakes a content line for a file header (#37)" {
  set +eu
  source "$GROVE"
  _sync_fixture
  printf '%s\n' '{ "sync": { "paths": ["cfg"] } }' > "$SRC/.grove.json"
  grove_config_load "$SRC"; grove_sync_resolve_paths "$SRC"
  mkdir -p "$SRC/cfg" "$DST/cfg"
  printf -- '-- SECRETDASH\n++ bSECRETPLUS\n' > "$SRC/cfg/f"; printf 'zzz\n' > "$DST/cfg/f"
  printf 'gone-SECRETGONE\n' > "$SRC/cfg/deleted"
  run grove_sync_check "$SRC" "$DST"
  [ "$status" -eq 1 ]
  [[ "$output" != *"SECRET"* ]]
  [[ "$output" == *"- [13 bytes]"* ]]
  [[ "$output" == *"- [14 bytes]"* ]]
  [[ "$output" == *"deleted: only in main"* ]]
  run grove_sync_check "$SRC" "$DST" "" 1        # unmasked: the lines are shown, not stripped as headers
  [[ "$output" == *"--- SECRETDASH"* ]]
  [[ "$output" == *"-++ bSECRETPLUS"* ]]
  [[ "$output" == *"  deleted:"* ]]              # a deleted file is labelled by its name, not /dev/null
  [[ "$output" != *"/dev/null"* ]]
}

@test "sync_differs: a symlinked sync.path is compared by target, never opened for readability" {
  set +eu
  source "$GROVE"
  local d; d="$BATS_TEST_TMPDIR/lnk"; mkdir -p "$d/a" "$d/b"
  printf 'S=1\n' > "$d/secret"; chmod 000 "$d/secret"
  ln -s ../secret "$d/a/.env"; ln -s ../secret "$d/b/.env"
  run grove_sync_differs "$d/a/.env" "$d/b/.env"
  chmod 644 "$d/secret"
  [ "$status" -eq 0 ]
}

# ---- masked reports (#37) ---------------------------------------------------

@test "sync_check: a dotenv divergence is reported per key, and no value from either side is printed (#37)" {
  set +eu
  source "$GROVE"
  _sync_fixture
  printf 'KEEP=shared-kept-value\nONLY_MAIN=main-only-value\nTOKEN=alphaalphaalpha\nPH=\n' > "$SRC/.env"
  printf 'KEEP=shared-kept-value\nONLY_WT=wt-only-value\nTOKEN=beta\nPH=filled-in-worktree\n'  > "$DST/.env"
  run grove_sync_check "$SRC" "$DST"
  [ "$status" -eq 1 ]
  [[ "$output" == *".env differs from the main checkout"* ]]
  [[ "$output" == *"values masked"* ]]
  [[ "$output" == *"ONLY_MAIN: only in main"* ]]
  [[ "$output" == *"ONLY_WT: only in worktree"* ]]
  [[ "$output" == *"TOKEN: differs (main 15 chars, worktree 4 chars)"* ]]
  [[ "$output" == *"PH: empty in main, worktree 18 chars"* ]]   # and what to do about it
  [[ "$output" == *"'grove sync' fills it"* ]]
  [[ "$output" != *"KEEP:"* ]]                # a key both sides agree on isn't listed
  [[ "$output" != *"shared-kept-value"* ]]
  [[ "$output" != *"main-only-value"* ]]
  [[ "$output" != *"wt-only-value"* ]]
  [[ "$output" != *"alphaalphaalpha"* ]]
  [[ "$output" != *"beta"* ]]
  [[ "$output" != *"filled-in-worktree"* ]]
  [[ "$output" != *"@@"* ]]                   # no diff at all
  [[ "$output" != *"+"*"="* ]]
}

@test "sync_check: a non-dotenv divergence is a diff of lengths — headers kept, contents and context gone (#37)" {
  set +eu
  source "$GROVE"
  _sync_fixture
  printf 'line one\n{"secret": "hunter2"}\nline three\n' > "$SRC/.env"
  printf 'line one\n{"secret": "hunter22"}\nline three\n' > "$DST/.env"
  run grove_sync_check "$SRC" "$DST"
  [ "$status" -eq 1 ]
  [[ "$output" == *"@@ -1,3 +1,3 @@"* ]]
  [[ "$output" == *"- [21 bytes]"* ]]
  [[ "$output" == *"+ [22 bytes]"* ]]
  [[ "$output" != *"hunter2"* ]]
  [[ "$output" != *"line one"* ]]             # context lines are neighbours: dropped
  [[ "$output" != *"line three"* ]]
  [[ "$output" != *"diff --git"* ]]
}

@test "sync_check --unmask overrides quiet mode: --force --unmask on rm still shows the diff (#37)" {
  set +eu
  source "$GROVE"
  _sync_fixture
  printf 'A=1\n' > "$SRC/.env"; printf 'A=2\n' > "$DST/.env"
  run grove_sync_check "$SRC" "$DST" 1 1
  [ "$status" -eq 1 ]
  [[ "$output" == *"+A=2"* ]]
  run grove_sync_check "$SRC" "$DST" 1          # quiet alone: one line, no report at all
  [[ "$output" != *"+A=2"* ]]
  [[ "$output" != *"A: differs"* ]]
}

@test "sync_check: a directory path is reported per entry, masked (#37)" {
  set +eu
  source "$GROVE"
  _sync_fixture
  printf '%s\n' '{ "sync": { "paths": ["cfg"] } }' > "$SRC/.grove.json"
  grove_config_load "$SRC"; grove_sync_resolve_paths "$SRC"
  mkdir -p "$SRC/cfg/sub" "$DST/cfg/sub"
  printf 'K=main-value\n' > "$SRC/cfg/a.env"; printf 'K=wt-value\n' > "$DST/cfg/a.env"
  printf 'same\n' > "$SRC/cfg/same";          printf 'same\n' > "$DST/cfg/same"
  printf 'free text main\n' > "$SRC/cfg/sub/notes"; printf 'free text worktree!\n' > "$DST/cfg/sub/notes"
  printf 'c=1\n' > "$DST/cfg/c"
  printf 'm=1\n' > "$SRC/cfg/m"
  run grove_sync_check "$SRC" "$DST"
  [ "$status" -eq 1 ]
  [[ "$output" == *"a.env:"* ]]
  [[ "$output" == *"K: differs (main 10 chars, worktree 8 chars)"* ]]
  [[ "$output" == *"sub/notes:"* ]]
  [[ "$output" == *"- [14 bytes]"* ]]
  [[ "$output" == *"+ [19 bytes]"* ]]
  [[ "$output" == *"c: only in worktree"* ]]
  [[ "$output" == *"m: only in main"* ]]
  [[ "$output" != *"same:"* ]]
  [[ "$output" != *"main-value"* ]]
  [[ "$output" != *"wt-value"* ]]
  [[ "$output" != *"free text"* ]]
  [[ "$output" != *"$SRC"* ]]
  run grove_sync_check "$SRC" "$DST" "" 1        # --unmask: the unified diff, per-file labels
  [[ "$output" == *"-K=main-value"* ]]
  [[ "$output" == *"+K=wt-value"* ]]
}

@test "sync_check: masked mode still reports binary and mode-only changes (#37)" {
  set +eu
  source "$GROVE"
  _sync_fixture
  printf 'hello\n' > "$SRC/.env"; printf 'hello\n' > "$DST/.env"; chmod +x "$DST/.env"
  run grove_sync_check "$SRC" "$DST"
  [ "$status" -eq 1 ]
  [[ "$output" == *"mode changed 100644 -> 100755"* ]]
  printf 'A=1\n\000' > "$SRC/.env"; printf 'A=2\n\000' > "$DST/.env"; chmod 644 "$DST/.env"
  run grove_sync_check "$SRC" "$DST"
  [ "$status" -eq 1 ]
  [[ "$output" == *"binary files differ"* ]]
  [[ "$output" != *"A=2"* ]]
}

@test "sync check: the command masks by default and --unmask shows the values; rm parses --unmask (#37)" {
  set +eu
  source "$GROVE"
  _pair_fixture
  printf 'TOKEN=main-secret-value\n' > "$SRC/.env"; printf 'TOKEN=wt-secret-value\n' > "$DST/.env"
  run bash -c "cd '$DST' && XDG_CONFIG_HOME='$XDG_CONFIG_HOME' '$GROVE' sync check"
  [ "$status" -eq 1 ]
  [[ "$output" == *"TOKEN: differs (main 17 chars, worktree 15 chars)"* ]]
  [[ "$output" == *"--unmask"* ]]                # the hint is there
  [[ "$output" != *"secret-value"* ]]
  run bash -c "cd '$DST' && XDG_CONFIG_HOME='$XDG_CONFIG_HOME' '$GROVE' sync check --unmask"
  [ "$status" -eq 1 ]
  [[ "$output" == *"-TOKEN=main-secret-value"* ]]
  [[ "$output" == *"+TOKEN=wt-secret-value"* ]]
  run bash -c "cd '$DST' && XDG_CONFIG_HOME='$XDG_CONFIG_HOME' '$GROVE' sync check --frob"
  [ "$status" -ne 0 ]
  [[ "$output" == *"unexpected argument"* ]]
  printf 'TOKEN=main-secret-value\n' > "$DST/.env"   # nothing differs: same output as before
  run bash -c "cd '$DST' && XDG_CONFIG_HOME='$XDG_CONFIG_HOME' '$GROVE' sync check"
  [ "$status" -eq 0 ]
  [[ "$output" == *"all synced paths match"* ]]
  cd "$BATS_TEST_TMPDIR"
  run "$GROVE" rm --unmask --force some-branch    # consumed by the parser, bails later (no wt/cmux/repo)
  [ "$status" -ne 0 ]
  [[ "$output" != *"unknown option"* ]]
  run "$GROVE" rm -h
  [[ "$output" == *"--unmask"* ]]
}

@test "go: a registered worktree whose directory is gone dies before touching cmux" {
  _adopt_setup
  git init -q "$STUB/repo"
  printf '[ { "branch": "gone", "path": "%s" } ]\n' "$STUB/deleted" > "$STUB/wt.json"
  cd "$STUB/repo"
  PATH="$STUB/bin:$PATH" GROVE_CMUX="$STUB/bin/cmux" GROVE_COMMAND=echo \
    run "$GROVE" go gone "hi"
  [ "$status" -ne 0 ]
  [[ "$output" == *"directory is missing"*"git worktree prune"* ]]
  [ ! -e "$STUB/deleted" ]         # nothing recreated the dead path
  [ ! -f "$STUB/adds.log" ]        # cmux never touched
}

# --- group creation on first use (issue #47) ----------------------------------
# grove_ensure_group drives cmux through a fake binary that records every call
# and answers list/create with canned JSON, so the exact create+add sequence
# is pinned without cmux: the group must be created anchor-only (no --from —
# on cmux >= 0.65 `--from` promotes the spawn to anchor and the sidebar shows a
# header with no child row) and the spawn then filed with `add`.

_fake_cmux() {   # $1 = `workspace-group list` reply; $2 = `workspace-group create` reply (optional)
  local bin="$BATS_TEST_TMPDIR/cmux" log="$BATS_TEST_TMPDIR/cmux.log"
  local created='{"created":true,"group":{"ref":"workspace_group:9","anchor_workspace_ref":"workspace:90"}}'
  [ $# -ge 2 ] && created="$2"
  printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$*" >> %q\ncase "$1 $2" in\n' "$log" > "$bin"
  printf '  "workspace-group list") printf %%s %q ;;\n' "$1" >> "$bin"
  printf '  "workspace-group create") printf %%s %q ;;\n' "$created" >> "$bin"
  printf '  *) ;;\nesac\n' >> "$bin"
  chmod +x "$bin"; : > "$log"
}

@test "ensure_group: first use creates an anchor-only group (no --from), then adds the spawn" {
  _fake_cmux '{"groups":[]}'
  source "$GROVE"
  run grove_ensure_group "$BATS_TEST_TMPDIR/cmux" grove /repos/grove workspace:42
  [ "$status" -eq 0 ]
  [ "$output" = "workspace_group:9" ]
  run cat "$BATS_TEST_TMPDIR/cmux.log"
  [ "${lines[0]}" = "workspace-group list --json" ]
  [ "${lines[1]}" = "workspace-group create --name grove --cwd /repos/grove --json" ]
  [ "${lines[2]}" = "workspace-group add --group workspace_group:9 --workspace workspace:42" ]
  [ "${#lines[@]}" -eq 3 ]
}

@test "ensure_group: existing group is reused — no create, add to its ref" {
  _fake_cmux '{"groups":[{"name":"grove","ref":"workspace_group:3"},{"name":"other","ref":"workspace_group:4"}]}'
  source "$GROVE"
  run grove_ensure_group "$BATS_TEST_TMPDIR/cmux" grove /repos/grove workspace:42
  [ "$status" -eq 0 ]
  [ "$output" = "workspace_group:3" ]
  run cat "$BATS_TEST_TMPDIR/cmux.log"
  [ "${lines[1]}" = "workspace-group add --group workspace_group:3 --workspace workspace:42" ]
  [ "${#lines[@]}" -eq 2 ]
}

@test "ensure_group: create yielding no ref fails without attempting an add" {
  _fake_cmux '{"groups":[]}' '{}'
  source "$GROVE"
  run grove_ensure_group "$BATS_TEST_TMPDIR/cmux" grove /repos/grove workspace:42
  [ "$status" -eq 1 ]
  [ -z "$output" ]
  run grep -c 'workspace-group add' "$BATS_TEST_TMPDIR/cmux.log"
  [ "$output" = "0" ]
}

# --- grove rm resolves the room's worktree by grove's record (#49) ------------
# A room (the tab `grove go test/a` opened, stamped with its worktree path) can
# check out another branch inside its worktree. Pre-#49, `grove rm test/a`
# looked the worktree up by checked-out branch only, missed it, and closed the
# tab anyway — the worktree and both branches leaked. Fixtures here are REAL
# git repos (worktrees, merges, a bare origin); cmux and wt are stubs that log
# their argv, so the whole `grove rm` flow runs without either installed.

_git49() { git -c user.email=t@t -c user.name=t "$@"; }

# _rm49_setup — $R/repo (main, one commit) with a linked worktree $WT_A created
# on test/a, then switched to test/b inside it (the #49 room). Stubs on $R/bin:
#   cmux: serves groups.json / workspaces.json / env-<ref>.json, logs every call
#   wt:   `list --format json` derived from git's real worktree list;
#         `remove <branch|path>` removes the worktree for real and deletes its
#         checked-out branch if merged (-D: regardless; --no-delete-branch: kept)
# Workspaces: workspace:1 = repo header, workspace:2 = room 'test/a' stamped
# with $WT_A.
_rm49_setup() {
  R="$BATS_TEST_TMPDIR/r49"
  mkdir -p "$R/bin" "$R/wt"
  git init -q -b main "$R/repo"
  _git49 -C "$R/repo" commit -q --allow-empty -m init
  _git49 -C "$R/repo" worktree add -q -b test/a "$R/wt/test-a" main
  _git49 -C "$R/wt/test-a" checkout -q -b test/b
  R=$(cd "$R" && pwd -P)
  REPO49="$R/repo"; WT_A="$R/wt/test-a"
  cat > "$R/bin/cmux" <<SH
#!/usr/bin/env bash
printf '%s\n' "\$*" >> "$R/cmux.log"
case "\$1 \$2" in
  "workspace-group list") cat "$R/groups.json" ;;
  "workspace list")       cat "$R/workspaces.json" ;;
  "workspace env")        cat "$R/env-\${3//:/-}.json" 2>/dev/null ;;
  "workspace close")      exit 0 ;;
  *)                      exit 1 ;;
esac
SH
  cat > "$R/bin/wt" <<SH
#!/usr/bin/env bash
printf '%s\n' "\$*" >> "$R/wt.log"
repo="$REPO49"
list() {
  git -C "\$repo" worktree list --porcelain | awk '
    /^worktree / { p = substr(\$0, 10) }
    /^branch /   { b = substr(\$0, 19) }
    /^\$/        { print p "\t" b; p = ""; b = "" }' \
  | jq -R -s -c 'split("\n") | map(select(length > 0) | split("\t")
                 | {path: .[0], branch: (if (.[1] // "") == "" then null else .[1] end)})'
}
case "\$1" in
  list) list ;;
  remove)
    shift; t="\$1"; shift; nodel=""; force=""
    for a in "\$@"; do case "\$a" in --no-delete-branch) nodel=1 ;; -D|--force-delete) force=1 ;; esac; done
    if [ -d "\$t" ]; then p="\$t"
    else p=\$(list | jq -r --arg b "\$t" '.[] | select(.branch==\$b) | .path'); fi
    [ -n "\$p" ] || exit 1
    b=\$(git -C "\$p" rev-parse --abbrev-ref HEAD)
    git -C "\$repo" worktree remove --force "\$p" || exit 1
    if [ -z "\$nodel" ] && [ "\$b" != HEAD ]; then
      if [ -n "\$force" ]; then git -C "\$repo" branch -q -D "\$b"
      else git -C "\$repo" branch -q -d "\$b" 2>/dev/null || echo "wt-stub: branch \$b retained"; fi
    fi ;;
  *) exit 1 ;;
esac
SH
  chmod +x "$R/bin/cmux" "$R/bin/wt"
  cat > "$R/groups.json" <<'JSON'
{ "groups": [ { "ref": "workspace_group:1", "name": "repo",
                "anchor_workspace_ref": "workspace:1",
                "member_workspace_refs": ["workspace:1", "workspace:2"] } ] }
JSON
  cat > "$R/workspaces.json" <<JSON
{ "workspaces": [
  { "ref": "workspace:1", "title": "repo",   "current_directory": "$REPO49" },
  { "ref": "workspace:2", "title": "test/a", "current_directory": "$WT_A" } ] }
JSON
  _stamp49 workspace:2 "$WT_A"
  printf '{ "count": 0, "env": {} }\n' > "$R/env-workspace-1.json"
}

# _stamp49 <ref> <path> — give workspace <ref> a GROVE_WORKTREE_PATH stamp.
_stamp49() {
  printf '{ "count": 1, "env": { "GROVE_WORKTREE_PATH": "%s" } }\n' "$2" > "$R/env-${1//:/-}.json"
}

# _grm49 [args...] — run the real `grove rm` from the main checkout, stubs first.
_grm49() {
  cd "$REPO49"
  run env PATH="$R/bin:$PATH" GROVE_CMUX="$R/bin/cmux" "$GROVE" rm "$@"
}

_closed49() { grep '^workspace close' "$R/cmux.log" 2>/dev/null || true; }

@test "linked_worktree: linked yes (canonical), primary no, plain dir no (#49)" {
  set +eu
  source "$GROVE"
  _rm49_setup
  [ "$(grove_linked_worktree "$REPO49" "$WT_A")" = "$WT_A" ]
  ln -s "$WT_A" "$R/link-a"
  [ "$(grove_linked_worktree "$REPO49" "$R/link-a")" = "$WT_A" ]   # symlink → canon
  run grove_linked_worktree "$REPO49" "$REPO49";   [ "$status" -ne 0 ]
  run grove_linked_worktree "$REPO49" "$R/bin";    [ "$status" -ne 0 ]
  run grove_linked_worktree "$REPO49" "$WT_A/sub"; [ "$status" -ne 0 ]
  run grove_linked_worktree "$REPO49" "";          [ "$status" -ne 0 ]
  grove_registered_worktree "$REPO49" "$REPO49"     # primary counts as registered
}

@test "room_record: stamped tab → env path; unstamped → cwd; untitled → nothing (#49)" {
  set +eu
  source "$GROVE"
  _rm49_setup
  local g w; g=$(cat "$R/groups.json"); w=$(cat "$R/workspaces.json")
  [ "$(grove_room_record "$R/bin/cmux" "$g" "$w" repo test/a)" = "workspace:2	env	$WT_A" ]
  rm "$R/env-workspace-2.json"     # legacy/adopted tab: no stamp → its cwd
  [ "$(grove_room_record "$R/bin/cmux" "$g" "$w" repo test/a)" = "workspace:2	cwd	$WT_A" ]
  [ -z "$(grove_room_record "$R/bin/cmux" "$g" "$w" repo test/b)" ]
  [ -z "$(grove_room_record "$R/bin/cmux" "$g" "$w" other test/a)" ]  # group-scoped
}

@test "resolve_room_path: the record beats wt list, and finds a switched room wt list can't (#49 point 1)" {
  set +eu
  source "$GROVE"
  _rm49_setup
  # The #49 room: wt list knows no worktree for test/a (it has test/b checked
  # out) — the stamp still names it.
  [ "$(grove_resolve_room_path "$REPO49" env "$WT_A" "")" = "record	$WT_A" ]
  # The record wins even when wt list points elsewhere.
  _git49 -C "$REPO49" worktree add -q -b test/c "$R/wt/test-c" main
  [ "$(grove_resolve_room_path "$REPO49" env "$WT_A" "$R/wt/test-c")" = "record	$WT_A" ]
  # No record → wt list, as before #49.
  [ "$(grove_resolve_room_path "$REPO49" "" "" "$R/wt/test-c")" = "wtlist	$R/wt/test-c" ]
}

@test "resolve_room_path: cwd only without a stamp (subdir → root); a stale stamp doesn't fall to cwd (#49)" {
  set +eu
  source "$GROVE"
  _rm49_setup
  mkdir -p "$WT_A/src/deep"
  [ "$(grove_resolve_room_path "$REPO49" cwd "$WT_A/src/deep" "")" = "cwd	$WT_A" ]
  [ "$(grove_resolve_room_path "$REPO49" cwd "$R/bin" "")" = "none	" ]      # cwd outside any worktree
  [ "$(grove_resolve_room_path "$REPO49" cwd "$REPO49" "")" = "none	" ]      # primary is never a target
  [ "$(grove_resolve_room_path "$REPO49" env "$R/bin" "")" = "none	" ]      # stamp not a worktree
}

@test "resolve_room_path: a recorded path that's gone everywhere → gone; nothing at all → none (#49 point 2)" {
  set +eu
  source "$GROVE"
  _rm49_setup
  [ "$(grove_resolve_room_path "$REPO49" env "$R/wt/vanished" "")" = "gone	$R/wt/vanished" ]
  [ "$(grove_resolve_room_path "$REPO49" cwd "$R/wt/vanished" "")" = "gone	$R/wt/vanished" ]
  [ "$(grove_resolve_room_path "$REPO49" none "" "")" = "none	" ]
  [ "$(grove_resolve_room_path "$REPO49" "" "" "")" = "none	" ]
  # Registered but its directory deleted (prunable): not "gone" — git still
  # tracks it, so the tab must not be closed on a guess.
  _git49 -C "$REPO49" worktree add -q -b test/p "$R/wt/test-p" main
  rm -rf "$R/wt/test-p"
  [ "$(grove_resolve_room_path "$REPO49" env "$R/wt/test-p" "")" = "none	" ]
}

@test "branch_disposable: merged, squash-merged, patch-id, pushed → yes; unmerged → no (#49 point 3)" {
  set +eu
  source "$GROVE"
  _rm49_setup
  local r="$REPO49"
  _git49 -C "$r" branch same main
  [ "$(grove_branch_disposable "$r" same main)" = "same commit as main" ]
  # ancestor: main moved on past it
  _git49 -C "$r" branch anc main
  _git49 -C "$r" commit -q --allow-empty -m later
  [ "$(grove_branch_disposable "$r" anc main)" = "ancestor of main" ]
  # squash-merged, then main moved on in other files → merge adds nothing
  _git49 -C "$r" checkout -q -b sq main
  echo s > "$r/s.txt"; _git49 -C "$r" add s.txt; _git49 -C "$r" commit -qm s
  _git49 -C "$r" checkout -q main
  _git49 -C "$r" merge -q --squash sq; _git49 -C "$r" commit -qm "squash sq"
  echo o > "$r/o.txt"; _git49 -C "$r" add o.txt; _git49 -C "$r" commit -qm other
  run grove_branch_disposable "$r" sq main
  [ "$status" -eq 0 ]
  # squash-merged, then main rewrote the same file → only patch-id matches
  _git49 -C "$r" checkout -q -b pid main
  echo p > "$r/p.txt"; _git49 -C "$r" add p.txt; _git49 -C "$r" commit -qm p
  _git49 -C "$r" checkout -q main
  _git49 -C "$r" merge -q --squash pid; _git49 -C "$r" commit -qm "squash pid"
  echo q > "$r/p.txt"; _git49 -C "$r" commit -qam "rewrite p"
  [ "$(grove_branch_disposable "$r" pid main)" = "squash-merged into main" ]
  # unmerged
  _git49 -C "$r" checkout -q -b un main
  echo u > "$r/u.txt"; _git49 -C "$r" add u.txt; _git49 -C "$r" commit -qm u
  _git49 -C "$r" checkout -q main
  run grove_branch_disposable "$r" un main
  [ "$status" -ne 0 ]
  [ -z "$output" ]
  # the same unmerged branch, pushed to origin → its content is safe there
  git init -q --bare "$R/origin.git"
  git -C "$r" remote add origin "$R/origin.git"
  git -C "$r" push -q origin un 2>/dev/null
  [ "$(grove_branch_disposable "$r" un main)" = "pushed to origin/un" ]
  # ...but a local commit beyond the pushed tip is not
  _git49 -C "$r" checkout -q un; _git49 -C "$r" commit -q --allow-empty -m more
  _git49 -C "$r" checkout -q main
  run grove_branch_disposable "$r" un main
  [ "$status" -ne 0 ]
  run grove_branch_disposable "$r" nosuch main
  [ "$status" -ne 0 ]
}

@test "reap_room_branch: --keep-branch, default, checked out elsewhere, unmerged are kept; -D deletes (#49 point 3)" {
  set +eu
  source "$GROVE"
  _rm49_setup
  local r="$REPO49"
  # (an EMPTY commit would count as merged — it adds no changes, wt agrees)
  _git49 -C "$r" checkout -q -b un main
  echo u > "$r/u.txt"; _git49 -C "$r" add u.txt; _git49 -C "$r" commit -qm u
  _git49 -C "$r" checkout -q main
  run grove_reap_room_branch "$r" un main "" 1;  [[ "$output" == *"kept (--keep-branch)"* ]]
  run grove_reap_room_branch "$r" main main "" ""; [[ "$output" == *"default branch"* ]]
  run grove_reap_room_branch "$r" test/b main "" ""; [[ "$output" == *"checked out in"* ]]
  git -C "$r" show-ref --verify --quiet refs/heads/test/b
  run grove_reap_room_branch "$r" un main "" ""
  [ "$status" -eq 0 ]
  [[ "$output" == *"kept"* ]]
  [[ "$output" == *"git branch -D un"* ]]
  git -C "$r" show-ref --verify --quiet refs/heads/un
  run grove_reap_room_branch "$r" un main 1 ""
  [[ "$output" == *"deleted (-D)"* ]]
  run git -C "$r" show-ref --verify --quiet refs/heads/un; [ "$status" -ne 0 ]
  run grove_reap_room_branch "$r" gone main "" ""; [[ "$output" == *"no local branch"* ]]
}

@test "rm: a room that switched branches is removed by path, both branches settled, tab closed (#49 points 1+3)" {
  _rm49_setup
  _grm49 test/a
  [ "$status" -eq 0 ]
  [[ "$output" == *"resolved from workspace workspace:2's record"* ]]
  [ "$(cat "$R/wt.log" | grep '^remove')" = "remove $WT_A -y" ]   # by PATH
  [ ! -d "$WT_A" ]
  run git -C "$REPO49" show-ref --verify --quiet refs/heads/test/a; [ "$status" -ne 0 ]
  run git -C "$REPO49" show-ref --verify --quiet refs/heads/test/b; [ "$status" -ne 0 ]
  [ "$(_closed49)" = "workspace close workspace:2 --force" ]
}

@test "rm: switched room with an unmerged room branch keeps it and says how to delete it (#49 point 3)" {
  _rm49_setup
  # test/a gets its own work before the room switches away from it
  _git49 -C "$WT_A" checkout -q test/a
  echo a > "$WT_A/a.txt"; _git49 -C "$WT_A" add a.txt; _git49 -C "$WT_A" commit -qm "work on a"
  _git49 -C "$WT_A" checkout -q test/b
  _grm49 test/a
  [ "$status" -eq 0 ]
  [[ "$output" == *"room branch 'test/a': kept"* ]]
  [[ "$output" == *"git branch -D test/a"* ]]
  [[ "$output" == *"checked-out branch 'test/b': deleted"* ]]
  git -C "$REPO49" show-ref --verify --quiet refs/heads/test/a
  [ ! -d "$WT_A" ]
  [ "$(_closed49)" = "workspace close workspace:2 --force" ]
}

@test "rm: switched room + -D deletes both branches; --keep-branch keeps both (#49 point 3)" {
  _rm49_setup
  _git49 -C "$WT_A" checkout -q test/a
  _git49 -C "$WT_A" commit -q --allow-empty -m "work on a"
  _git49 -C "$WT_A" checkout -q test/b
  _git49 -C "$WT_A" commit -q --allow-empty -m "work on b"
  _grm49 -D test/a
  [ "$status" -eq 0 ]
  [ "$(grep '^remove' "$R/wt.log")" = "remove $WT_A -y --force-delete" ]
  run git -C "$REPO49" show-ref --verify --quiet refs/heads/test/a; [ "$status" -ne 0 ]
  run git -C "$REPO49" show-ref --verify --quiet refs/heads/test/b; [ "$status" -ne 0 ]

  rm -rf "$BATS_TEST_TMPDIR/r49"
  _rm49_setup
  _grm49 --keep-branch test/a
  [ "$status" -eq 0 ]
  [ "$(grep '^remove' "$R/wt.log")" = "remove $WT_A -y --no-delete-branch" ]
  git -C "$REPO49" show-ref --verify --quiet refs/heads/test/a
  git -C "$REPO49" show-ref --verify --quiet refs/heads/test/b
}

@test "rm: same-branch room is unchanged — wt remove by branch name (#49)" {
  _rm49_setup
  _git49 -C "$WT_A" checkout -q test/a
  _grm49 test/a
  [ "$status" -eq 0 ]
  [ "$(grep '^remove' "$R/wt.log")" = "remove test/a -y" ]
  [[ "$output" != *"resolved from"* ]]
  [ "$(_closed49)" = "workspace close workspace:2 --force" ]
}

@test "rm: no worktree found → the tab is NOT closed, its record and --path are printed, exit 1 (#49 point 2)" {
  _rm49_setup
  _stamp49 workspace:2 "$R/bin"        # recorded path exists but is no worktree
  _grm49 test/a
  [ "$status" -eq 1 ]
  [[ "$output" == *"no worktree for 'test/a' — leaving workspace workspace:2 open"* ]]
  [[ "$output" == *"$R/bin"* ]]
  [[ "$output" == *"grove rm --path"* ]]
  [ -z "$(_closed49)" ]
  run grep -q '^remove' "$R/wt.log"; [ "$status" -ne 0 ]
  [ -d "$WT_A" ]
}

@test "rm: recorded worktree already gone → the orphan tab is closed, nothing removed (#49 point 2)" {
  _rm49_setup
  _stamp49 workspace:2 "$R/wt/vanished"
  _git49 -C "$WT_A" checkout -q test/a
  _git49 -C "$REPO49" worktree remove --force "$WT_A"     # e.g. `wt merge` got there first
  _grm49 test/a
  [ "$status" -eq 0 ]
  [[ "$output" == *"already gone"* ]]
  [[ "$output" != *"left behind"* ]]      # test/a is merged — nothing to flag
  run grep -q '^remove' "$R/wt.log"; [ "$status" -ne 0 ]
  [ "$(_closed49)" = "workspace close workspace:2 --force" ]
}

@test "rm: no worktree and no tab → nothing closed, exit 0 (#49 point 2)" {
  _rm49_setup
  _grm49 test/nope
  [ "$status" -eq 0 ]
  [[ "$output" == *"no worktree for 'test/nope'"* ]]
  [ -z "$(_closed49)" ]
}

@test "rm --path: needs a value, rejects a non-worktree dir and the primary checkout (#49 point 4)" {
  _rm49_setup
  _grm49 --path
  [ "$status" -ne 0 ]; [[ "$output" == *"--path needs a worktree directory"* ]]
  _grm49 --path=
  [ "$status" -ne 0 ]; [[ "$output" == *"--path needs a worktree directory"* ]]
  _grm49 --path "$R/bin"
  [ "$status" -ne 0 ]; [[ "$output" == *"not a linked worktree"* ]]
  _grm49 --path "$REPO49"
  [ "$status" -ne 0 ]; [[ "$output" == *"primary checkout"* ]]
  run grep -q '^remove' "$R/wt.log"; [ "$status" -ne 0 ]
  [ -z "$(_closed49)" ]
}

@test "rm --path: the escape hatch — room name from the stamped tab, removed by path (#49 point 4)" {
  _rm49_setup
  # Make the record useless: the tab lost its title, so neither title nor wt
  # list can find 'test/a' — only the path can.
  sed -i.bak 's/"title": "test\/a"/"title": "renamed"/' "$R/workspaces.json"
  _grm49 --path "$WT_A"
  [ "$status" -eq 0 ]
  [ "$(grep '^remove' "$R/wt.log")" = "remove $WT_A -y" ]
  [ ! -d "$WT_A" ]
  [ "$(_closed49)" = "workspace close workspace:2 --force" ]   # found by its stamp
}

@test "rm --path=<dir> <branch>: explicit room name settles that branch too (#49 point 4)" {
  _rm49_setup
  rm "$R/env-workspace-2.json"          # unstamped tab
  _grm49 "--path=$WT_A" test/a
  [ "$status" -eq 0 ]
  run git -C "$REPO49" show-ref --verify --quiet refs/heads/test/a; [ "$status" -ne 0 ]
  [ "$(_closed49)" = "workspace close workspace:2 --force" ]
}

@test "rm with no args inside a switched room resolves it by the worktree, not the branch (#49)" {
  _rm49_setup
  cd "$WT_A"
  run env PATH="$R/bin:$PATH" GROVE_CMUX="$R/bin/cmux" "$GROVE" rm
  [ "$status" -eq 0 ]
  [ "$(grep '^remove' "$R/wt.log")" = "remove $WT_A -y" ]
  run git -C "$REPO49" show-ref --verify --quiet refs/heads/test/a; [ "$status" -ne 0 ]
  [ "$(_closed49)" = "workspace close workspace:2 --force" ]
}

@test "rm: a same-titled tab stamped for ANOTHER live worktree is left open (#49)" {
  _rm49_setup
  # A second room titled 'test/b' lives at its own worktree. --path on the
  # first room with an unstamped tab defaults the name to its checked-out
  # branch, test/b — the title rung must not close the other room's tab.
  _git49 -C "$REPO49" worktree add -q -b test/c "$R/wt/test-c" main
  rm "$R/env-workspace-2.json"
  cat > "$R/workspaces.json" <<JSON
{ "workspaces": [
  { "ref": "workspace:1", "title": "repo",   "current_directory": "$REPO49" },
  { "ref": "workspace:2", "title": "test/a", "current_directory": "$WT_A" },
  { "ref": "workspace:3", "title": "test/b", "current_directory": "$R/wt/test-c" } ] }
JSON
  sed -i.bak 's/"workspace:2"\]/"workspace:2", "workspace:3"]/' "$R/groups.json"
  _stamp49 workspace:3 "$R/wt/test-c"
  _grm49 --path "$WT_A"
  [ "$status" -eq 0 ]
  [[ "$output" == *"belongs to worktree $R/wt/test-c"* ]]
  [ -z "$(_closed49)" ]
  [ -d "$R/wt/test-c" ]
}

@test "rm: moved+switched worktree reads as gone — an unmerged room branch is flagged before the close (#49)" {
  _rm49_setup
  _git49 -C "$WT_A" checkout -q test/a
  echo a > "$WT_A/a.txt"; _git49 -C "$WT_A" add a.txt; _git49 -C "$WT_A" commit -qm "work on a"
  _git49 -C "$WT_A" checkout -q test/b
  _git49 -C "$REPO49" worktree move "$WT_A" "$R/wt/moved"
  _grm49 test/a
  [ "$status" -eq 0 ]
  [[ "$output" == *"already gone"* ]]
  [[ "$output" == *"room branch 'test/a' still exists and is not merged"* ]]
  [[ "$output" == *"grove rm --path <worktree> test/a"* ]]
  git -C "$REPO49" show-ref --verify --quiet refs/heads/test/a
  [ -d "$R/wt/moved" ]
}

@test "rm -D on a switched room whose worktree has the default branch: no --force-delete beside --no-delete-branch (#49)" {
  _rm49_setup
  _git49 -C "$REPO49" checkout -q -b other
  _git49 -C "$WT_A" checkout -q main
  _grm49 -D test/a
  [ "$status" -eq 0 ]
  [ "$(grep '^remove' "$R/wt.log")" = "remove $WT_A -y --no-delete-branch" ]
  git -C "$REPO49" show-ref --verify --quiet refs/heads/main
  run git -C "$REPO49" show-ref --verify --quiet refs/heads/test/a; [ "$status" -ne 0 ]
}

@test "branch_disposable: works from a deleted cwd (patch-id runs in the repo) (#49)" {
  set +eu
  source "$GROVE"
  _rm49_setup
  local r="$REPO49"
  _git49 -C "$r" checkout -q -b pid main
  echo p > "$r/p.txt"; _git49 -C "$r" add p.txt; _git49 -C "$r" commit -qm p
  _git49 -C "$r" checkout -q main
  _git49 -C "$r" merge -q --squash pid; _git49 -C "$r" commit -qm "squash pid"
  echo q > "$r/p.txt"; _git49 -C "$r" commit -qam "rewrite p"
  mkdir "$R/doomed"; cd "$R/doomed"; rmdir "$R/doomed"
  [ "$(grove_branch_disposable "$r" pid main)" = "squash-merged into main" ]
}

@test "rm <checked-out branch> on a switched room also settles the room's own branch (#49)" {
  _rm49_setup
  _grm49 test/b                      # typed the checked-out branch, not the room name
  [ "$status" -eq 0 ]
  [ "$(grep '^remove' "$R/wt.log")" = "remove test/b -y" ]
  [[ "$output" == *"workspace workspace:2 is room 'test/a'"* ]]
  [[ "$output" == *"room branch 'test/a': deleted"* ]]
  run git -C "$REPO49" show-ref --verify --quiet refs/heads/test/a; [ "$status" -ne 0 ]
  [ "$(_closed49)" = "workspace close workspace:2 --force" ]
}

@test "rm <checked-out branch>: an unmerged room branch is kept with the delete hint, never forced (#49)" {
  _rm49_setup
  _git49 -C "$WT_A" checkout -q test/a
  echo a > "$WT_A/a.txt"; _git49 -C "$WT_A" add a.txt; _git49 -C "$WT_A" commit -qm "work on a"
  _git49 -C "$WT_A" checkout -q test/b
  _grm49 -D test/b
  [ "$status" -eq 0 ]
  [[ "$output" == *"room branch 'test/a': kept"* ]]
  [[ "$output" == *"git branch -D test/a"* ]]
  git -C "$REPO49" show-ref --verify --quiet refs/heads/test/a
}

# --- cmux 2.0 dialect (docs/design.md, "cmux 2.0 — the second CLI dialect") ---------------------------------
# cmux 2.0 replaced the CLI. grove detects the dialect from the shape of
# `workspace list --json`, normalizes 2.0 listings into the 0.6x shape the
# matchers read, routes every call through per-verb wrappers, and keeps the
# room's identity in <git-common-dir>/grove/rooms/<ws_id> (2.0 has no
# workspace env). Fixture shapes below are copied from cmux 2.0.0.

@test "cmux_dialect_of: array → v2, object → v1, anything else → nothing" {
  source "$GROVE"
  [ "$(grove_cmux_dialect_of '[{"id":"ws_1"}]')" = v2 ]
  [ "$(grove_cmux_dialect_of '[]')" = v2 ]
  [ "$(grove_cmux_dialect_of '{"workspaces":[]}')" = v1 ]
  [ -z "$(grove_cmux_dialect_of 'cmux: unknown resource scope')" ]
  [ -z "$(grove_cmux_dialect_of '')" ]
}

@test "v2_groups_norm: members from group_id, no anchor, color/icon carried; bad input fails" {
  source "$GROVE"
  local g='[{"id":"grp_a","name":"grove","color":"#2E8B57","icon":"leaf.fill"},{"id":"grp_b","name":"other","color":null,"icon":null}]'
  local w='[{"id":"ws_1","group_id":"grp_a"},{"id":"ws_2","group_id":"grp_b"},{"id":"ws_3","group_id":"grp_a"},{"id":"ws_4","group_id":null}]'
  run grove_v2_groups_norm "$g" "$w"
  [ "$status" -eq 0 ]
  [ "$(jq -c '.groups[0]' <<<"$output")" = '{"ref":"grp_a","name":"grove","anchor_workspace_ref":null,"member_workspace_refs":["ws_1","ws_3"],"custom_color":"#2E8B57","icon_symbol":"leaf.fill"}' ]
  [ "$(jq -c '.groups[1].member_workspace_refs' <<<"$output")" = '["ws_2"]' ]
  # the 0.6x matchers read it unchanged
  [ "$(grove_group_ref "$output" grove)" = grp_a ]
  [ -z "$(grove_group_anchor_ref "$output" grove)" ]
  run grove_v2_groups_norm '{"code":"usage.invalid"}' "$w"; [ "$status" -ne 0 ]
  run grove_v2_groups_norm "$g" 'not json';                [ "$status" -ne 0 ]
}

@test "v2_workspaces_norm: first terminal cwd across panes, room record as stamp, cloud rows dropped" {
  source "$GROVE"
  local tree='[
    {"id":"ws_home","name":"Home","panes":[{"tabs":[{"content_kind":"conversation","id":"tab_1"}]}]},
    {"id":"ws_room","name":"feat/a","panes":[
       {"tabs":[{"content_kind":"browser","id":"tab_2"}]},
       {"tabs":[{"content_kind":"terminal","cwd":"/wt/a","id":"tab_3"},{"content_kind":"terminal","cwd":"/elsewhere","id":"tab_4"}]}]},
    {"id":"ws_cloud","name":"vm","origin":"cloud","panes":[]}]'
  run grove_v2_workspaces_norm "$tree" '{"ws_room":"/wt/a"}'
  [ "$status" -eq 0 ]
  [ "$(jq -c '.workspaces' <<<"$output")" = '[{"ref":"ws_home","title":"Home","current_directory":null,"grove_worktree_path":null},{"ref":"ws_room","title":"feat/a","current_directory":"/wt/a","grove_worktree_path":"/wt/a"}]' ]
  run grove_v2_workspaces_norm '{"workspaces":[]}' '{}'; [ "$status" -ne 0 ]
}

@test "room records: write/read/delete round-trip in the shared git dir, from any worktree" {
  source "$GROVE"
  local r="$BATS_TEST_TMPDIR/rooms"
  git init -q -b main "$r/repo"; _git49 -C "$r/repo" commit -q --allow-empty -m init
  _git49 -C "$r/repo" worktree add -q -b feat "$r/wt" main
  r=$(cd "$r" && pwd -P)
  [ "$(grove_rooms_dir "$r/repo")" = "$r/repo/.git/grove/rooms" ]
  [ "$(grove_rooms_dir "$r/wt")" = "$r/repo/.git/grove/rooms" ]     # same dir from a linked worktree
  [ "$(grove_rooms_json "$r/repo")" = '{}' ]                         # no dir yet
  grove_room_write "$r/repo" ws_aa "$r/wt"
  grove_room_write "$r/repo" ws_bb "/some/where"
  [ "$(grove_rooms_json "$r/wt" | jq -cS .)" = "{\"ws_aa\":\"$r/wt\",\"ws_bb\":\"/some/where\"}" ]
  [ -z "$(git -C "$r/wt" status --porcelain)" ]                      # never a change in git's eyes
  grove_room_delete "$r/repo" ws_aa
  [ "$(grove_rooms_json "$r/repo")" = '{"ws_bb":"/some/where"}' ]
  # the record outlives the worktree (the `gone` rung needs it)
  _git49 -C "$r/repo" worktree remove "$r/wt"
  grove_room_write "$r/repo" ws_cc "$r/wt"
  [ "$(grove_rooms_json "$r/repo" | jq -r .ws_cc)" = "$r/wt" ]
  # unsafe ids are refused, never written outside the directory
  run grove_room_write "$r/repo" "ws_../../x" /p; [ "$status" -ne 0 ]
  run grove_room_write "$r/repo" "notws" /p;      [ "$status" -ne 0 ]
  [ -z "$(grove_rooms_json "")" ] || [ "$(grove_rooms_json "")" = '{}' ]
}

@test "room records: a malformed record is skipped with a warning, the rest still read" {
  source "$GROVE"
  local r="$BATS_TEST_TMPDIR/roomsbad"
  git init -q -b main "$r"
  grove_room_write "$r" ws_good /wt/good
  printf 'relative/path\n' > "$(grove_rooms_dir "$r")/ws_bad"
  run grove_rooms_json "$r"
  [ "$status" -eq 0 ]
  [[ "$output" == *"ignoring unreadable room record"*"ws_bad"* ]]
  [[ "$output" == *'{"ws_good":"/wt/good"}' ]]
}

# _fake_cmux2 — a cmux 2.0 stub at $BATS_TEST_TMPDIR/cmux2 that logs every call
# and serves $C2/{ws,tree,groups}.json; `create` answers create.json;
# `terminal … send` fails when $C2/send-fails exists.
_fake_cmux2() {
  C2="$BATS_TEST_TMPDIR/c2"; mkdir -p "$C2"
  cat > "$BATS_TEST_TMPDIR/cmux2" <<SH
#!/usr/bin/env bash
printf '%s\n' "\$*" >> "$C2/calls.log"
case "\$*" in
  "workspace list --json") cat "$C2/ws.json" ;;
  "--all-sessions workspace list --json")
    # a concurrent grove go writing its record while this listing is taken
    if [ -n "\${NEWREC:-}" ]; then printf '/wt/new\\n' > "\$NEWREC"; fi
    cat "$C2/ws.json" ;;
  "workspace list --tree --json") cat "$C2/tree.json" ;;
  "workspace group list --json")  cat "$C2/groups.json" ;;
  "workspace create "*)           cat "$C2/create.json" ;;
  "workspace group create "*)     echo '{"value":{"id":"grp_new","name":"x"}}' ;;
  "terminal "*" send "*)
    if [ -n "\${ROOMCHECK:-}" ] && [ -e "\$ROOMCHECK" ]; then : > "$C2/record-before-send"; fi
    [ ! -e "$C2/send-fails" ] ;;
  "workspace "*" close"|"workspace group "*|"workspace "*" focus") exit 0 ;;
  *) exit 1 ;;
esac
SH
  chmod +x "$BATS_TEST_TMPDIR/cmux2"; : > "$C2/calls.log"
  echo '[]' > "$C2/ws.json"; echo '[]' > "$C2/tree.json"; echo '[]' > "$C2/groups.json"
  echo '{"value":{"workspace_id":"ws_new","terminal_id":"term_new","tab_id":"tab_new"}}' > "$C2/create.json"
}

@test "v2 spawn: create, record, then paste the launch line — in that order" {
  source "$GROVE"
  _fake_cmux2
  local r="$BATS_TEST_TMPDIR/spawn"; git init -q -b main "$r"; r=$(cd "$r" && pwd -P)
  GROVE_CMUX_DIALECT=v2
  ROOMCHECK="$r/.git/grove/rooms/ws_new" \
    run grove_cmux_spawn "$BATS_TEST_TMPDIR/cmux2" feat/a /wt/a "claude" /wt/a "$r"
  [ "$status" -eq 0 ]
  [ "$output" = ws_new ]
  [ -e "$C2/record-before-send" ]          # the record existed when the line was sent
  [ "$(grove_rooms_json "$r")" = '{"ws_new":"/wt/a"}' ]
  run cat "$C2/calls.log"
  [ "${lines[0]}" = "workspace create --name feat/a --cwd /wt/a --json" ]
  [[ "${lines[1]}" == "terminal term_new send --text export GROVE_WORKTREE_PATH=/wt/a GROVE_REPO_PATH=$r GROVE_VERSION="*"; claude --wait none" ]]
  [ "${#lines[@]}" -eq 2 ]
}

@test "v2 spawn: a failed send closes the new tab and drops its record (no half-made room)" {
  source "$GROVE"
  _fake_cmux2; touch "$C2/send-fails"
  local r="$BATS_TEST_TMPDIR/spawnfail"; git init -q -b main "$r"
  GROVE_CMUX_DIALECT=v2
  run grove_cmux_spawn "$BATS_TEST_TMPDIR/cmux2" feat/a /wt/a "claude" /wt/a "$r"
  [ "$status" -eq 1 ]
  [[ "$output" == *"could not start the agent in ws_new"* ]]
  grep -qx 'workspace ws_new close' "$C2/calls.log"
  [ "$(grove_rooms_json "$r")" = '{}' ]
}

@test "v2 spawn: a create reply without a workspace id fails without further calls" {
  source "$GROVE"
  _fake_cmux2; echo '{"code":"usage.invalid"}' > "$C2/create.json"
  local r="$BATS_TEST_TMPDIR/spawnnoid"; git init -q -b main "$r"
  GROVE_CMUX_DIALECT=v2
  run grove_cmux_spawn "$BATS_TEST_TMPDIR/cmux2" feat/a /wt/a "claude" /wt/a "$r"
  [ "$status" -eq 1 ]
  [ "$(wc -l < "$C2/calls.log" | tr -d ' ')" = 1 ]
}

@test "v2 launch line: exports the identity, runs the launch, stays short (issue #26)" {
  source "$GROVE"
  local long; long="/Users/$(printf 'x%.0s' {1..60})/.worktrunk/worktrees/$(printf 'y%.0s' {1..60})/feature-branch-name"
  local pf; pf=$(grove_prompt_tmpfile "$(printf 'p%.0s' {1..5000})")
  local line; line=$(grove_v2_launch_line "$long" "/Users/me/repo with space" "$(GROVE_COMMAND=echo grove_build_launch "$pf")")
  [ "${#line}" -lt 1024 ]
  run bash -c "$line; printf '|%s|%s' \"\$GROVE_WORKTREE_PATH\" \"\$GROVE_REPO_PATH\""
  [ "$status" -eq 0 ]
  [[ "$output" == *"|$long|/Users/me/repo with space" ]]
  [ ! -e "$pf" ]
}

@test "v2 groups/style/close/focus: selector-first 2.0 syntax" {
  source "$GROVE"
  _fake_cmux2
  echo '[{"id":"grp_a","name":"grove","color":null,"icon":null}]' > "$C2/groups.json"
  GROVE_CMUX_DIALECT=v2
  run grove_ensure_group "$BATS_TEST_TMPDIR/cmux2" grove /repos/grove ws_9
  [ "$status" -eq 0 ]; [ "$output" = grp_a ]
  run grove_ensure_group "$BATS_TEST_TMPDIR/cmux2" newrepo /repos/newrepo ws_9
  [ "$output" = grp_new ]
  STYLE_COLOR=x; grove_apply_style "$BATS_TEST_TMPDIR/cmux2" grp_a grove "$BATS_TEST_TMPDIR"
  grove_cmux_close "$BATS_TEST_TMPDIR/cmux2" ws_9
  grove_cmux_focus "$BATS_TEST_TMPDIR/cmux2" ws_9
  run grep -v 'list' "$C2/calls.log"
  [ "${lines[0]}" = "workspace group grp_a add --workspace ws_9" ]
  [ "${lines[1]}" = "workspace group create --name newrepo --reuse --json" ]
  [ "${lines[2]}" = "workspace group grp_new add --workspace ws_9" ]
  [[ "${lines[3]}" == "workspace group grp_a update --color #"* ]]
  [ "${lines[4]}" = "workspace group grp_a update --clear-icon" ]
  [ "${lines[5]}" = "workspace ws_9 close" ]
  [ "${lines[6]}" = "workspace ws_9 focus" ]
}

@test "v2 listings: all or nothing — one failed call fails the listing" {
  source "$GROVE"
  _fake_cmux2
  GROVE_CMUX_DIALECT=v2
  run grove_cmux_groups_json "$BATS_TEST_TMPDIR/cmux2"; [ "$status" -eq 0 ]
  echo 'garbage' > "$C2/ws.json"
  run grove_cmux_groups_json "$BATS_TEST_TMPDIR/cmux2"; [ "$status" -ne 0 ]
  echo '{"code":"x"}' > "$C2/tree.json"
  run grove_cmux_workspaces_json "$BATS_TEST_TMPDIR/cmux2"; [ "$status" -ne 0 ]
}

@test "rooms_prune: drops records of tabs closed in every session, keeps live ones; failed listing prunes nothing" {
  source "$GROVE"
  _fake_cmux2
  local r="$BATS_TEST_TMPDIR/prune"; git init -q -b main "$r"
  grove_room_write "$r" ws_live /wt/a
  grove_room_write "$r" ws_dead /wt/b
  echo 'oops' > "$C2/ws.json"
  grove_rooms_prune "$BATS_TEST_TMPDIR/cmux2" "$r"
  [ "$(grove_rooms_json "$r" | jq -c 'keys')" = '["ws_dead","ws_live"]' ]
  echo '[{"id":"ws_live","session":"other"}]' > "$C2/ws.json"
  grove_rooms_prune "$BATS_TEST_TMPDIR/cmux2" "$r"
  [ "$(grove_rooms_json "$r" | jq -c 'keys')" = '["ws_live"]' ]
  grep -qx -- '--all-sessions workspace list --json' "$C2/calls.log"
  # a record written while the listing is taken (concurrent grove go) survives
  NEWREC="$(grove_rooms_dir "$r")/ws_racer" grove_rooms_prune "$BATS_TEST_TMPDIR/cmux2" "$r"
  [ "$(grove_rooms_json "$r" | jq -c 'keys')" = '["ws_live","ws_racer"]' ]
}

# _rm2_setup — the #49 fixture (real repo, room test/a switched to test/b,
# wt stub) driven through a cmux 2.0 stub instead: tab ws_room titled test/a
# in group grp_repo, its identity in a room record.
_rm2_setup() {
  _rm49_setup
  _fake_cmux2
  cp "$BATS_TEST_TMPDIR/cmux2" "$R/bin/cmux"
  cat > "$C2/ws.json" <<'JSON'
[{"id":"ws_head","name":"repo","group_id":"grp_repo"},
 {"id":"ws_room","name":"test/a","group_id":"grp_repo"}]
JSON
  cat > "$C2/tree.json" <<JSON
[{"id":"ws_head","name":"repo","group_id":"grp_repo","panes":[{"tabs":[{"content_kind":"terminal","cwd":"$REPO49"}]}]},
 {"id":"ws_room","name":"test/a","group_id":"grp_repo","panes":[{"tabs":[{"content_kind":"terminal","cwd":"$WT_A"}]}]}]
JSON
  echo '[{"id":"grp_repo","name":"repo","color":null,"icon":null}]' > "$C2/groups.json"
  source "$GROVE"; grove_room_write "$REPO49" ws_room "$WT_A"
}
_closed2() { grep -E '^workspace ws_[a-z]+ close' "$C2/calls.log" || true; }

@test "rm on cmux 2.0: a switched room is found by its room record, removed by path, tab closed, record dropped" {
  _rm2_setup
  # the room's shell sits in the main checkout: the cwd rung can't find it, only the record
  sed -i.bak "s#\"cwd\":\"$WT_A\"#\"cwd\":\"$REPO49\"#" "$C2/tree.json"
  _grm49 test/a
  [ "$status" -eq 0 ]
  [[ "$output" == *"resolved from workspace ws_room's record"* ]]
  [ "$(grep '^remove' "$R/wt.log")" = "remove $WT_A -y" ]
  [ "$(_closed2)" = "workspace ws_room close" ]
  [ "$(grove_rooms_json "$REPO49")" = '{}' ]
  run grep -c 'workspace-group\|workspace env' "$C2/calls.log"; [ "$output" = 0 ]
}

@test "rm on cmux 2.0: worktree already gone (wt merge first) → the record outlives it, orphan tab closed" {
  _rm2_setup
  _git49 -C "$WT_A" checkout -q test/a
  _git49 -C "$REPO49" worktree remove --force "$WT_A"
  # 2.0 still reports the shell's last cwd, or none — either way the record decides
  sed -i.bak "s#\"cwd\":\"$WT_A\"#\"cwd\":\"$REPO49\"#" "$C2/tree.json"
  _grm49 test/a
  [ "$status" -eq 0 ]
  [[ "$output" == *"already gone"* ]]
  run grep -q '^remove' "$R/wt.log"; [ "$status" -ne 0 ]
  [ "$(_closed2)" = "workspace ws_room close" ]
}

@test "rm on cmux 2.0: a renamed tab is still found by its room record (#18)" {
  _rm2_setup
  _git49 -C "$WT_A" checkout -q test/a
  sed -i.bak 's/"name":"test\/a"/"name":"renamed by hand"/' "$C2/tree.json" "$C2/ws.json"
  _grm49 test/a
  [ "$status" -eq 0 ]
  [ "$(_closed2)" = "workspace ws_room close" ]
}

@test "rm on cmux 2.0: a same-titled tab whose record names another live worktree is left open (#49)" {
  _rm2_setup
  _git49 -C "$REPO49" worktree add -q -b other "$R/wt/other" main
  grove_room_write "$REPO49" ws_room "$R/wt/other"
  _git49 -C "$WT_A" checkout -q test/a
  _grm49 --path "$WT_A" test/a
  [[ "$output" == *"belongs to worktree $R/wt/other"*"leaving it open"* ]]
  [ -z "$(_closed2)" ]
}

@test "cmux_detect: sets the dialect from a live listing; a failed listing leaves it unset (= 0.6x)" {
  source "$GROVE"
  _fake_cmux2
  GROVE_CMUX_DIALECT=""
  grove_cmux_detect "$BATS_TEST_TMPDIR/cmux2"
  [ "$GROVE_CMUX_DIALECT" = v2 ]
  GROVE_CMUX_DIALECT=""
  echo '{"workspaces":[]}' > "$C2/ws.json"
  grove_cmux_detect "$BATS_TEST_TMPDIR/cmux2"
  [ "$GROVE_CMUX_DIALECT" = v1 ]
  GROVE_CMUX_DIALECT=""
  echo 'cmux: connection refused' > "$C2/ws.json"
  run grove_cmux_detect "$BATS_TEST_TMPDIR/cmux2"; [ "$status" -ne 0 ]
  [ -z "$GROVE_CMUX_DIALECT" ]
}

@test "0.6x spawn: the same single create call as before (env stamp + --command); no ref → failure" {
  source "$GROVE"
  _fake_cmux '{"groups":[]}'
  local bin="$BATS_TEST_TMPDIR/cmux" log="$BATS_TEST_TMPDIR/cmux.log"
  printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$*" >> %q\nprintf %%s "${CREATE_REPLY}"\n' "$log" > "$bin"
  CREATE_REPLY='{"workspace_ref":"workspace:7","surface_ref":"surface:1"}' \
    run grove_cmux_spawn "$bin" feat/a /wt/a 'claude "$p"' /wt/a /repo
  [ "$status" -eq 0 ]; [ "$output" = workspace:7 ]
  [ "$(cat "$log")" = "workspace create --cwd /wt/a --name feat/a --command claude \"\$p\" --env GROVE_WORKTREE_PATH=/wt/a --env GROVE_REPO_PATH=/repo --env GROVE_VERSION=$GROVE_VERSION --json" ]
  [ ! -e "$BATS_TEST_TMPDIR/.git" ]                                   # no room record on 0.6x
  CREATE_REPLY='{"error":"x"}' run grove_cmux_spawn "$bin" feat/a /wt/a claude /wt/a /repo
  [ "$status" -eq 1 ]
}

@test "restyle: a failed cmux group listing is an error, not 'no group yet'" {
  local d="$BATS_TEST_TMPDIR/restylefail"; mkdir -p "$d/bin"
  git init -q -b main "$d/repo"
  printf '#!/usr/bin/env bash\necho "cmux: connection refused" >&2\nexit 1\n' > "$d/bin/cmux"
  chmod +x "$d/bin/cmux"
  cd "$d/repo"
  run env GROVE_CMUX="$d/bin/cmux" "$GROVE" restyle
  [ "$status" -ne 0 ]
  [[ "$output" == *"could not list cmux groups"* ]]
  [[ "$output" != *"no cmux group"* ]]
}
