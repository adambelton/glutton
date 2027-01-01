# RubyLLM and TypeSafe System One

Registry and Ratings use RubyLLM 2.2.3's native TypeSafe transport, typed questions and result accessors. Each Judge selects the exact Jev release and owns its released question policy. RubyLLM handles credentials, HTTP, System One serialization, typed conversion and usage. An explicit context selects credentials and transport for that call. Production uses the default global RubyLLM context with zero automatic retries.

## Registry entry points

`AssignInitialFilmQualities` calls `ObtainFilmQualityJudgment` for an eligible film. On a compatibility miss the inference operation bounds the request and validates the response. `FilmQualityJudgment` records effective state, questions, probabilities, policy and usage. The assessment owns selection. `LoadFilm` imports and invokes the same assignment. `LoadFilms` validates the film list and count before starting. The estimate on the completed judgment uses native cost, with the exact Jev price registered globally.

## Ratings entry points

`ScoreRatingQualities` supplies the journal and Profile checks to the assessment. Each check bounds the packet and persists only a successful validated batch with usage. The assessment resolves the exact origins before interpretation. Acceptance separately publishes a complete set.

## Response integrity

The native parser fetches all requested IDs. After native conversion, Glutton checks that the response came from the pinned model, the answer IDs match exactly, replies are Nouls with finite probabilities between zero and one, and usage totals are nonnegative integers. This catches issues the typed projection can lose. RubyLLM handles malformed JSON and HTTP errors. Unexpected exceptions during native parsing or accounting follow the existing failure path.

Glutton uses the native JSON duplicate-key behavior, standard phase timeouts and buffered reads. Previous per-attempt byte limits, elapsed timers, monetary reservation, raw transport patches and independent technical accounting were removed in PR #222. Existing domain and technical history remains readable at its original schema. The previous wire-boundary design and verification are recoverable in this document at commit `a9d05e3c`.

## Upgrades

Verify native request semantics, exact model identity, validated IDs and probability ranges, malformed usage, known price, missing credentials, no retries and metadata-only traces. Run the Registry and Ratings service tests at the configured transport. Reassess local response checks against candidate RubyLLM behavior.

[TypeSafe System One API](https://docs.typesafe.ai/go/api.md) · [RubyLLM 2.2.3 System One parsing](https://github.com/crmne/ruby_llm/blob/v2.2.3/lib/ruby_llm/protocols/system_one/responses.rb)
