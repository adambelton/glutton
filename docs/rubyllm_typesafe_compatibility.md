# RubyLLM and TypeSafe System One

Registry and Ratings use RubyLLM 2.2.3's native TypeSafe transport, typed questions and result accessors. Each Judge selects the exact Jev release and owns its released question policy. RubyLLM handles credentials, HTTP, System One serialization, typed conversion and usage. An explicit context selects credentials and transport for that call. Production uses the default global RubyLLM context with zero automatic retries.

## Registry entry points

`AssignInitialFilmQualities` runs one judgment for an eligible film. The assessment limits the size of its evidence packet, then stores the effective state and questions with the result and policy. `LoadFilm` imports and invokes the same assignment. `LoadFilms` validates the film list and count before starting. The estimate on the completed assessment uses native cost, with the exact Jev price registered globally.

## Ratings entry points

`ScoreRatingQualities` invokes journal and profile evidence judgments as needed. The scoring session bounds each evidence packet and records the new evidence exchanges. Ratings continues to own evidence reuse, the bounded retry when explicit evidence changes, and atomic score-set application.

## Response integrity

The native parser fetches all requested IDs. After native conversion, Glutton checks that the response came from the pinned model, the answer IDs match exactly, replies are Nouls with finite probabilities between zero and one, and usage totals are nonnegative integers. This catches issues the typed projection can lose. RubyLLM handles malformed JSON and HTTP errors. Its accounting can raise while handling invalid string token counts before returning a result. The boundary translates the known pinned error as an invalid response.

Glutton uses the native JSON duplicate-key behavior, standard phase timeouts and buffered reads. Previous per-attempt byte limits, elapsed timers, monetary reservation, raw transport patches and independent technical accounting were removed in PR #222. Existing domain and technical history remains readable at its original schema. The previous wire-boundary design and verification are recoverable in this document at commit `a9d05e3c`.

## Upgrades

Verify native request semantics, exact model identity, validated IDs and probability ranges, malformed usage, known price, missing credentials, no retries and metadata-only traces. Run the Registry and Ratings service tests at the configured transport. Reassess local response checks against candidate RubyLLM behavior.

[TypeSafe System One API](https://docs.typesafe.ai/go/api.md) · [RubyLLM 2.2.3 System One parsing](https://github.com/crmne/ruby_llm/blob/v2.2.3/lib/ruby_llm/protocols/system_one/responses.rb)
