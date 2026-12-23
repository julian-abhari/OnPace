# b5-ui handoff (branch julian-abhari/nm-b5-ui)

## Done
- Majors (design M2-M7, a11y M1-M3, M7): skipped Today has no Send to Watch (`TodayState.Content.closed`); permission explainer sheet closes and can request Health; Not-set-up chip gray and only a button when it has a handler; More actions moved into card/toolbar ellipsis menus, Details is a text link; Progress ring in its own "Last 4 weeks" block; single back control in onboarding; missed-twice without a proposal keeps the options; infeasible-goal warning card; replace-plan confirmation attached inside the builder sheet.

## In progress
- Nothing. Final report sent.

## Next steps
- Remaining minors listed in STATUS.md (fixtures m11-m13, banner weight m7, header patterns m3).

## Gotchas / decisions
- Test helper: run only touched classes with `-only-testing`; derived data in scratchpad dd-b5.
- New launch arg: `-ui-health undetermined` (with `-ui-scenario`).

## How to verify
- `xcodebuild ... -only-testing:OnPaceTests test`; UI: `-only-testing:OnPaceUITests`.
