# AI provider and telemetry configuration

Owner: Foundation / observability.

Rails configures RubyLLM and shared OpenTelemetry at boot without sending model requests. Registry attribution and Ratings scoring use Jev. Glutton Profile synthesis uses native OpenAI Responses.

For native specialists, see the [native RubyLLM configuration](ai_maintainer_reference.md#running-a-specialist) and the [application OpenTelemetry exporter](ai_maintainer_reference.md#native-tracing-and-exporters). Registry and Ratings use native TypeSafe judges. Profile synthesis uses the native Responses Agent with a deferred runtime context for isolated verification.

## Environment

Set secrets in `.env.development` locally (already ignored by Git), or through the deployment's environment/secrets configuration:

| Variable | Purpose |
| --- | --- |
| `TYPESAFE_API_KEY` | TypeSafe organization inference key used by native Registry and Ratings judgments. |
| `OPENAI_API_KEY` | OpenAI project API key used by RubyLLM for Glutton Profile synthesis. |

Dotenv loads before Rails initializers in development. RubyLLM reads these credentials from the Rails process environment at boot. The offline regression suite uses synthetic transport.

## Native provider and observability

Specialists declare model and inference settings through RubyLLM and own their released instructions, policies and schemas. Business services enforce workload and evidence limits. RubyLLM owns transport and timeout behavior, with native defaults preferred. The shared RubyLLM initializer supplies provider credentials, privacy settings and the exact Jev model pricing override. Rails and the process environment supply deployment configuration and exporter settings. [Configuration reference and change procedures](ai_maintainer_reference.md#4-configuration-reference)

Current judgment settings and evidence ownership are described in the [maintainer reference](ai_maintainer_reference.md#ratings-native-judgments). The shared exporter uses an explicit `OTEL_EXPORTER_OTLP_TRACES_ENDPOINT` and `OTEL_EXPORTER_OTLP_TRACES_HEADERS` when set, or the Honeycomb settings described under [native tracing](ai_maintainer_reference.md#native-tracing-and-exporters). The [operator diagnostics](operations/third_party_services.md#native-ai-traces) describe how to check hosted receipt and privacy.
