# In-Game Testing

How to write the bug **repro** and the fix **test script**. The maintainers know the console and debug tools. The value is the right *sequence*: which character, which actions, which exact commands, in what order. Don't explain the tools.

Repros and test scripts are run as written, the repro on `main` and the test script on `main` and on the PR branch, so every step must be executable and every observed or expected result checkable.

## When to Test

A test script costs a tester run of 10-40 minutes, so a fix gets one only if the test can show something the files can't:

- **Test** a fix that rests on runtime behavior the files and docs don't settle, e.g. engine handling, a claim in a `.info` or log file, scope inheritance, a tooltip versus the effect that runs, or timing, if a test of about 10 to 20 minutes can check it.
- **Don't test** a fix that:
  - copies a vanilla precedent, e.g. the guard its siblings use or a threshold vanilla uses;
  - is mechanical, e.g. removing an exact duplicate, or a sweep of a pattern vanilla uses widely;
  - relies only on a mechanism that a repro or another fix's test already showed; or
  - would take far longer to test than about 20 minutes, e.g. many game months.

Without a test script, give the reason in one line: `**Test:** none - <reason>`.

## Scope

- **One spot-check, about 10 minutes.** For a fix that touches several places, test the most representative one and list the rest under `Not covered`.
- **Exercise the changed code.** The test must run through the code path the fix changed, and show a visible difference from vanilla.

## Choosing the Setup

In order of preference:

1. **A historical character at a bookmark** (867, 1066, 1178) who already meets the conditions. Give the name, character ID and main title. If the issue comes with a save that shows the bug and no bookmark reaches its state, use the save instead: give its link, and the date and character to look at.
2. **Any convenient character plus console commands** that create the missing state (`effect ...`).
3. **Firing the event directly** (`event <id>`). This skips the event's `trigger`, so never use it when the fix is in a trigger, guard, `is_shown`/`is_valid`, or the on_action that fires the event. Go through the real path in that case.

## Testing Hard-to-Reach States

AI behavior over time, game start, and rare random outcomes are still testable. Say how:

- **Observer mode**, plus the log or `error.log` line to check. Speed 5 runs about 2.5 game years per real minute.
- **Temporary `debug_log`** (e.g. `debug_log = "..."` or `debug_log_scopes = yes`) at a named spot in a named file, plus the `debug.log` line that proves the fix. To find out how a state comes about, hook a temporary `common/on_action/zz_*.txt` into the on_action involved, with `debug_log_stack_trace = "<message>"`.
- **Temporary code tweaks** that make a random outcome likely, e.g. raising a `weight`, `chance` or `random` value. Give the file, the block and the new value, and ask to revert it after. Raise a weight in the pool that actually fires the event at that point, to about 10000; above 100000 it never fires.

## Common Mistakes

- **`play <id>` doesn't take historical IDs.** Switch characters with `effect set_player_character = character:<id>`.
- **Don't pick William of Normandy (`140`) in 1066.** He starts at war, commanding an army, which blocks activities (e.g. hunts), travel and some interactions.
- **Playing a landless character is Game Over.** Don't play someone who holds only a special title (e.g. a Japanese or Chinese emperor). Play a landed character and look at the other one, e.g. their liege.
- **Generic scopes pick existing state.** `random_character_war`, `random_courtier` etc. may pick something the bookmark character already has, e.g. William's Norman Conquest in 1066. Narrow them (`limit = { using_cb = depose_war }`), or pick a character with no such state.
- **`debug_log` writes to `debug.log`**, not `game.log`.
- **Observer mode is rarely needed.** Game-start effects run whoever is played; any character works.
- **Console lines over 255 chars** are truncated and run partially. Give longer setups as an effect file (a fenced block run with `run <file>`), not as one console line.
- **Activity events fired from the console** lack `scope:activity` and `scope:host`, so their loc breaks and they can't chain.
- **`trigger_event` checks the event's `trigger`,** so whether the event fires can show a fixed gate. An `activity_event` sent with `trigger_event` outside its activity doesn't fire at all; temporarily change its `type` to `character_event` in both exports.
- **Heirs update a few game days after the setup.** Unpause before checking `primary_heir` or `current_heir`.
- **`set_father` refuses a parent younger than the child,** and the rest of the run goes on.
- **Characters created by the setup have no ID.** Keep the creation and every later use in one effect file via `save_scope_as`, or reach them through a relation to the player.
- **Console effects need fields that `effects.log` doesn't mark as required.** `create_character` needs gender data (e.g. `gender = male`) and refuses `location` together with `employer`; `spawn_army` needs `name`. Use an effect by its entry name, not its usage line, which can name another effect (`assign_commander`'s says `set_commander`).
- **In observer mode, console `root` is an unrelated ruler,** even after `set_player_character`. Scope effects with `character:<id> = { }`.
- **A new or reformed rite can only take tenets its creator knows.** Add them first with `add_known_tenet`.
- **Keys sent while the console is open go into its input,** and `space` doesn't unpause. Close the console first.
- **Transient or visual-only feedback.** Toasts disappear in seconds, and screen checks are slow. Prefer an expectation that can be checked in a log: a `debug_log` line from an effect that tests the trait, title, variable or government, or `error.log` content.
- **Expectations that need interpretation.** State the exact text, value or log line, not "works correctly".
- **Missing prerequisites.** Name the DLC, game rule or bookmark the setup depends on.

## Verification

Check all commands or IDs used:

- Character IDs, titles and their holders at the chosen bookmark, against `history/characters/` and `history/titles/`. A title's holder is its last entry dated up to the bookmark.
- Effects and triggers in console commands, against `${CK3_USER_DIR}/logs/effects.log` and `triggers.log`, including the scope they run in. Read the whole entry, since optional fields are often listed only below its first lines.
- Facts that rites, tenets or doctrines can change, e.g. which traits are sins: probe them in the setup with a `debug_log`, so that a wrong assumption fails visibly instead of hiding the bug.
- Event IDs, decision and interaction keys, and loc keys, against the files.

## Templates

**Repro** (issue comment):

```markdown
<!-- unop-repro -->
**<identity>:** In-game repro

**Setup:** <bookmark>, play <name> (`<char id>`, <title>).

**Temp edits**: <file, block → change; revert after; if needed>

**Actions:**

1. <action>
2. Console: `effect <...>`
3. <action that triggers the bug>

**Observed:** <buggy behavior>.
**Expected:** <correct behavior>.

**error.log:** <what to look for; if needed>.
```

**Test script** (PR comment):

```markdown
<!-- unop-test -->
**<identity>:** In-game test

**Setup:** <bookmark>, play <name> (`<char id>`, <title>). 

**Temp edits**: <file, block → change; revert after; if needed>

**Actions:**
1. <action>
2. Console: `effect <...>`
3. <action that triggers the fixed code>

**Expected:** <what you see with Unop, optionally vs. buggy behavior>.

**error.log:** <what to look for; if needed>.

**Not covered:** <other changed spots; omit if none>
```

## Posting

Keep one current comment per marker: `<main>/.claude/scripts/marker-post.sh <N> <marker> <file>` edits the trusted one if it exists and posts it otherwise. `<N>` is the issue (repro) or the PR (test script). `<file>` holds the comment, starting with the marker line.
