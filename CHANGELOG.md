# Changelog

All notable changes to grove are documented here. Format follows
[Keep a Changelog](https://keepachangelog.com/); versions follow
[SemVer](https://semver.org/).

## [Unreleased]

### Fixed
- **grove works with cmux 2.0, and still with cmux 0.64/0.65.** cmux 2.0 replaced its
  CLI — no `workspace-group` commands, no `workspace env`, no `create --command/--env`,
  new listing shapes, no group anchors — so `grove go` died at "cmux workspace create
  failed", `grove rm` found no tab and `grove restyle` found no group. grove now detects
  which CLI it is driving (from the shape of `cmux workspace list --json`) and routes
  every cmux call through one wrapper per verb; on 0.6x each wrapper issues exactly the
  call grove made before. On 2.0, `grove go` creates a plain shell tab and types the
  launch line into it (exporting `GROVE_WORKTREE_PATH`/`GROVE_REPO_PATH`/`GROVE_VERSION`
  first, so the shell and the agent still see them; a tab added later does not), files it
  in the repo's group by name (2.0 groups have no anchor tab, so none is created at the
  main checkout), and closes the half-made tab if writing its record or starting the
  agent fails. Because
  2.0 can't store per-workspace env, grove's record of which worktree a tab belongs to
  (#18, #49) is kept in `.git/grove/rooms/<tab id>` in the repo's shared git dir: private
  to git, invisible in the sidebar, and outliving the worktree so `wt merge` → `grove rm`
  still closes the leftover tab. `grove rm` deletes the record with the tab, and
  `grove go` prunes records of tabs closed by hand. `grove doctor` says which CLI it
  found. See docs/design.md, "cmux 2.0 — the second CLI dialect".
- **`grove rm` no longer half-reaps a room that switched branches.** A room whose agent
  checked out another branch inside its worktree (stacked PRs, testing a sibling) was
  invisible to `grove rm <branch>`, which looked the worktree up by checked-out branch:
  it printed `no worktree`, closed the tab anyway, and left the worktree and both local
  branches behind (#49). `grove rm` now resolves the worktree from grove's own record of
  the room first — the `GROVE_WORKTREE_PATH` stamp on the tab titled `<branch>` (or, for an
  unstamped tab, the worktree containing its cwd) — and falls back to `wt list` only without
  one. When no worktree is found, the tab is **left open** and the command exits 1 with the
  tab's recorded path and a `--path` hint (a record naming a worktree that is already gone
  still closes its orphan tab). A switched room is removed by path, and both branches are
  settled: the checked-out one by `wt remove`'s merged-only rule, the room branch by grove
  under a mirror of that rule — deleted only when merged into the default branch
  (squash-aware) or pushed to `origin/<branch>`, kept with the exact `git branch -D`
  otherwise, never when it is the default branch or checked out elsewhere; `-D` and
  `--keep-branch` apply to both. New **`grove rm --path <worktree>`** names the worktree
  directly, and a bare `grove rm` now resolves the current worktree by path. A
  title-matched tab stamped for another live worktree is never closed. `grove rm` typed
  with the checked-out branch instead of the room name also settles the room's branch
  (merged/pushed only), and closing an orphan tab whose room branch is still unmerged
  warns first (a moved worktree reads as gone; use `--path`).
- **A brand-new repo group lists its first workspace again (cmux ≥ 0.65).** `grove go`
  into a repo with no cmux group yet created the group with `workspace-group create
  --from <spawn>`, which on cmux 0.65 *promotes* the spawned workspace to the group's
  anchor instead of filing it under a fresh header — so the sidebar showed the group
  header with no child row and the session was only reachable by clicking the header
  (#47). The group is now created anchor-only (cmux mints the header at the main
  checkout) and the spawn is `add`ed as a member, matching groups that already exist.

### Added
- **`sync.paths` — untracked files carried into worktrees, and guarded on the way
  out.** A new config key (any layer) names repo-relative gitignored paths —
  `{ "sync": { "paths": [".env", ".env.local"] } }` — that every worktree needs but
  git never carries. `grove go` copies them from the main checkout into the new
  worktree before the workspace is created, so the agent's first command already
  sees them. An existing file in the worktree is **never overwritten** (a reused
  worktree keeps its own), and only **gitignored** paths are synced — a tracked path
  is already carried by git, and copying an untracked-but-not-ignored one would
  leave the worktree dirty and make `wt remove` refuse. Absent sources and unsafe
  entries warn and are skipped, never fatal.

  The other half is teardown: `.env` lives only on disk, so git can't preserve it
  and `wt remove`'s dirty-tree refusal is structurally blind to it (it's
  gitignored, therefore never "dirty"). So `grove rm` now diffs each synced path
  against the main checkout **before** removing anything and refuses if any
  differs, reporting per path *what* differs — keys and lengths, never values
  (`--unmask` prints the real colored `git diff`) — enough to judge "I don't
  care about that line" and re-run with `--force`, which removes anyway but keeps
  a one-line warning per diverged path. The check is deliberately stateless: it
  compares against the main checkout rather than a hash recorded at copy time, so
  there's no state file to manage and a rotated `.env` in main also surfaces.
  Deliberately *not* `wt step copy-ignored` (a deny-list that would drag
  `node_modules/`), and worktrunk has nowhere to hang the rm-side guard.
  `grove doctor` lists the configured paths, flagging any absent from the main
  checkout, already tracked, or not gitignored.
- **`grove sync [list|check|add|rm]`** — the same machinery as a verb. Bare
  `grove sync` copies the missing paths into *this* worktree, covering the case
  `grove go` structurally can't: you add `.env` to the main checkout after
  spawning five agents, and the attach gate rightly refuses to re-run `grove go`
  for any of them. `check` runs `grove rm`'s guard on demand and **exits 1** on
  divergence, so it composes into scripts and hooks. `list` reports each path's
  config *and* worktree state (in sync / not copied yet / differs), and is the
  same renderer `grove doctor` uses. `add`/`rm [--local] <path>...` edit
  `.grove.json` (or `.grove.local.json`) so hand-editing a JSON array is
  optional, mirroring what `restyle --color` does for styling: `add` refuses a
  tracked path outright and warns-but-writes on one that isn't gitignored or
  doesn't exist yet, and `--local` **carries the effective list forward** rather
  than writing a one-element array that would silently supersede the committed
  one (jq's `*` replaces arrays).
- `grove go` now **stamps grove's identity into each workspace it creates** via
  per-workspace env (issue #18): `GROVE_WORKTREE_PATH` (canonicalized worktree
  path — the durable match key), `GROVE_REPO_PATH`, and `GROVE_VERSION`, all
  inherited by every shell in the tab (usable by user scripts/hooks). The
  workspace matcher shared by the `grove go` attach gate and `grove rm`'s
  close-target lookup is now **title-first with an env fallback**: a title hit
  costs nothing extra, and on a miss grove sweeps the repo group's members'
  stamped `GROVE_WORKTREE_PATH` (one `cmux workspace env` call each — cmux
  omits env from `workspace list`). This fixes the orphaned-tab incident where
  a branch renamed after `grove go` defeated the title match — the tab keeps
  its creation title but the worktree *path* survives the rename (wt keeps the
  original dir name), so `grove rm` now still finds and closes the tab, and the
  attach gate still refuses a duplicate for a manually-renamed tab. Both
  missing → today's fail-safe behavior, which permanently covers unstamped
  workspaces (legacy, UI-created, or reused/adopted — env is create-time only,
  cmux has no post-hoc setter).
- `grove go` now **adopts orphaned workspaces** after a group dissolution (issue #23).
  Closing a group's anchor tab dissolves the group but leaves its member workspaces
  alive and ungrouped, and recreating the group only attached the newly spawned
  workspace — stranding the survivors. Once the repo group is ensured, `grove go`
  sweeps for workspaces in *no* group whose directory canonicalizes to one of this
  repo's linked worktrees (main checkout excluded) and re-attaches them. Conservative
  and idempotent: workspaces already in any group are never touched, and other repos'
  workspaces never match — so the next `grove go` self-heals the sidebar.
- `grove rm [--force] [-D] [--keep-branch] [--reap] [--no-fetch] [<branch>]` — the
  inverse of `grove go`: tear down a worktree you're done with. grove owns the
  workspace↔branch bridge nobody else knows, so it closes the cmux tab that
  `wt remove`/`wt merge` would otherwise strand, then delegates the git side to
  `wt remove -y`. It defaults to the current worktree's branch and guards the
  primary checkout (never dissolves the group). It **removes the worktree first,
  then closes the tab** — so running it from inside the worktree's own tab can't
  kill grove before the removal runs. Safe by default via `wt`: it refuses a dirty
  tree without `--force` and deletes the branch only when merged — squash-aware
  (wt's six-condition check), with `origin/<default>` fetched first so a branch
  squash-merged moments ago already counts as merged (`--no-fetch` opts out). An
  unmerged branch is kept, never deleted, unless `-D`/`--force-delete`
  (`--keep-branch` maps to `wt remove --no-delete-branch`; `--reap` kills stray
  processes in the worktree; `-y` skips only worktrunk's hook-approval prompts,
  matching `grove go`).
- `grove go <branch> [prompt...]` — create a worktree and spawn a cmux workspace
  running Claude on the prompt, filed under the repo's sidebar group.
- `grove go` now branches **brand-new** worktrees from a freshly fetched
  `origin/<default>` instead of the stale local default (issue #14). It detects the
  default branch from `origin/HEAD` (no network), fetches just that one ref, and hands
  `wt --base origin/<default>` — so agents start from current code and PRs don't need
  rebasing. Two new flags (grove go's first flag parsing): `--base <ref>` overrides the
  base (e.g. `@` for current HEAD, or the local default when you have unpushed commits),
  and `--no-fetch` stays offline. Materialize/reuse of existing branches is untouched
  (they have history → no base to choose), and every failure (no `origin/HEAD`, fetch
  failure) degrades gracefully to the local default rather than hard-failing.
- `grove go` now **resolves-or-creates** the worktree instead of always running
  `wt switch -c` (which dead-ended on a branch/worktree that already existed,
  issue #2). Two orthogonal guards run first: a **fail-fast cmux gate** stops with
  a clear message if a workspace in the repo's group is already attached to the
  branch (keyed on workspace title, scoped to the group), and a **primary-checkout
  guard** refuses to spawn into the group header (the repo's main checkout). The
  worktree itself is then reused if present, materialized if the branch exists, or
  created otherwise — so revisiting a branch reopens it rather than failing.
- Layered config store — a single resolver all of grove reads through. Four layers,
  low → high: `${XDG_CONFIG_HOME:-~/.config}/grove/config.json` (machine-wide),
  `<repo-root>/.grove.json` (committed), `<repo-root>/.grove.local.json` (gitignored,
  personal), and an optional per-keypath `ENV_VAR`. Files deep-merge with jq's `*`
  (last layer wins per key, arrays included); missing files are skipped and an invalid
  layer is warned about and skipped. Group color/icon now resolve through the store, so
  they can be set in any layer. `grove init` gitignores `.grove.local.json` when run
  inside a repo.
- Per-repo group color/icon. Each repo's cmux group gets a deterministic, contrast-
  safe OKLCH color (hashed from the repo name) for at-a-glance scanning. Override via
  a `<repo-root>/.grove.json` (`{ "color"?, "icon"? }`) read from the worktree you run
  grove in — so it's committable on your branch. `color` accepts `#RRGGBB`, `"auto"`,
  or `"inherit"` (clear); `icon` is an SF Symbol, and both attributes fully reconcile
  (removing a key reverts grove's imperative state for it). Style is re-applied on every
  `grove go` (so it survives cmux group recreation), or on demand with `grove restyle` —
  which also accepts `--color #RRGGBB|auto|random|inherit` and `--icon <symbol>|none` to
  write `.grove.json` for you (`--color random` stamps a random palette color). grove
  sets color/icon via cmux's imperative API and never writes `cmux.json`; `byCwd` stays
  yours for umbrellas.
- Configurable agent invocation through the config store. `agent.command` (the
  executable, default `claude`) and `agent.args` (an array of argv tokens passed
  before the prompt) are read from any config layer; `grove go` quotes each token
  with `printf %q`. `grove doctor` checks the resolved command rather than a
  hardcoded `claude`.
- `grove init [--with-multi-account]` — optional wiring: cmux Claude plugin,
  `wt go` alias, and an opt-in direnv multi-account hook.
- `grove doctor` — dependency and wiring check.
- Homebrew formula and `curl | sh` installer.

### Fixed
- **`grove rm` closes the workspace again on cmux ≥ 0.65.** cmux now refuses to
  close a workspace with a running process (`confirmation_required`) unless passed
  `--force`, and a grove tab always has Claude running — so the close silently
  failed with "could not close workspace (already gone?)". grove now closes with
  `--force` (cmux 0.64 accepts and ignores the flag), falling back to a plain
  close on a cmux that rejects it, and when both attempts fail the warning
  carries cmux's own error text instead of swallowing it.
- **The env-stamp sweep now finds a tab dragged out of its repo group.** The
  shared matcher's `GROVE_WORKTREE_PATH` fallback (issue #18) swept only the
  repo group's members, so a workspace moved to another group — or to no group —
  was invisible to it: `grove rm` reported "no cmux workspace attached" and left
  the tab open, and the `grove go` gate could have spawned a duplicate. The
  sweep now runs the repo group's members first, then every other workspace
  (tabs whose `current_directory` matches the worktree ahead of the rest, so
  the common case costs about one extra `workspace env` call). Safe by
  construction: the stamp is a machine-unique canonicalized worktree path, so —
  unlike the title match, which stays group-scoped — the wider reach cannot
  false-match across repos. `grove rm`'s close line notes when the tab had left
  the group, and refuses (with an explanation) to close a strayed tab that now
  anchors some *other* group, since closing an anchor dissolves its group; if
  the group listing itself failed, it declines to close a matched tab at all
  rather than act without anchor knowledge.
- **`grove go` / `grove rm` broke on worktrunk ≥ 0.77.** `wt list --format json`
  now defaults to a schema-2 envelope (`{schema, items: [...]}`, path under
  `.worktree.path`), so the lookup died with `jq: Cannot index number with string
  "branch"` → "could not query worktrees". grove now normalizes both shapes in one
  place (`grove_worktrees`), so older wt and `[list] json-schema = 1` keep working.
  Worktree-less branch rows (`path: null`) no longer resolve to the string `null`.
- **`grove go` no longer "reuses" a worktree whose directory is gone.** wt still
  lists a registered-but-deleted worktree with its path; grove spawned the agent
  there (and `sync.paths` recreated it as a plain directory). It now stops and
  points at `git worktree prune`.
- **An empty dotenv placeholder was a conflict, not a gap to fill**
  ([#36](https://github.com/jlopez/grove/issues/36)). `.env.example` ships
  `DEEPINFRA_API_KEY=`, the main checkout inherits the empty line, the real key
  gets pasted into the worktree — and `grove sync` reported `differs (main 0
  chars, worktree 32 chars)` and refused. Empty (`KEY=`, `KEY=""`, `KEY=''`,
  `KEY= # paste here`) on one side and set on the other is now the placeholder
  being **filled**, in either direction: the empty line is replaced in place by
  the other side's (position and the comment above it kept, an `export` prefix
  and CRLF preserved), and the report names the key, never the value. Empty on
  both sides is nothing to fill. Only two *different non-empty* values conflict,
  and a conflict still writes nothing — not even the fills. Values now also
  compare with an unquoted trailing `# comment` dropped (bash / python-dotenv
  semantics), so `KEY=foo # prod` and `KEY=foo` agree.
- **`grove sync check` and the `grove rm` guard printed the secrets they exist
  to protect** ([#37](https://github.com/jlopez/grove/issues/37)). Both showed
  the full unified diff of each synced path — into a terminal that may be
  screen-shared, logged, or read into an agent transcript (which is how two live
  tokens ended up in one the night the feature merged). Both are now **masked
  by default**: a dotenv file is reported per key (`KEY: only in main` /
  `only in worktree` / `differs (main N chars, worktree M chars)`, and `empty in
  main, worktree N chars ('grove sync' fills it)` for a placeholder), a
  directory per entry, and anything else as the stripped diff with every
  `-`/`+` line replaced by its length (`- [21 bytes]`) and the context lines
  dropped — a neighbour both sides agree on is still a secret. Hunk headers stay
  stripped of git's function context either way. `--unmask` on `grove sync
  check` and `grove rm` prints the real colored diff; `grove rm --force
  --unmask` shows it and removes.
- **An unreadable synced file read as "differs", not "could not compare".** git
  reports an unreadable side of `diff --no-index` as a plain difference (exit
  1), so the guard's fail-closed branch never fired for it, and the dotenv
  parser then spewed `Permission denied`. `grove_sync_differs` checks
  readability itself now and fails closed. Found because 13 sync tests re-ran
  `set +eu` *after* sourcing grove (which re-enables errexit), leaving only
  their last line asserted; they assert every line again.
- **`sync.paths` assumed the main checkout was the origin of every synced path**
  ([#34](https://github.com/jlopez/grove/issues/34)). A path is naturally *born*
  on the branch that introduces it, so `grove sync add 260916-book-club/.env`
  from a feature worktree printed `absent from the main checkout (skipped)`, did
  nothing, and left `grove rm` demanding `--force` — the guard rightly seeing a
  secret that existed nowhere else. Bare `grove sync` now fills the gap **in
  whichever direction it finds it**, with the never-overwrite rule intact: only
  which side may be the *source* changed. Seeding prints `seeded the main
  checkout from this worktree: <path>`, a directory `sync.path` is resolved per
  entry, and `grove sync add` runs the same gap-fill immediately so the case that
  motivated the issue is one command. The disqualifiers (`ls-files`,
  `check-ignore`) are now checked on **both** roots — the receiving side is the
  one that would be left dirty, and a path git tracks there must not be silently
  resurrected. `grove go` deliberately stays one-way.
- **A `.env` both sides have is merged by key, not reported as a wall of diff.**
  When both sides of a divergence parse as dotenv (blank / `#` comment /
  `[export ]KEY=VALUE`, CRLF tolerated), keys present on one side only are
  **appended verbatim** to the other — each file keeps its own order, comments
  and quoting, and nothing already written is rewritten. Values compare
  normalized, so `KEY=foo`, `KEY="foo"` and `KEY='foo'` are not a conflict. A key
  both sides define with genuinely different values *is*: that path is left
  untouched on both sides and `grove sync` exits **1** — after processing every
  other path — reporting `KEY: differs (main 9 chars, worktree 3 chars)`: the
  keys, **never the values**, so a sync on a screen-shared or logged terminal
  can't spray a `.env` across it. `grove sync check --unmask` still shows the
  full diff when you ask for it. Anything that
  isn't dotenv-shaped (multi-line values, JSON, a symlink, any NUL byte) keeps
  the old behaviour: warn and point at `grove sync check`. Consequently the
  teardown guard treats two dotenv files with the same keys and values as in
  sync, so `grove rm` passes after a merge; the knowing cost is a comment that
  exists only in the worktree no longer stopping the removal.
- **The sync diff leaked a neighbouring secret through the hunk header.** git
  appends "function context" to every `@@` line — the nearest preceding line that
  looks like a definition, which in a `.env` is *the line above the change*. So
  `grove sync check` (and `grove rm`'s refusal) printed
  `@@ -4,5 +4,5 @@ ABS_TOKEN=eyJhbGciOi…`, pasting an unrelated secret onto the
  one line most likely to be quoted into a summary or chat. Hunk headers now keep
  their line numbers and drop everything after the second `@@`.
- **The teardown guard decided divergence from whether a diff *printed*, not from
  git's exit status** — so `grove rm` deleted the worktree in three reachable
  cases where `git diff --no-index` reports a difference while emitting nothing:
  a file↔directory type change (exit 1, zero bytes), an unreadable file (exit
  128, zero bytes), and a `.gitattributes` `diff=` driver that redacts both sides
  to identical text. Comparison now goes through one `grove_sync_differs`
  returning same / differs / **could-not-compare**, with the last failing closed
  and `--no-textconv` so a redacting driver can't blind the guard protecting the
  file. `grove sync check` and `grove sync list` share that function and can no
  longer disagree about the same file.
- **`sync.paths` is resolved as the union across roots**, not from a single one.
  `.grove.local.json` is gitignored, so it exists only where it was written
  (normally the main checkout) and is absent from every fresh worktree — a
  worktree-rooted read resolved to *no paths at all*, silently disabling the
  guard for exactly the `grove sync add --local` workflow. `grove rm` now unions
  the invoking worktree, the worktree being torn down, and the main checkout.
  The guard is monotone in candidates by design: an extra one costs a `git diff`
  and is skipped when absent; a missing one loses a secret.
- **`grove sync add` no longer promotes personal paths into the committed file.**
  Seeding the write from the merged list ran the layering backwards, copying
  `.grove.local.json` and XDG entries into the shared `.grove.json`. Only
  `--local` seeds from the effective list (where array-replace semantics require
  it); the committed file seeds from its own.
- **`grove sync rm` reported success for a write that didn't take effect** when a
  higher-precedence layer still listed the path. The effective list is now
  re-derived after every write and any unmoved path is called out.
- **A malformed `.grove.json` was silently overwritten**, discarding `color`,
  `icon` and `agent` keys; the write now refuses. A wrong-typed `sync` key
  (`{"sync": "x"}`) crashed jq with a raw error instead of degrading to "nothing
  configured".
- Diff rendering fixes: a **directory** `sync.path` showed anonymous hunks with no
  filenames; a **mode-only** change printed an empty body under a message that
  was factually wrong; **binary** files leaked the absolute paths the header
  stripping exists to hide; `awk` aborted mid-stream on bytes invalid in the
  ambient locale (now `LC_ALL=C`); and the "diff truncated" notice counted raw
  lines rather than printed ones, so it could claim truncation that hadn't
  happened.
- `grove sync check|list` reject stray arguments instead of silently discarding
  them, and a relative symlink that lands dangling in the worktree is warned
  about.
- `grove go` now delivers the prompt to the agent **via a temp file** instead of
  inlining it in the typed launch command (issue #26). cmux *types* the launch
  line into the new workspace's pty, whose canonical-mode input buffer caps a
  line at ~1KB — so long prompts (routine for agent-generated briefs) were
  silently truncated and the launch lost. The prompt is written to a private
  `mktemp` file outside the worktree (which must stay clean for `wt remove`),
  and the typed line reads and immediately reclaims it
  (`p=$(cat -- <file>) && rm -f -- <file> && claude "$p"`), staying short and
  length-invariant regardless of prompt size. The file path is used whenever a
  prompt is present — one code path, no length threshold; an empty prompt keeps
  the bare-agent launch, and `GROVE_COMMAND=echo` still prints the prompt for
  safe testing.
- `grove rm` no longer dissolves a cmux group whose **anchor** is the tab being
  closed (issue #22). The primary-checkout guard assumed the anchor is always
  the repo-header workspace at the main checkout — true for grove-created
  groups, but a legacy or UI-created group can be anchored on any member tab,
  and closing the anchor dissolves the group and orphans its members (cmux
  contract). `grove rm` now compares the close target against the group's
  `anchor_workspace_ref` and, on a match, first **re-anchors** the group to the
  repo header at the main checkout — reusing a member workspace already there,
  or creating the header as `grove go` does — and verifies the anchor actually
  moved before closing. If re-anchoring fails, it refuses to close the tab
  (with a clear warning) rather than dissolve the group.
