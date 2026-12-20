# Scope the acronym to Foundation directories across Rails autoload roots.
inflector = Rails.autoloaders.main.inflector
inflector.inflect(
  "ruby_llm_instrumentation" => "RubyLLMInstrumentation",
  "open_ai_responses_request" => "OpenAIResponsesRequest",
  "open_ai_responses" => "OpenAIResponses"
)

default_camelize = inflector.method(:camelize)
inflector.define_singleton_method(:camelize) do |basename, path|
  next "AI" if basename == "ai" && path.end_with?("/foundation/ai")

  default_camelize.call(basename, path)
end

require Rails.root.join("lib/foundation/ai/ruby_llm_instrumentation")
require Rails.root.join("lib/foundation/ai/configuration")

require Rails.root.join("lib/foundation/ai/type_safe_request")
require Rails.root.join("lib/foundation/ai/open_ai_responses_request")

RubyLLM.configure do |config|
  Foundation::AI::Configuration.apply(config)
  typesafe = Foundation::AI::TypeSafeRequest
  price_per_million = typesafe::CONFIGURATION.fetch("input_token_price_usd") * 1_000_000
  config.price typesafe::JEV_1_14, provider: typesafe::PROVIDER, input: price_per_million, output: 0
end
Foundation::AI::RubyLLMInstrumentation.install

ActiveSupport.on_load(:active_record) do
  RubyLLM::Accounting::Usage.ledger = nil
end

# The adapter is opt-in. The admission hook itself must have one identity for
# the life of the RubyLLM connection class.
RubyLLM::Transport::Connection.prepend(Foundation::AI::TypeSafeRequest::WireChecks, Foundation::AI::OpenAIResponsesRequest::WireChecks)
