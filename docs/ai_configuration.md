# AI provider and telemetry configuration

Owner: Foundation / observability.

Rails configures the official OpenAI Ruby client and an isolated OpenTelemetry provider for Langfuse. No requests run at boot. The former generated-analysis runner is retired; current quality matching uses supplied source context and JEV. The scoped Langfuse exporter receives explicitly instrumented legacy operations only. The separate native exporter handles application metadata and native Registry and Ratings judgments.

For native specialists, see the [Foundation provider defaults and execution boundary](ai_maintainer_reference.md#running-a-specialist) and the [application OpenTelemetry exporter](ai_maintainer_reference.md#native-tracing-and-exporters). Registry and Ratings initialize native judges and a bounded TypeSafe context on demand. Profile synthesis and the OpenAI connectivity diagnostic retain the configured OpenAI SDK and scoped Langfuse traces.

## Environment

Set secrets in `.env.development` locally (already ignored by Git), or through the deployment's environment/secrets configuration:

| Variable | Purpose |
| --- | --- |
| `TYPESAFE_API_KEY` | TypeSafe organization inference key used by native Registry and Ratings judgments. |
| `OPENAI_API_KEY` | OpenAI project API key. |
| `OPENAI_MODEL` | Required by the diagnostic command; choose explicitly. It is not a default analysis-model choice. |
| `LANGFUSE_BASE_URL` | Langfuse origin, e.g. `https://cloud.langfuse.com`; match the project's region or deployment. |
| `LANGFUSE_PUBLIC_KEY` | Langfuse project public key. |
| `LANGFUSE_SECRET_KEY` | Langfuse project secret key. |
| `LANGFUSE_TRACING_ENVIRONMENT` | Langfuse environment label. Defaults to the Rails environment. Check the effective value for the deployment being investigated. |
| `LANGFUSE_TRACING_ENABLED` | Set to `false` to disable export. Otherwise all three Langfuse settings enable it. Tests always disable live clients/export. |

Dotenv loads before Rails initializers in development. The client is available at `Rails.application.config.x.openai_client`; the dedicated provider at `Rails.application.config.x.langfuse_tracer_provider`. Missing OpenAI credentials leave the client absent. Missing Langfuse settings disable export; partial or invalid settings disable it with a sanitized warning. HTTPS is required except for localhost development deployments.

The OpenAI client uses a 60-second timeout and zero automatic retries so a diagnostic has one bounded attempt. Future workflows must choose their retry policy explicitly. Langfuse uses the official Ruby OTLP exporter, Basic authentication and the v4 ingestion header, with a five-second export timeout. Batch export and shutdown flush are handled by the OTEL SDK; its batch processor resets after process forks. Short scripts should explicitly flush, as the check does. Export is best-effort observability, not a transactional delivery guarantee; verify ingestion separately. No public trace sharing is enabled.

## Native provider and observability

Current judgment settings and evidence ownership are described in the [maintainer reference](ai_maintainer_reference.md#ratings-native-judgments). The shared exporter uses an explicit `OTEL_EXPORTER_OTLP_TRACES_ENDPOINT` and `OTEL_EXPORTER_OTLP_TRACES_HEADERS` when set, or the Honeycomb settings described under [native tracing](ai_maintainer_reference.md#native-tracing-and-exporters). The [operator diagnostics](operations/third_party_services.md#native-ai-traces) describe how to check hosted receipt and privacy.

## Existing legacy integration

The legacy OpenAI SDK path remains in use for Glutton Profile synthesis and the OpenAI connectivity diagnostic. Both retain scoped Langfuse support where configured. The [standardisation plan](ai_architecture_standardisation.md#production-observability) owns retirement criteria and the future evaluation decision.
