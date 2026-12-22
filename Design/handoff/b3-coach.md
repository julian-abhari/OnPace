# Handoff — branch julian-abhari/nm-b3-coach (B3: finish the coach)

Task: coach-settings review (B1 validator adapter; all spec'd coach surfaces with rule-based fallbacks; M1 M2 M8 M12 M13 M14 m1 m2 m4 m6 m9; hollow tests T1-T3 T6 T7; ui-a11y M5 status probe).
Hard owner rules: no AI/assistant attribution in commits or files, do not push, never read ~/.config/opencode/opencode.json. Another builder owns Health sync / Watch window: keep DependencyContainer.swift, OnPaceApp.swift, AppShell.swift edits minimal and additive; leave Health/, Watch/, AdjustmentApplier alone.

Test commands (scripts live in the session scratchpad; re-create if gone):
`xcodebuild -project OnPace.xcodeproj -scheme OnPace -destination 'platform=iOS Simulator,id=CCDB6F86-5C05-4E0D-9066-6CA95E066440' -derivedDataPath /private/tmp/claude-501/s/985770166204/scratchpad/dd-b3 -only-testing:OnPaceTests/<Class> test`

## Done
- m9 removed unvalidated LLMClient generate* methods (tests use a test-only helper over rawStructuredCompletion)
- M1 task prompts take units from the snapshot (tests metric+imperial)

## In progress
- B1

## Next
1. B1 validator adapter (per-call, fresh snapshot + full context); container never nil
2. Surfaces: Plan Adjust "Ask coach", Today note, Run Detail comment, plan personalization, onboarding coach step
3. M2, M8, M12, M13, M14, m1, m2, m4, m6, T1-T3 T6 T7, ui-a11y M5

## Gotchas / decisions
- Units for task prompts come from the snapshot's `"units"` field (`PromptBuilder.units(fromSnapshot:)`), not a service default.

## How to verify
- Run touched test classes; whole OnPaceTests once at the end.
