# Scope the acronym to Foundation directories across Rails autoload roots.
inflector = Rails.autoloaders.main.inflector
inflector.inflect("ruby_llm_instrumentation" => "RubyLLMInstrumentation")

default_camelize = inflector.method(:camelize)
inflector.define_singleton_method(:camelize) do |basename, path|
  next "AI" if basename == "ai" && path.end_with?("/foundation/ai")

  default_camelize.call(basename, path)
end

require Rails.root.join("lib/foundation/ai/ruby_llm_instrumentation")
require Rails.root.join("lib/foundation/ai/configuration")

RubyLLM.configure { |config| Foundation::AI::Configuration.apply(config) }
Foundation::AI::RubyLLMInstrumentation.install

ActiveSupport.on_load(:active_record) do
  RubyLLM::Accounting::Usage.ledger = nil
end

# The adapter is opt-in. The admission hook itself must have one identity for
# the life of the RubyLLM connection class.
require Rails.root.join("lib/foundation/ai/type_safe_request")
RubyLLM::Transport::Connection.prepend(Foundation::AI::TypeSafeRequest::WireAdmission)
