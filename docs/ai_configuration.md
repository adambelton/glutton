# AI provider and telemetry configuration

Owner: Foundation / observability.

Rails configures the official OpenAI Ruby client and an isolated OpenTelemetry provider for Langfuse. No requests run at boot. The former generated-analysis runner is retired; current quality matching uses supplied source context and JEV. Only explicitly instrumented operations are exported, not Rails requests, SQL or arbitrary HTTP traffic.

For native specialists, see the [Foundation provider defaults and execution boundary](ai_maintainer_reference.md#running-a-specialist) and the [application OpenTelemetry exporter](ai_maintainer_reference.md#native-tracing-and-exporters). Registry initializes its native specialist and bounded TypeSafe context on demand. Ratings and the connectivity diagnostic use the legacy clients and Langfuse traces.

## Environment

Set secrets in `.env.development` locally (already ignored by Git), or through the deployment's environment/secrets configuration:

| Variable | Purpose |
| --- | --- |
| `TYPESAFE_API_KEY` | TypeSafe organization inference key used by native Registry and legacy Ratings judgments. |
| `OPENAI_API_KEY` | OpenAI project API key. |
| `OPENAI_MODEL` | Required by the diagnostic command; choose explicitly. It is not a default analysis-model choice. |
| `LANGFUSE_BASE_URL` | Langfuse origin, e.g. `https://cloud.langfuse.com`; match the project's region or deployment. |
| `LANGFUSE_PUBLIC_KEY` | Langfuse project public key. |
| `LANGFUSE_SECRET_KEY` | Langfuse project secret key. |
| `LANGFUSE_TRACING_ENVIRONMENT` | Langfuse environment label. Defaults to the Rails environment. Render staging sets `staging`. |
| `LANGFUSE_TRACING_ENABLED` | Set to `false` to disable export. Otherwise all three Langfuse settings enable it. Tests always disable live clients/export. |

Dotenv loads before Rails initializers in development. The client is available at `Rails.application.config.x.openai_client`; the dedicated provider at `Rails.application.config.x.langfuse_tracer_provider`. Missing OpenAI credentials leave the client absent. Missing Langfuse settings disable export; partial or invalid settings disable it with a sanitized warning. HTTPS is required except for localhost development deployments.

The OpenAI client uses a 60-second timeout and zero automatic retries so a diagnostic has one bounded attempt. Future workflows must choose their retry policy explicitly. Langfuse uses the official Ruby OTLP exporter, Basic authentication and the v4 ingestion header, with a five-second export timeout. Batch export and shutdown flush are handled by the OTEL SDK; its batch processor resets after process forks. Short scripts should explicitly flush, as the check does. Export is best-effort observability, not a transactional delivery guarantee; verify ingestion separately. No public trace sharing is enabled.

Dependencies locked for this implementation: `openai` 0.113.0, `opentelemetry-sdk` 1.13.1, `opentelemetry-exporter-otlp` 0.37.0. Ruby uses native OpenTelemetry because the official Langfuse language SDKs cover Python and JS/TS.

## Registry TypeSafe judgments

`Registry::QualityManagement::FilmQualityJudge` declares `jev-1.14.0` and provider `typesafe`. Its isolated context sends HTTPS to `api.typesafe.ai/v1/systemone`. The common settings supply $0.042 per million input tokens and the default 64-request and $0.02 allowance. Each assessment asks one bundle of questions. Operator loads validate explicit call and cost allocations before constructing effective settings. The reservation is a conservative pre-dispatch allowance and actual billing can differ. RubyLLM uses the explicitly configured price for the exact Jev model. [Compatibility and pricing](rubyllm_typesafe_compatibility.md) Requests are capped at 512 KiB and successful response bodies at 8 MiB. The transport uses 5s connect, 10s write, 60s read and 90s elapsed limits with zero retries in both Faraday and Net::HTTP.

Registry tracing uses the shared metadata-only OpenTelemetry pipeline with `OTEL_EXPORTER_OTLP_TRACES_ENDPOINT` and `OTEL_EXPORTER_OTLP_TRACES_HEADERS` or the existing Honeycomb configuration. Catalogue request and response evidence is retained in the Registry assessment. Ratings continues to emit metadata-only legacy Langfuse spans. [Transport and evidence details](ai_maintainer_reference.md#registry-native-judgments)

## Existing legacy integration

The shared OpenAI client/tracer remains configured, but no film-analysis generator is retained. JEV is the chosen engine for the new quality direction; question design and request packing remain open. See [film-quality requirements](film_quality_requirements.md). No provider request is needed to edit these documents or plan category persistence.

Former live diagnostic results, trial reports and test-running instructions have been removed. Existing configuration, secrets and remote traces remain available; they are not a requirement to restore the retired runner.
