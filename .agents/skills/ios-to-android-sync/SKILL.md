---
name: ios-to-android-sync
description: Port Mat Monkey iOS changes to the native Kotlin/Compose Android app, complete necessary Android testing and runtime checks, update preapproved Supabase staging when required, and deliver an APK, PR, and verification report. Use when asked to sync Android with iOS/main or bring an iOS feature, bug fix, commit, or PR to Android.
---

# iOS to Android sync

Carry the requested change through implementation, verification, and delivery. If the user asks only to create, edit, or validate this skill, work on the skill files without starting synchronization.

## 1. Establish the source and scope

- Locate the Calculated-Reps repository and inspect its working tree. Preserve user changes and ongoing work.
- Read applicable AGENTS.md/CLAUDE.md instructions and the Mat Monkey design skill. Use DESIGN.md and .claude/design-system-spec.json for UI decisions.
- Resolve the requested iOS commit, PR, branch, or description. For "latest main," fetch main once at the start, pin its full SHA, and state the cutoff. Follow subsequent user steering; report later upstream changes separately instead of chasing a moving target indefinitely.
- Read docs/android-main-parity.md for the last recorded sync, then verify the actual Android implementation. Treat the ledger as evidence to inspect, not proof that every behavior is present.
- Inspect production wiring: MatMind/, IntentionalTrainingNotes/, MatMonkeyWidgets/, and Prototypes/MatMind/. Shared SwiftUI files under Prototypes can be used by the production app; check the Xcode project and call sites before excluding them.
- Map each changed behavior to Android code, shared contracts/backend changes, and required tests. Cover UI, navigation, state, persistence, permissions, networking, and failure handling. Explain platform-specific exceptions.
- Continue the existing branch/PR for the same work, or create a short-lived feature branch from the appropriate current base. If Android is absent from main, locate the existing Android branch/PR or supplied source before reconstructing anything. A Git merge does not translate Swift into Kotlin.

## 2. Implement the Android behavior

- Use the existing android/ app, core/model, core/network, core/data, and core/designsystem architecture; inspect current Gradle modules if it changes.
- Reuse Compose components, generated design tokens, fonts, icons, and existing server contracts. Implement equivalent behavior with native Android APIs.
- Preserve saved-data compatibility, stable identifiers, existing links, authentication, account isolation, and API compatibility with the current iOS app.
- Handle relevant loading/empty/error/offline states, permission denial, cancellation, retries, process recreation, account switching, and concurrent or stale responses.
- Keep optimistic changes stable through refreshes; make retries safe and preserve private local notes across sign-out when required. Test account deletion separately.
- Add meaningful regression tests for behavioral changes, especially the previously missing behavior and state/authorization/retry boundaries. Avoid tests that merely match implementation text.
- Keep dependencies pinned, lockfiles consistent, and dependency verification enabled. Verify new dependency checksums against official sources; preserve TLS verification.
- Finish source edits before validation. Serialize builds sharing a checkout; wait for each build to finish before editing its inputs or starting another build.

## 3. Complete automated Android checks

Read android/README.md, current CI workflows, Gradle configuration, and existing tests first. Use the required JDK/SDK/toolchain and persistent tooling directories without changing global system settings unnecessarily.

From the repository root, run the generated-token check and inspect whitespace:

```sh
python3 scripts/gen-android-tokens.py --check
git diff --check
```

From android/, run the current baseline checks:

```sh
./gradlew --no-daemon \
  :core:model:test \
  :core:network:test \
  :core:data:testDebugUnitTest \
  :app:testStagingDebugUnitTest \
  :app:lintStagingDebug \
  :app:assembleStagingDebug
```

- Adapt task names to the current repository when modules change; document equivalent coverage instead of silently dropping checks.
- Run additional feature-module tests, instrumentation tests, and applicable variant/release checks when the change requires them. For an available staging emulator/device, use :app:connectedStagingDebugAndroidTest when applicable and supported by the project.
- Cover persistence/migrations, malformed or legacy responses, authentication expiry, cross-account data access, idempotency, and rollback when affected. Run the relevant shared contract, SQL, Edge Function, and iOS checks if shared code or contracts change.
- Fix failures and rerun affected checks after source changes. Once checks pass, repeat or broaden them only for new changes, failures, or unresolved concerns.
- Read actual XML/test/lint reports and logs. Report executed tests, failures, lint errors/warnings, and skipped/unavailable checks separately. NO-SOURCE is not an executed test; retain accurate evidence for unchanged tests reported UP-TO-DATE. Never carry old test counts or APK hashes into a new report without verifying them.

## 4. Verify affected flows at runtime

- Inspect available Android devices, emulator images, SDK tools, storage, and acceleration. Start or use an emulator/device and run the affected flows. Diagnose concrete setup failures before declaring runtime testing unavailable; software emulation may work without KVM.
- Exercise the changed behavior, rather than treating an app launch or Welcome screenshot as verification of authenticated flows.
- For UI changes, inspect screenshots and navigation, scrolling/swiping, keyboard behavior, content wrapping, touch targets, accessibility labels, and relevant font/display scales. Select screen sizes and Android API levels based on the change; cover minimum-supported/recent versions when framework behavior differs.
- Test relevant contacts/camera/photo/notification permission states and lifecycle transitions. Use isolated fixtures or authorized staging test accounts; preserve real user data and authentication boundaries.
- Record the device/API level, exercised scenarios, screenshots or test reports, and outcomes.
- If runtime verification is blocked, finish independent implementation/build checks, identify the exact blocker and remaining scenarios, and leave the PR as a draft. Mark runtime verification incomplete. Do not describe the sync as fully verified from compilation or unit tests alone.

## 5. Update staging only when necessary

Load applicable Supabase and environment skills before backend work.

- Treat routine migrations, Edge Function deployments, verification, and synthetic-test cleanup for the existing Mat Monkey Supabase staging project kwqqglnpoqresgqttkbr as preapproved by the owner. Proceed without repeated permission questions within that scope; honor mandatory tool/platform approval boundaries.
- Inspect deployed schema/history and docs/android-staging-deployment.json before applying changes. Staging has historical batched migrations whose versions differ from source filenames; reconcile source hashes and mappings instead of blindly replaying db push.
- Reuse already-deployed compatible changes. Apply only required, tested migrations/functions and retain compatibility with the current iOS app.
- Run relevant database, RLS/authorization, Storage, and Edge Function tests, then verify deployed behavior. Roll back synthetic test data or clean it up and confirm the result. Review relevant advisors and resolve issues introduced by the change.
- Keep credentials and signing keys out of source, logs, archives, and public clients. Use publishable client settings and existing configured secrets.
- Record actual staging actions and evidence. Distinguish earlier deployment evidence from checks performed in this run.
- Obtain explicit authorization for production changes, Play Store publishing, or a different staging project. Do not merge the PR automatically without authorization.

## 6. Package and deliver

- Build an installable staging APK from the verified Android source and record its source revision and SHA-256.
- Preserve the existing debug signing key when available. Verify the APK signature and record the SHA-1/SHA-256 certificate fingerprints. If the key is unavailable or changes, explain the installation/Google OAuth consequences and necessary registration; never claim login was tested merely because a client ID is present.
- Verify applicable SDK/packaging requirements, including 16 KB ZIP and 64-bit native-library alignment when relevant. Run optimized release/variant checks when affected and configured; report missing release configuration accurately.
- Deliver the APK and a verification report with source iOS SHA, Android commit, test counts/results, runtime evidence, lint findings, artifact hash/signing, staging actions, and concrete remaining gaps. Link logs/screenshots/reports. If requested, provide a source ZIP excluding local config, signing keys, caches, and build outputs.
- Update docs/android-main-parity.md with the source cutoff, implemented behavior mapping, and verified/incomplete cases. Update staging records only for actual backend actions or verified deployment-state changes.
- Commit and push the requested implementation and create or update its PR when authorized. Describe the final behavior and validation, attach the PR to the Codex task when that tool is available, and leave unverified work as a draft.
- End with a concise status naming the covered iOS revision, Android result, APK/PR/report links, and remaining blockers. Separate implemented changes, automated checks, and runtime verification. Claim completion only for checks and behavior supported by evidence.
