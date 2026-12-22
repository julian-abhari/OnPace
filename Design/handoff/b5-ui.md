# b5-ui handoff (branch julian-abhari/nm-b5-ui)

## Done
- Majors (design M2-M7, a11y M1-M3, M7): skipped Today has no Send to Watch (`TodayState.Content.closed`); permission explainer sheet closes and can request Health; Not-set-up chip gray and only a button when it has a handler; More actions moved into card/toolbar ellipsis menus, Details is a text link; Progress ring in its own "Last 4 weeks" block; single back control in onboarding; missed-twice without a proposal keeps the options; infeasible-goal warning card; replace-plan confirmation attached inside the builder sheet.

## In progress
- Simulator verification, minors, phase 4.

## Next steps
- Minors (contrast, dimmed rows, disabled buttons, chips, PhaseTaper, fixtures), a11y pass, icon + launch screen, XCUITests, contrast unit test, STATUS note.

## Gotchas / decisions
- Test helper: run only touched classes with `-only-testing`; derived data in scratchpad dd-b5.
- New launch arg: `-ui-health undetermined` (with `-ui-scenario`).

## How to verify
- `xcodebuild ... -only-testing:OnPaceTests test`; UI: `-only-testing:OnPaceUITests`.
