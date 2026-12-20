# Scope the acronym to Foundation directories across Rails autoload roots.
inflector = Rails.autoloaders.main.inflector
default_camelize = inflector.method(:camelize)
inflector.define_singleton_method(:camelize) do |basename, path|
  next "AI" if basename == "ai" && path.end_with?("/foundation/ai")

  default_camelize.call(basename, path)
end

RubyLLM.configure do |config|
  config.openai_api_key = ENV["OPENAI_API_KEY"].presence
  config.typesafe_api_key = ENV["TYPESAFE_API_KEY"].presence
  config.max_retries = 0
  config.log_bodies = false
  config.redact_error_messages = true
  config.auto_upload_large_files = false
  # The RubyLLM catalogue does not price this exact Jev release.
  config.price "jev-1.14.0", provider: :typesafe, input: 0.042, output: 0
end

RubyLLM::OpenTelemetry.enable(content: false)
