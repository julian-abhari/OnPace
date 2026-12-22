# Handoff — branch julian-abhari/nm-b3-coach (B3: finish the coach)

Task: coach-settings review (B1 validator adapter; all spec'd coach surfaces with rule-based fallbacks; M1 M2 M8 M12 M13 M14 m1 m2 m4 m6 m9; hollow tests T1-T3 T6 T7; ui-a11y M5 status probe).
Hard owner rules: no AI/assistant attribution in commits or files, do not push, never read ~/.config/opencode/opencode.json. Another builder owns Health sync / Watch window: keep DependencyContainer.swift, OnPaceApp.swift, AppShell.swift edits minimal and additive; leave Health/, Watch/, AdjustmentApplier alone.

Test commands (scripts live in the session scratchpad; re-create if gone):
`xcodebuild -project OnPace.xcodeproj -scheme OnPace -destination 'platform=iOS Simulator,id=CCDB6F86-5C05-4E0D-9066-6CA95E066440' -derivedDataPath /private/tmp/claude-501/s/985770166204/scratchpad/dd-b3 -only-testing:OnPaceTests/<Class> test`

## Done
- m9 removed unvalidated LLMClient generate* methods (tests use a test-only helper over rawStructuredCompletion)
- M1 task prompts take units from the snapshot (tests metric+imperial)
- B1: `PlanGateValidator` (AdjustmentGate over fresh PlanSnapshot + full PlanValidationContext via AdjustmentInputBuilder); `CoachService(validatorProvider:)` + per-call `validator:` override; container sets `modelContainer` (OnPaceApp one line) and builds the service with the provider. Tests: CoachValidationTests.
- M8 generated workout limits (WorkoutSpecMapper.limitProblems, feeds repair); m1 temperature (structured clamp 0.2-0.4, chat = setting+0.3); m2 budget from config; m4 snapshot fields (signals via AdjustmentInput, flags, forbiddenOps, plan-day dates, optional easy pace, run type); M2 service swap on config change (container side).

- M13 stream: consumer-cancel returns wasCancelled (no false "connected"), transport cancels HTTP body on termination, HTTP status kept on stream (401/404/5xx), one retry before first text, `data:` without space; T1/T2 tests via real cancel + URLProtocol stub (RealStreamPathTests)
- M12 chat reply guard (calorie + medical patterns -> withheld note `Strings.CoachUI.replyWithheld`); M14 session guard in CoachService.sendChat + VM turn id; M2 chat VM resolves service per use (`serviceProvider`) and budget per use. Tests: CoachChatGuardTests, CoachChatViewModelTests additions.
- m6 orphan </think> stripped (ThinkingStripper); T3 hollow client tests replaced with real ones (json ladder + remembered mode, transport timeout -> offline + 1 retry, think strip incl. orphan)
- Surface 1: Plan Adjust "Ask coach" / "Ask coach again" (PlanAdjustViewModel.askCoach; stores a `.coach` PlanAdjustment only after the gate; pain/illness never calls the coach; offline keeps the rules proposal). Tests: PlanAdjustCoachTests.
- Surface 2: Run Detail coach comment on demand (RunCommentGenerator, CoachRunComment.swift; chat-style calorie/medical guard); Surface 3: Today coach note (TodayCoachNoteModel, cached per day, template why fallback, validated suggestion -> proposed PlanAdjustment). Tests in PlanAdjustCoachTests.swift (RunCommentTests, TodayCoachNoteTests).
- Surface 4: plan preview coach note (PlanPersonalizer; aggregates-only snapshot, ops never accepted because the preview has no saved refs - REPORT as limitation); Surface 5: onboarding coach step (OnboardingCoachConnection, reuses CoachConnectionViewModel, collapsed/skippable). Tests: PlanPersonalizerTests.

- ui-a11y M5: `probeConnection()` (GET /models, 5 s, no retry) on LLMClient (default no-op); `deps.refreshCoachStatus()` at launch/foreground (AppShell `.task(id: scenePhase)`) and on chip tap when Not checked/Offline. T7: DependencyContainerTests.

## In progress
- (nothing uncommitted)

## Next
- Nothing in scope left. Report worker_done (once).

## Gotchas / decisions
- Units for task prompts come from the snapshot's `"units"` field (`PromptBuilder.units(fromSnapshot:)`), not a service default.

## How to verify
- Run touched test classes; whole OnPaceTests once at the end.
- Spec ambiguity to report (not changed): `insertStepBackWeek.afterWeek` is passed through as a 0-based week index, but the snapshot shows weeks 1-based (`W3` = index 2), so a model saying "after week 6" means index 5. Product/spec call.
- Test scripts: b3-bt.sh (build-for-testing), b3-t.sh Class... (retries on simulator Busy) in the session scratchpad.
