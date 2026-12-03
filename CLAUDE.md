# CLAUDE.md: Shinny

**Shinny** is a family-only iOS app for West Island (Montreal) rinks: is it open right now, and when is the next public skate, family hockey, shinny, stick & puck or ringette session. Not for sale; TestFlight only.

## Repo map
- `docs/PLAN.md`: the build plan, milestones and acceptance criteria. Source of truth for scope.
- `docs/SOURCES.md`: what each city page really contains, with live selectors and golden data.
- `docs/feed.sample.json`: the feed contract by example. Both halves test against it.
- `docs/KICKOFF.md`: the prompts that start each workstream.
- `feed/`: Python scraper that publishes `feed.json` to GitHub Pages. Has its own CLAUDE.md.
- `app/`: SwiftUI iOS app that reads the feed. Has its own CLAUDE.md.
- `.github/workflows/`: `feed.yml` (cron build + Pages deploy), `snapshot.yml` (manual fixture capture).

## Working agreements
- Work milestone by milestone (PLAN.md section 7). Use plan mode at the start of each milestone.
- Commit at the end of each milestone with tests passing. Don't push or open PRs unless Dan asks.
- `feed/` and `app/` only share `docs/feed.sample.json` and the JSON schema. Change the contract on purpose, in both places, in one commit.
- Ask Dan before adding any dependency beyond those listed in the nested CLAUDE.md files.
- Minimize em dashes in docs, commit messages and UI copy.
