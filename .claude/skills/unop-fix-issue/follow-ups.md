# Follow-up Issues

How to open an issue for a separate bug found while working on another item. Analyses, fixes, reviews and tests often come across one, and a note in a comment or PR is lost once the item is closed.

## Bar

Open one only if all of these hold:

- **Distinct.** It isn't the item's own bug, and the item's fix shouldn't cover it. A member of the same pattern class belongs in the same fix instead.
- **Verified.** You traced it in the files, with the file, line and mechanism, or saw it in game, with the log line that shows it.
- **Has an impact.** Fixing it would change something in the game or in `error.log`, unlike dead code.
- **Untracked.** No open or closed issue or PR covers it: `gh search issues "<keywords>" --repo ProZeratul/CrusaderKings3UnofficialPatch --include-prs`.

Open at most one per run, for the bug that matters most. Leave any others as notes in your comment.

## Opening

Write the body to `tmp/follow-up.md`:

```markdown
**<identity>:** Found while working on #<N>.

- <the bug in 1-2 lines: what goes wrong, and for whom>
- <the file, line and mechanism, or the in-game observation>
```

Then open the issue, labelled for analysis:

```shell
gh issue create --repo ProZeratul/CrusaderKings3UnofficialPatch --title "<title>" --body-file tmp/follow-up.md --label follow-up --label action:analyze
```

Name it as `**Follow-up:** #<new>` in your comment on the item, in a fixer's PR description, and in your final report.
