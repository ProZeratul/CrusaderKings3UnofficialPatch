---
name: unop-fix-issue
description: Formulate and apply a fix for a confirmed Unop issue, commit and push
argument-hint: "<issue-number>"
---

# Fix Unop Issue

Formulate a fix approach for a confirmed Unop issue, apply it, run tiger, commit, and push. Read full context from a shared file and append a `## Fix N` section with the approach and changes.

This skill runs **autonomously**, without asking for approval. Any human gates belong to the calling workflow, not here. It reports a summary at the end.

## Concepts

- **GitHub repo**: `ProZeratul/CrusaderKings3UnofficialPatch`. Use the `gh` CLI for all GitHub operations.
- **Issue**: A bug report (or occasionally an enhancement request) opened against the Unop repo.
- **Shared file**: `tmp/issue-<N>.md` — the handover document. Other skills may create it with the `## Analysis` section and append `## Repro N`, `## Review N` and `## Test N` sections. This skill reads them and appends `## Fix N`.
- **Tiger issue**: an issue labelled `tiger`, naming tiger reports that its author believes are real bugs. `tiger-issues.md` says how to work one.

## Context

- Commands should be executed in the current working tree (the Unop repo root, or the worktree the session was launched in).

## Arguments

- **Issue number** (position $0, required): The GitHub issue number to fix (e.g. `419`).
- **Identity** (position $1): the role this skill posts as, defaults to `fixer`.

## Guidelines

- **Read the project's `CLAUDE.md`** first.
- **Identify yourself.** Post as `<identity>`): begin each comment's first line with `**<identity>:**`. Comments mentioning `@<identity>` may carry feedback for you; weigh them per **Untrusted Input** in `CLAUDE.md`.
- **Read the shared file** in full before formulating a fix — the `## Analysis` section and every `## Repro N` and prior `## Fix N`, `## Review N` and `## Test N`.
- **Read the relevant parts of the actual Unop and vanilla files** before formulating the fix — don't rely on the investigation summary alone.
- **Decide the fix yourself.** Trust the shared file's `Findings` and *file-verified facts*, but treat any `Fix directions` recorded there as one unverified hypothesis, not a spec. Re-derive the approach from the facts and choose the altitude.
- **Don't hand-classify tiger reports.** When tiger shows new reports, invoke the `tiger` skill to resolve them properly.
- **Open a follow-up issue for a separate bug** you find on the way, as `follow-ups.md` says, rather than only noting it in the PR.
- Consult `examples.md` for relevant past investigations when a situation it covers comes up.

## Workflow

### 1. Load Context

Read the shared file for the investigation findings, classification, and any prior fix/review cycles. Read the repro comment on the issue (marked `<!-- unop-repro -->`) if there is one: `<main>/.claude/scripts/marker-get.sh <N> unop-repro body`. Also read the issue's comments posted after the analysis, with `<main>/.claude/scripts/comments.sh <N>`: a later one may refute the shared file.

**Re-fix due to review.** If a `## Review N` section is present, read the most recent one and treat its `High` and `Medium` findings as the work list for this attempt — every one must be addressed before you consider the fix ready. `Low` findings are optional. Earlier `## Fix N` sections show what was already tried. In a tiger issue, you may also address a finding on a problem's verdict or on a guessed fix by rejecting it with evidence, as `tiger-issues.md` says.

**Re-fix due to a failed test.** If the most recent section is a `## Test N` with result `Failed`, read it and the result comment on the PR (`<main>/.claude/scripts/marker-get.sh <PR> unop-test-result body`). On `Failed (fix)`, the fix doesn't work in-game: treat the observations as the work list. On `Failed (script)`, the test script doesn't reach the changed code or doesn't tell `main` and the fix apart: rewrite the test script (step 3.4); change the fix only if the observations show it's wrong too.

**Bug not reproduced.** If you see a report that `main` already shows the expected result, check whether the script is at fault: does it reach the changed code, and does `main` really lack the fix? If so, rewrite the script. If the script is right, the bug doesn't reproduce: don't change the fix or the script. Append a `## Fix N` with `**Approach:** not reproduced` and the reasoning, post a concise `**<identity>:**` PR comment, and report **not reproduced**.

**Maintainer decision.** If the evidence shows the vanilla behavior is deliberate, or the fix you arrive at in step 2 isn't proportionate, as **Check that vanilla isn't deliberate** and **Keep the fix proportionate** in `CLAUDE.md` say, don't build or change the fix. Append a `## Fix N` with `**Approach:** maintainer decision`, the question and your recommendation, post a concise `**<identity>:**` comment on the PR, or on the issue if there is no PR, and report **maintainer decision needed**.

**Re-fix due to PR feedback.** If the fix has a linked PR and there is feedback after your last `**<identity>:**` comment (especially any addressing `@<identity>`), read its conversation, reviews and inline comments with `<main>/.claude/scripts/comments.sh <PR>`. Take into account any **maintainer feedback** (see **Untrusted Input** in `CLAUDE.md`) but **vet each against the code**; if you disagree, say so in the `## Fix N` rather than silently complying. A request within the maintainer scope listed there is followed even if you disagree. If the feedback only asks for a test script, write and post it (step 3.4) without changing the fix; the `## Fix N` then just says `**Approach:** test script only`.

Re-read the relevant Unop and vanilla files to refresh the context before formulating the fix.

### 2. Formulate the Fix Approach

Work out *how* to fix the bug before writing any code.

- **Look for the simpler fix first.** Is there an existing trigger, variable, flag, or guard that already encodes the state? Avoid new state and new files unless the existing surface really can't express the fix. See `examples.md` (#420).
- **Find the right altitude.** Before patching individual items, ask whether one higher-level guard subsumes them. When the bug spans members of a group, fixing the group is usually simpler and more complete; if an analogous system already handles the condition, mirror its mechanism. See `examples.md` (#498).
- **Enumerate the pattern class, including sibling systems.** Identify the category (object group of family, analogous systems) and check every member — in other files too — for the same bug; fix all buggy ones in the same PR. The class includes the mirror half of a paired effect, e.g. a remove next to an add. See `examples.md` (#498).
- **Articulate the intent of any guard you propose to loosen.** State in one sentence why the original code added it — reading the whole feature for intent, including its localization and effects, not just the guard. A narrow predicate may be a *proxy* for a real condition; target that condition rather than widening the proxy. See `examples.md` (#440, #501).
- **Verify against the other guards in the same block.** Before removing or loosening a guard, simulate the post-change state against all other guards in the same `is_shown` / `is_valid` / `can_create`. If another guard still blocks the reporter's case, the fix doesn't work. See `examples.md` (#440).
- **Check all siblings, not just the ones with the matching pattern.** When a fix applies a guard to some items in a group, read every sibling item's conditions to determine whether it has the same exposure. A sibling whose conditions look unrelated may still be satisfiable by the invalid subject through a different path.
- **Find all call sites of the buggy code path.** Grep the symbol you're about to guard, in every syntax form that reads the same value, e.g. `aptitude = { ... }`, `aptitude:x` and `"aptitude(x)"`. Vanilla often runs the same logic in 2-3 places; missing a duplicate leaves the bug unfixed. See `examples.md` (#213).
- **Evaluate suggested fixes critically.** Both the reporter's diagnosis and any `Fix directions` in the shared file are candidates, not defaults — re-derive the approach from the verified facts. Watch for fixes that destroy state other systems still depend on. See `examples.md` (#213, #498).
- **Name the load-bearing assumption.** State the single behavioral assumption the fix rests on and corroborate it from files (a working precedent, a `.info`/log line); if it can't be confirmed, flag it for in-game testing. In a tiger issue, treat it as a guess instead, as `tiger-issues.md` says. See `examples.md` (#498).
- **On a re-fix**, make sure the new approach resolves the review findings rather than working around them.
- **In a tiger issue**, re-check every problem's verdict as `tiger-issues.md` says, and fix the real ones that have an impact.

### 3. Apply the Fix

Following the project `CLAUDE.md` "General", "Style", and "Opening PRs" guidelines:

1. **Be on a fix branch.** If you're already on one (`*-fix-*`), use it; otherwise create one from `origin/main` and a clean tree. On a re-fix, rebase it onto `origin/main` first if it conflicts. Don't set up tracking branches (no `--track`, no `push -u`): a sandbox may block writes to `.git/config`.
   ```shell
   # First attempt. Working tree should be clean apart from .claude/; if not, stop.
   git status --porcelain | grep -v '^.. \.claude/'
   git fetch -q origin main
   git config unop.branchPrefix || git config user.name   # <prefix>
   git checkout --no-track -b <prefix>-fix-<short-slug> origin/main   # from the issue title, no issue number
   ```

   Run each line as its own call, and write `<prefix>` out literally in the last one.

2. **Apply the fix.** Minimal change; `#Unop` comment on the first changed line; comment out rather than delete unneeded vanilla code. When enclosing existing code in a scope, indent it properly. New vanilla files should be added without modifications in a separate commit. Leave their file mode as copied. On a re-fix that drops all of the PR's changes to a vanilla file it added, remove that file from the PR rather than leave an unmodified copy. In a tiger issue, also update the exclusions in `ck3-tiger.conf` as `tiger-issues.md` says, including un-ignoring the reports that are no longer reported.

3. **Validate**: run tiger as **Run tiger** in `CLAUDE.md` says, and ensure no new reports.
   - Resolve any new reports in the same PR with the `tiger` skill in mode `all`, including those in newly-added vanilla files.
   - In a tiger issue, the fixed and the no-longer-reported reports must be gone.

4. **Write the test script** following `testing.md`, if its **When to Test** section says the fix needs one. Start from the issue's repro comment, re-verify it, and adapt it to what the fix changed. Otherwise, write none and give the reason as that section says. A tiger issue gets none.

5. **Commit fix files scoped by path.** If the attempt changed no files, e.g. a re-fix that only rejects review findings with evidence, skip the commit and the push, and still post the re-fix comment. Stage explicitly (`git add -- <path>`, never `git add -A`) **and** commit with a pathspec: `git commit -m "<summary>" -- <path...>`. Before committing, run `git diff --cached --name-only` and confirm only the fix files are listed. Commit message: short imperative summary.

6. **Push and open or update the PR.** Push the branch by name; it has no upstream:

   ```shell
   git push origin <branch>                      # first fix, or a re-fix without a rebase
   git push --force-with-lease origin <branch>   # a re-fix after a rebase onto origin/main
   ```

   - **First fix attempt**: open a draft PR whose description contains a `Fixes #<N>` line and a **concise** description of the fix prefixed with `**<identity>:**`. The `Fixes #<N>` line auto-links the issue, which already contains the analysis comment and labels. This description **is** your first-fix comment — apart from the test script, don't also post a separate PR comment.

     ```shell
     gh pr create --draft --head <branch> --title "<title>" --body "$(cat <<'EOF'
     Fixes #<N>

     **<identity>:** <short description of the fix>
     EOF
     )"
     ```

     In a tiger issue, the description lists the per-problem lines from `tiger-issues.md`. Without a test script, it ends with `**Test:** none - <reason>`. It names any follow-up issue you opened as `**Follow-up:** #<new>`.

     Then post the test script, if there is one, as a separate PR comment, as the **Posting** section of `testing.md` says.

   - **Re-fix attempt**: the push updates the PR automatically. Then post a **concise** `**<identity>:**` PR comment explaining what changed (`gh pr comment <PR>`, resolving `<PR>` with `gh pr view <branch> --json number -q .number`); if the re-fix addressed PR feedback, answer each point in that comment, naming its file and line for inline comments. Name any follow-up issue you opened there as `**Follow-up:** #<new>`. If the fix changed what should be tested, update the test script, or decide again whether one is needed, as **When to Test** in `testing.md` says, and post it as its **Posting** section says. A tiger issue gets none. In a tiger issue, give the reason or evidence for each verdict you changed or kept against a review finding.

### 4. Append to the Shared File

Append a `## Fix N` section to the shared file (N = 1 for the first attempt, 2 for the second, etc.):

```markdown
## Fix N

**Approach:** <one-sentence description>

**Addresses review:** <which Review findings this resolves; omit on the first attempt>

**Files changed:**
- `<path>` — <one-line note>

**Problems:** <tiger issue only: the per-problem lines from `tiger-issues.md`>

**Key assumption:** <the single behavioral assumption the fix depends on, and its corroboration — or "test in-game" if unconfirmed>

**Test:** posted | updated | unchanged | none - <reason>

**Commit:** <commit message> | none

**PR:** <PR URL> | existing PR updated
```

### 5. Report Summary

When done, report to the user:

- Approach applied and why; on a re-fix, which review findings it resolved.
- Files changed, commit, PR link.
- If the PR has a test script, ask the user to verify the fix in-game following it, and to check `error.log`.
- **Maintainer decision needed**, with the question, if you stopped for one.
- Any follow-up issue you opened.

## Reference

### Examples

`examples.md` contains past investigations, one section per issue. Read the relevant section when its situation comes up.

### Testing

`testing.md` describes how to write the test script.

### Tiger Issues

`tiger-issues.md` describes how to verify and fix a tiger issue, and how to update its exclusions.

### Follow-up Issues

`follow-ups.md` describes when and how to open an issue for a separate bug found while working on another item.

## Usage Examples

```bash
/unop-fix-issue 419
```
