require "faraday/adapter/net_http"

module Ratings
  module TasteProfiling
    # Validate the provider envelope while the native physical attempt is open.
    class ProfileResponsesAdapter < Faraday::Adapter::NetHttp
      RESULT = :glutton_taste_profile_result
      REQUEST_TIMEOUT_SECONDS = 60
      WRITE_TIMEOUT_SECONDS = 60

      def call(env)
        env.request.write_timeout = WRITE_TIMEOUT_SECONDS
        super.tap { interpret(env.response, env.request.context) }
      end

      private

      def perform_request(http, env)
        Timeout.timeout(REQUEST_TIMEOUT_SECONDS) { super }
      end

      def interpret(response, context)
        body = JSON.parse(response.body)
        invalid_response(response) unless body.is_a?(Hash)

        # Keep provider identifiers and any observed usage even on rejection.
        response.env.body = body
        totals = body["usage"]
        usage = provider_usage(totals)
        context.fetch(RubyLLM::Transport::UsageMiddleware::CONTEXT_KEY).observe_tokens(usage)
        model = body["model"]
        output = body["output"]
        unless body["status"] == "completed" && model.is_a?(String) && model.present? &&
            token_count(totals, "input_tokens") && token_count(totals, "output_tokens") &&
            output.is_a?(Array) && output.all?(Hash)
          invalid_response(response)
        end

        raw_text = output.select { |item| item["type"] == "message" }.flat_map do |item|
          parts = item["content"]
          unless parts.is_a?(Array) && parts.all? { |part| part.is_a?(Hash) && part["type"] == "output_text" && part["text"].is_a?(String) }
            invalid_response(response)
          end
          parts.pluck("text")
        end
        result = JSON.parse(raw_text.join("\n"))
        invalid_response(response) unless matches_schema?(result, GenerateTasteProfile::SCHEMA)

        response.env[RESULT] = result
      rescue JSON::ParserError, EncodingError
        invalid_response(response)
      end

      def matches_schema?(value, schema)
        case schema.fetch("type")
        when "object"
          properties = schema.fetch("properties")
          value.is_a?(Hash) && value.keys.sort == schema.fetch("required").sort &&
            properties.all? { |key, property| matches_schema?(value[key], property) }
        when "array"
          value.is_a?(Array) && value.all? { |item| matches_schema?(item, schema.fetch("items")) }
        when "string" then value.is_a?(String)
        when "integer" then value.is_a?(Integer)
        end
      end

      def token_count(usage, key)
        value = usage[key] if usage.is_a?(Hash)
        value if value.is_a?(Integer) && value >= 0
      end

      def provider_usage(totals)
        input = token_count(totals, "input_tokens")
        output = token_count(totals, "output_tokens")
        details = totals["input_tokens_details"] || totals["prompt_tokens_details"] if totals.is_a?(Hash)
        cached = token_count(details, "cached_tokens")
        written = token_count(details, "cache_write_tokens")
        reasoning = token_count(totals["output_tokens_details"], "reasoning_tokens") if totals.is_a?(Hash)
        RubyLLM::Tokens.new(input: (input && [ input - cached.to_i - written.to_i, 0 ].max), output:,
          cache_read: cached, cache_write: written, thinking: reasoning)
      end

      def invalid_response(response)
        raise RubyLLM::Error.new("Invalid profile synthesis response", response:, redact: true), cause: nil
      end
    end
  end
end
