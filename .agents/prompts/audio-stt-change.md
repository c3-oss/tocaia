# Tocaia Audio/STT Change Prompt

Use this prompt when planning or reviewing a change to audio capture,
realtime transcription, pause behavior, or audio telemetry.

1. Read `INTENT.md` (especially § *Principles* — audio-only-when-asked,
   pause-is-real — and the audio lines in § *In scope (current)* and
   § *Out of scope, intentionally*). Then read `AGENTS.md`,
   `.agents/skills/tocaia-audio-stt/SKILL.md`, and
   `docs/architecture/audio-stt.md`.
2. Identify the exact source path affected:
   - microphone capture;
   - system audio capture;
   - PCM conversion;
   - realtime STT client;
   - transcript fan-out;
   - pause/resume/stop;
   - debug telemetry.
3. Verify the change preserves the rule that audio starts only from
   `AppState.startMeeting(...)` and stops in `stopMeeting()` or shutdown.
4. Verify pause suspends capture, STT feeding, and LLM suggestion debounce.
5. Check that Core Audio callbacks do not call actors, write SwiftData, do
   network work, or allocate heavily.
6. Confirm transcript segment IDs remain source-scoped so mic/system items do
   not collide.
7. Add or update focused tests where practical. For runtime-only audio paths,
   document manual validation.
8. Run focused validation:

   ```bash
   cd TocaiaCore && swift test
   just core
   ```

Report:

- source path changed;
- realtime-safety impact;
- pause/stop behavior impact;
- telemetry or degraded-mode behavior;
- whether the change touches `INTENT.md` § *In scope (current)* or
  § *Out of scope, intentionally* (and if so, the explicit reason);
- validation commands and results.

For deeper review, invoke `tocaia-audio-stt-reviewer`.
