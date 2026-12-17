# OpenAI and Langfuse configuration

Owner: Foundation / observability.

Rails configures the official OpenAI Ruby client and an isolated OpenTelemetry provider for Langfuse. No requests run at boot. The former generated-analysis runner is retired; current quality matching uses supplied source context and JEV. Only explicitly instrumented operations are exported, not Rails requests, SQL or arbitrary HTTP traffic.

For native specialists, see the [Foundation provider defaults and execution boundary](ai_maintainer_reference.md#running-a-specialist) and the [application OpenTelemetry exporter](ai_maintainer_reference.md#native-tracing-and-exporters). The settings below describe the existing production clients and legacy Langfuse traces.

## Environment

Set secrets in `.env.development` locally (already ignored by Git), or through the deployment's environment/secrets configuration:

| Variable | Purpose |
| --- | --- |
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

Ratings and Registry supply their assessment tags to TypeSafe generation spans. Each generation records the Rails environment, model and usage. Ratings keeps notes text and provider bodies out of trace attributes. Registry retains its existing opt-in payload capture.

## Existing legacy integration

The shared OpenAI client/tracer remains configured, but no film-analysis generator is retained. JEV is the chosen engine for the new quality direction; question design and request packing remain open. See [film-quality requirements](film_quality_requirements.md). No provider request is needed to edit these documents or plan category persistence.

Former live diagnostic results, trial reports and test-running instructions have been removed. Existing configuration, secrets and remote traces remain available; they are not a requirement to restore the retired runner.
