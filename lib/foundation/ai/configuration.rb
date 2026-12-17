require "logger"

module Foundation
  module AI
    module Configuration
      # These are the same credential variables consumed by the legacy clients.
      # Blank credentials are valid at boot and fail locally on invocation.
      def self.apply(config, env: ENV)
        config.openai_api_key = env["OPENAI_API_KEY"].presence
        config.typesafe_api_key = env["TYPESAFE_API_KEY"].presence
        config.default_model = nil
        config.default_judgment_model = nil
        config.request_timeout = 60
        config.connect_timeout = 5
        config.stream_idle_timeout = 60
        config.max_retries = 0
        config.log_bodies = false
        config.redact_error_messages = true
        config.auto_upload_large_files = false
        config.logger = Logger.new(File::NULL)
        config.instrumenter = RubyLLMInstrumentation::Events.new
      end
    end
  end
end
