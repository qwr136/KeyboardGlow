# KeyboardGlow real UIKit fixture

## Run (macOS/Xcode only)

```sh
sh tests/run_effects_uikit_tests.sh reports/uikit
```

Uses the installed `iphonesimulator` SDK and a compatible already-installed iOS Simulator device. Optional `KEYBOARDGLOW_SIMULATOR_UDID` chooses an installed device. Nothing is installed/downloaded; no Xcode project, package manager, Theos or test dependencies are needed. A single 300s deadline covers SDK discovery, clang, boot, install, launch and receipt retrieval. The dedicated app is terminated on success; the user's simulator is not shut down.

The compiler **links production `Sources/KeyboardGlowEffects.m` and `Sources/KeyboardGlowStyle.m`**, not a copy or string-based reimplementation. The host creates real UIWindow/UIView/CALayer/UILabel instances, executes production functions on main, and waits for actual CoreAnimation callbacks (two 1.85s fade waits plus two replacement races). The named `KGUPlainDisplay` class is only a prefixed display-content logic/ABI fixture, not a UIKit substitute.

Reports:

- `KeyboardGlowEffectsUIKit.json`: completed host cases, pass/fail/error and elapsed time.
- `KeyboardGlowEffectsUIKit-runner.json`: independently records compilation, launch, completed UIKit execution, SDK/runtime/architecture and production source hashes. A compiler-only result can never be PASS.
- `KeyboardGlowEffectsUIKit-build.log`: actual compiler/simctl output.
- Runner stdout: one JSON envelope containing runner receipt and host report; command logs go to stderr.

A Linux/iSH invocation fails nonzero with `status: NOT_RUN`, `compiled: false`, `launched: false`, `runtime_executed: false`. This is deliberate and is **not** a skipped/green UIKit acceptance result.

## Assertions

Safe independent background/glyph ordering; custom label is visibly attached in a real window; pre-redraw suppression preserves label identity; glyph replacement does not multiply labels; restore unhides every original glyph and old glyph is released; combined/off-window/disabled appearance is rejected/restored; pressed background uses native alpha mask and stays below glyph; center/four-edge RGBA samples detect extra 2pt inset; exact supplied layout coordinates, color and temporary 0.42 opacity; detached/combined/nonfinite/out-of-bounds refusal; close cleanup; actual 1.8s animation and elapsed 1.85s disappearance; production pressed-state/set weak lifetime probes distinguish detached layers from retained association objects; old fade callbacks cannot delete replacement presses. Plain-display clone cases verify fresh identity, unchanged native object, requested title, complex-content/empty-native refusal and wrong class-method ABI refusal.

The state-lifetime probes add an inherited `init` override only to the two production pressed-state subclasses, forwarding to the original IMP and recording weak references. They do not change production sources, association keys, animation time or UIKit behavior. A production class/selector change is a test-maintenance failure, never silently ignored.

## CI integration (not applied: current policy forbids another job)

`tests/test_workflow_policy.py:112` requires exactly `{test, build, release}`. Adding a UIKit job without an authorized policy update would break Source Tests. Neither workflow nor policy/toolchain locks were changed here.

Smallest integration after the owner approves: in the existing macOS job, immediately after policy-selected Xcode selection, add this one step:

```yaml
      - name: Execute production Effects in real Simulator UIKit
        run: sh tests/run_effects_uikit_tests.sh reports/uikit
```

The existing always-running `Upload diagnostics` step already uploads `reports/`, including all UIKit JSON/log files. No new artifact action, toolchain install, global `xcode-select`, runtime download, or Source/Build dependency change is necessary. If the owner instead permits a separate job, use the proposed `ci-uikit-job.yml` and explicitly update the exact-job policy before applying it.

## Validation boundary

This proves only isolated production effects on the selected installed Simulator UIKit runtime. It does not invoke Apple keyboard private hook classes, inspect user input, take Apple-keyboard screenshots, or claim iOS 16.5 keyboard/space-press acceptance. Actual-device Hook dispatch/native redraw behavior remains a separate acceptance task.
