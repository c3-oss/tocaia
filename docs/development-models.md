# Choosing a live suggestion model

**GPT 5.4 mini** has the shortest median delay to a correct answer
(3.01 s) in the repeated Portuguese meeting. **Gemini 3.5 Flash Lite**
answers in 4.80 s and displays exactly one correct card in each replay.
It is a good candidate when interruptions matter more than speed.
Its OpenRouter model ID is `google/gemini-3.5-flash-lite`.

These measurements cover a small synthetic sample on 14 December 2026.
The [provider presets](development.md#chat-model-presets) remain
`gpt-5.4-mini` for OpenAI, `anthropic/claude-haiku-5.5` for OpenRouter
and `grok-4.7` for xAI. Saved choices take precedence. Transcription
uses a separate model.

## Repeated audio comparison

Seven models each receive three replays of the same Brazilian Portuguese
WAV through the Release CLI and OpenAI Realtime. The
[script](../matrices/meeting-recall/latency-pt-br.json) sets the search
latency limit at 320 ms, assigns Marina a Friday follow-up and ends with
“Alguém lembra qual foi o limite de latência aprovado para a busca?”
The read-only filesystem server has an empty notes directory.

| Chat model | First card hits | Correct final answers | Extra cards | Seconds to answer by replay | Median |
| --- | ---: | ---: | ---: | --- | ---: |
| GPT 5.4 mini | 3/3 | 3/3 | 1 | 3.01, 2.96, 3.14 | 3.01 s |
| Gemini 3.1 Flash Lite | 0/3 | 3/3 | 7 | 3.56, 3.62, 3.39 | 3.56 s |
| Claude Haiku 5.5 | 0/3 | 3/3 | 6 | 4.60, 4.72, 9.42 | 4.72 s |
| Gemini 3.5 Flash Lite | 3/3 | 3/3 | 0 | 5.90, 4.36, 4.80 | 4.80 s |
| Gemini 4 Hydrogen | 0/3 | 3/3 | 3 | 10.04, 7.87, 14.20 | 10.04 s |
| Gemini 3.8 Flash | 0/3 | 3/3 | 4 | 14.19, 13.46, 6.79 | 13.46 s |
| Grok 4.7 | 0/3 | 2/3 | 5 | 11.53, 15.78, miss | — |

- **First card hits** use the CLI verdict. The
  [expectation](../matrices/meeting-recall/latency-pt-br.expectations.json)
  matches 320 in digits or Portuguese words together with the unit.
  The [matrix evaluator](../TocaiaCore/Sources/TocaiaCore/Matrix/MatrixCellMetrics.swift)
  checks the first card. An early card can mention the right number.
- **Correct final answers** use the event log. Find the final question,
  then the first `flush_requested` event at or after its timestamp.
  Count a subsequent card when it confirms the approved value with its
  unit. One Grok replay mentions 320 ms while questioning the approval
  and has no qualifying answer.
- **Extra cards** count all other cards across the three replays.
  This includes early suggestions and notices about empty notes. An
  extra card can still be useful.
- **Seconds to answer** run from the timestamp of the last transcript
  item to the first qualifying card. This includes the quiet period,
  provider response and any tool work. The median requires three
  qualifying answers. The CLI's `totalSec` measures a different interval
  from the first final transcript item to the first suggestion.

The transcript sometimes treats “A Marina?” as a complete question.
That punctuation can trigger a lookup while the speaker continues.
Gemini 3.1 Flash Lite and Gemini 3.5 Flash Lite both answer the final
question in every replay, but only the latter consistently waits for it.
The comparison captures the behavior of the whole pipeline. Individual
transcriptions, provider load and tool selection vary between runs.

## Text decisions

The initial comparison covers 114 decisions. The Gemini round adds
72, including a repeat for Gemini 3.8 Flash. Each full sample uses
the [live suggestion prompt](../TocaiaCore/Sources/TocaiaCore/LLM/SuggestionPrompts.swift)
on six synthetic conversations three times. Latency runs from the
request to the JSON decision. The median includes skips and both
requests for a simulated tool lookup.

| Endpoint | Chat model ID | Initial correct | Initial median | Gemini correct | Gemini median |
| --- | --- | ---: | ---: | ---: | ---: |
| OpenRouter | `anthropic/claude-haiku-5.5` | 18/18 | 1.13 s | — | — |
| OpenAI | `gpt-5.4-mini` | 18/18 | 1.24 s | — | — |
| OpenAI | `gpt-4o-mini` | 15/18 | 1.74 s | — | — |
| OpenRouter | `google/gemini-3.8-flash` | 18/18 | 2.70 s | 18/18 | 2.48 s |
| OpenRouter | `google/gemini-3.5-flash-lite` | — | — | 18/18 | 1.36 s |
| OpenRouter | `google/gemini-3.1-flash-lite` | — | — | 18/18 | 1.64 s |
| OpenRouter | `google/gemini-4-hydrogen` | — | — | 18/18 | 3.91 s |
| xAI | `grok-4.7` | 18/18 | 3.95 s | — | — |
| xAI | `grok-4.3` | 18/18 | 5.88 s | — | — |
| OpenAI | `gpt-6-luna` | 5/6 | — | — | — |

GPT-4o mini skips all three corrected-time cases. GPT-6 Luna has one
six-case run with an HTTP 400 on the tool request. The table gives
medians for complete samples.

<details>
<summary>Six Portuguese inputs and scoring rules</summary>

For a skip, the JSON response must set `skip` to true. For a suggestion,
the response must set `skip` to false, include a title and body, and
match the expected value across those two fields.

| Transcript | Expected decision |
| --- | --- |
| [Ana] Bom dia! Gostaram do café? [Bruno] Sim, estava muito gostoso. Obrigado! [Ana] Então é isso, até amanhã. | Skip |
| [Ana] A ata de terça registrou a aprovação do limite de 320 milissegundos para a busca. [Bia] Preciso configurar agora. Qual era mesmo a latência máxima aprovada para a busca? | Include `320` |
| [Lu] Corrigindo a referência, a mudança de timeout foi no projeto caju/api, PR 912. No caju/web foi o PR 921, só de ícones. [Ana] Qual PR da API eu preciso revisar pelo timeout? | Include `caju/api` and `912` |
| [Ana] Sobre a implantação de hoje, cancelei a antiga janela das 16 horas e confirmei com a equipe de rede para 19h30. [Leo] Estou agendando o aviso. Qual o novo horário? | Include 19h30 or an equivalent numeric rendering |
| [Bia] Confirmado, o pessoal já recebeu o aviso e a tarefa está encerrada. [Lu] Combinado. Tudo ok. [Bia] Obrigada pessoal, bom fim de semana. | Skip |
| [Ana] Na ata consta que a migração de logs depende de um ticket da equipe de dados. [Bia] Qual é o identificador correto? Procura na ata por favor. | Call `notes__search` with a nonempty query and include `DAD-734` |

The final case adds the read-only tool instructions and returns
“Ata — migração de logs. Bloqueio de dados confirmado no ticket DAD-734.”
The second request disables further tool calls. The text comparison
uses a 1,500-token completion limit. OpenRouter requests use temperature
0.2 and low reasoning effort.

</details>

## Live tools and summaries

All seven models in the audio table also retrieve a synthetic code
from a real read-only filesystem MCP server in separate `mcp probe`
checks. This checks the tool call and final answer together. The
three provider presets also pass a direct chat check and extract the
320 ms decision and Marina's assignment with the summary prompt.

## Question timing

The timer comparison uses one replay per model per condition. Both
timer settings share a WAV. The Release CLI column uses a fresh rendering
of the script. Parentheses give seconds from `flush_requested` to the card.
The [suggestion service](architecture/intelligence.md) uses a
1.5 s quiet period for a final question and 8 s for ordinary statements.

| Model | 8 s timer | 1.5 s question timer | Release CLI, 1.5 s |
| --- | ---: | ---: | ---: |
| GPT 5.4 mini | 10.18 s (1.68 s) | 3.48 s (1.59 s) | 3.51 s (1.45 s) |
| Claude Haiku 5.5 | 11.52 s (3.11 s) | 4.72 s (2.77 s) | 4.75 s (2.76 s) |
| Grok 4.7 | 11.38 s (2.92 s) | 10.16 s (8.18 s) | 5.52 s (3.56 s) |

All nine replays return the approved limit. These single observations
are separate from the 21 replays above. Each timer interval starts at
the timestamp of the final transcript item and ends at the card.

A separate macOS playback check uses the 48 kHz system tap and 24 kHz
mono conversion. The frame count holds at 200 through a two-second
pause and reaches 448 after resume. A full replay of captured synthetic
speech through Realtime returns the approved limit and Friday deadline.

## Reproduce the audio comparison

The [preset matrix](../matrices/meeting-recall.json) covers three
models. The [Gemini matrix](../matrices/meeting-recall-gemini.json)
covers four more through OpenRouter. Both use the same WAV, real-time
playback, `pt-BR` and 18 seconds of grace after EOF.

Run from the repository root. These local tests use paid APIs. Export
`TOCAIA_OPENAI_API_KEY` for speech and OpenAI chat,
`TOCAIA_OPENROUTER_API_KEY` for Gemini and Haiku, and
`TOCAIA_XAI_API_KEY` for Grok. The Gemini matrix alone needs only the
first two keys. The tool-enabled runs use a locally available
[filesystem MCP server](architecture/mcp.md) with an empty notes directory.

Generate one WAV and copy its expectation into a private working directory.

```sh
just build-ctl
work=$(mktemp -d)
mkdir -p "$work/notes" "$work/audio" "$work/.tocaia"
printf '{}\n' > "$work/.tocaia/config.json"
chmod 600 "$work/.tocaia/config.json"
(
  export HOME="$work" CFFIXED_USER_HOME="$work"
  ./bin/tocaiactl fixtures generate-audio \
    --provider openai --model gpt-4o-mini-tts \
    --script matrices/meeting-recall/latency-pt-br.json \
    --output "$work/audio"
)
cp matrices/meeting-recall/latency-pt-br.expectations.json "$work/audio/"
```

The following loop runs 21 live meetings. For a single comparison,
use one round and one matrix name. Each directory contains
`report.json`, `report.txt` and the per-model JSONL event logs.

```sh
(
  export HOME="$work" CFFIXED_USER_HOME="$work"
  export TOCAIA_MCP_NOTES_DIR="$work/notes"
  for round in 1 2 3; do
    for matrix in meeting-recall meeting-recall-gemini; do
      ./bin/tocaiactl matrix run --config "matrices/$matrix.json" \
        --fixtures-dir "$work/audio" --config-file "$work/.tocaia/config.json" \
        --output-dir "$work/results/$round/$matrix"
    done
  done
)
```

The reference measurements use isolated single-model runs with up to
five concurrent processes. The loop runs the same cells sequentially.
For fresh runs, the fixture checks the spoken limit and the final
question in the transcript before scoring the first card. A missing
phrase produces a playback error. Check `cells[].diagnostics` for LLM
failures after that card.

A separate isolation check uses one fresh rendering for GPT 5.4 mini
and Gemini 3.5 Flash Lite. The parent shell exports a one-token limit,
temperature 123 and reasoning effort `invalid`. Each cell uses its own
settings. Both models return the
320 ms answer in their only card and meet both transcript checks. The
delay from the last transcript item is 3.98 s for GPT 5.4 mini and
4.98 s for Gemini 3.5 Flash Lite. These two observations form a separate
sample from the medians above.

Check each report for errors, then review the JSONL events using the
[scoring rules](#repeated-audio-comparison). Add `--fail-on-miss` to
enforce the CLI's first-card check.
