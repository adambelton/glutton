require "json"

# An explicit operational check, not the film-analysis generation workflow.
class AiConnectionCheck
  TRACE_NAME = "check-ai-connection".freeze
  SCOPE = "glutton.ai.connection-check".freeze
  TRACE_TAGS = [ "connection-check" ].freeze

  VERSIONS = %w[1].freeze
  CURRENT_VERSION = VERSIONS.last
  PROMPT = JSON.parse(File.read(File.join(__dir__, "ai_connection_check_v#{CURRENT_VERSION}.json"))).freeze

  def initialize(client:, provider:, environment:)
    @client = client
    @provider = provider
    @environment = environment
  end

  def call(model:)
    raise ArgumentError, "OpenAI and Langfuse must both be configured" unless @client && @provider
    raise ArgumentError, "Set OPENAI_MODEL explicitly for this check" if model.to_s.strip.empty?

    instructions = PROMPT.fetch("instructions")
    input = PROMPT.fetch("input")
    result = nil
    tracer = @provider.tracer(SCOPE, "1")
    common = { trace_name: TRACE_NAME, tags: TRACE_TAGS, environment: @environment, version: CURRENT_VERSION }
    ActivityMonitoring.with_isolated_trace do
      LangfuseSpan.record(tracer, TRACE_NAME, type: "span",
        input: { purpose: "Verify OpenAI and Langfuse connectivity", model: }, **common) do |root|
        LangfuseSpan.record(tracer, "check-openai-response", type: "generation", model:,
          parameters: { max_output_tokens: 32, store: false }, input: { instructions:, input: }, **common) do |generation|
          response = @client.responses.create(
            model: model, instructions:, input:, max_output_tokens: 32, store: false
          )
          generation.set_model(response.model)
          generation.set_output(response.output_text)
          generation.set_response(id: response.id, status: response.status)
          if response.usage
            generation.set_usage(
              input: response.usage.input_tokens, output: response.usage.output_tokens,
              total: response.usage.total_tokens
            )
          end
          raise "OpenAI connection check did not complete successfully" unless response.status.to_s == "completed" && response.output_text.strip == "OK"

          result = { trace_id: root.trace_id, response_id: response.id, model: response.model, output: response.output_text }
          root.set_output(status: "passed", response_id: response.id)
        end
      end
    end
    result
  ensure
    @provider.force_flush(timeout: 5) if tracer
  end
end
