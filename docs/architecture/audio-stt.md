# Audio and STT

`AppState.startMeeting` starts live capture. The app can check
permissions at launch. Audio devices open for the meeting.

## Capture strategy

`LiveAudioCaptureService` starts two independent sources.

| Source | Device | Speaker |
| --- | --- | --- |
| `MicrophoneCaptureSource` | `AVAudioEngine` input tap | You |
| `SystemAudioCaptureSource` | Core Audio process tap on a private aggregate device | Others |

The callbacks copy native-rate mono samples into a bounded
`Float32RingBuffer` per source. Each ring holds two seconds. Under
pressure, recent samples take precedence. Keep actor calls, networking,
persistence and conversion off the realtime thread.

`AudioFrameDrain` handles roughly 20 ms blocks off the callback thread.
It computes RMS and uses `AVAudioConverter` to produce **24 kHz mono
signed 16-bit little-endian PCM**. Subscribers retain up to 80 recent
frames and the latest level. These bounds protect capture from slow
consumers. A slow consumer can miss audio.

## OpenAI Realtime STT

`RealtimeTranscriptService` uses separate
`OpenAIRealtimeTranscriptionClient` instances for microphone and
system audio. It namespaces transcript item IDs by source. The default
model is `gpt-4o-mini-transcribe` with server-side voice activity
detection. `start(meetingID:language:)` sets the meeting and language.

### WebSocket client

1. Connect to `wss://api.openai.com/v1/realtime?intent=transcription`
   and send the session configuration.
2. Wait for the session update acknowledgment before entering `ready`
   and sending audio. Each socket queues up to 80 PCM blocks.
   The first displaced frame emits `audio_queue_overflow`. The client
   suppresses repeats until a queued frame leaves at least 40 slots free.
3. Send `input_audio_buffer.append` JSON messages containing base64
   PCM. The receiver maps transcript deltas and completions to core
   events. Sender failure closes its paired socket and triggers bounded
   reconnect handling.
4. Publish partials and finals to subscribers. Retain the full
   meeting backlog for persistence and summaries. The suggestion
   service maintains its own shorter window.

## Pause, resume and stop

Pause invalidates queued frames. The sender waits up to 500 ms for an
in-flight send before aborting the socket. Audio pause closes the
rings and releases devices. Resume starts fresh capture. One available
source allows degraded operation. If both fail, the meeting stays
paused. A key change uses `disconnect()` to preserve transcript history
and subscribers.

Stop closes capture and drains the two transcription sources
concurrently. Each has a three-second budget to send pending frames,
commit and receive outstanding finals. A 200 ms quiet period after the
commit acknowledgment and pending completions covers racing VAD events.
A timeout can leave late speech untranscribed. The service then
finishes its segment stream so `MeetingRecorder` can drain writes
before summarization.

## STT latency

Debug tracks the interval from the server’s audio commit event to the
first partial or final text for that source and item. The smoothed
average gives each new sample 20% weight. Session start and credential
reconnection reset metrics and errors. This measure excludes capture
and upload time before the commit.

## File input

`FileAudioCaptureService` feeds WAV fixtures to the same STT service
and reports EOF even to late subscribers. `MeetingCoordinator` starts
subscribers and STT before file playback. See the
[validation guide](../development.md#terminal-meeting-emulator) for
playback speed and the separate post-EOF grace period.
