# Playback preservation contract

Android checkpoint: `230ef6b5dc5ac56c5f92a2b94d87c443353d6caf`.
Windows checkpoint: `0f6571cfa2800e6db9a098b28e5153fafdf0bcf7`.
Both are backed up in remote `checkpoint/` branches. Never overwrite the pinned
APK or work in the user's dirty `main` workspace.

The file allowlist and declaration boundaries are in `tools/scope_policy.json`.
Anything not listed is denied, including player surfaces, extraction, native
video, buffering, playback synchronization, dependency files and existing build
workflows. The room shell permission excludes the complete player subtree.
Reaction permission in shared state excludes all playback declarations.

Run `python tools/scope_guard.py --platform android --phase design` during the
design pass; substitute `windows` on its branch. Voice and reactions are separate
commits. The final guard uses `--phase all` and a trusted policy revision.
Policy changes outside these approved domains require explicit user approval.

CI runs the guard and policy from a pinned guard checkpoint, not editable files
from the proposed change. Require the `scope` check on upgrade branches where
repository permissions support branch protection. This prevents accidental
changes; it cannot prevent an administrator bypassing repository controls or
guarantee runtime perfection.

Voice-only test clarification: the allowlist includes the Kotlin audio-frame
fixture and its standalone compiler runner. No native video/Gradle/dependency
files are added. Windows reaction boundaries use its existing pending-intent
declaration, not the older Android helper; both end before `sendMessage` and
exclude all playback handling. Guard tests cover both platform boundaries.
