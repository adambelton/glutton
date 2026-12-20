module Foundation
  module AI
    module Compatibility
      module OpenAIResponses
        def self.structured_result(body, schema:)
          return unless body.is_a?(Hash) && body["status"] == "completed" && body["error"].nil? &&
            body["model"].is_a?(String) && body["model"].present? && valid_usage?(body["usage"])

          output = body["output"]
          return unless output.is_a?(Array) && output.all? { |item| item.is_a?(Hash) && %w[message reasoning].include?(item["type"]) }

          parts = output.select { |item| item["type"] == "message" }.map { |item| item["content"] }
          return unless parts.all?(Array)

          parts = parts.flatten(1)
          return unless parts.all? { |part| part.is_a?(Hash) && part["type"] == "output_text" && part["text"].is_a?(String) }

          result = JSON.parse(parts.pluck("text").join("\n"))
          result if matches_schema?(result, schema)
        rescue JSON::ParserError, EncodingError
          nil
        end

        # Successful replies use RubyLLM's normal accounting. A rejected reply
        # still has an open attempt, so normalize the reliable subset with the
        # same native usage parser before returning a technical failure.
        def self.reliable_usage(body)
          raw = body["usage"] if body.is_a?(Hash)
          raw = {} unless raw.is_a?(Hash)
          input_details = raw["input_tokens_details"] || raw["prompt_tokens_details"]
          usage = {
            "input_tokens" => count(raw["input_tokens"]),
            "output_tokens" => count(raw["output_tokens"]),
            "input_tokens_details" => token_details(input_details, %w[cached_tokens cache_write_tokens]),
            "output_tokens_details" => token_details(raw["output_tokens_details"], %w[reasoning_tokens])
          }
          normalized = RubyLLM::Protocols::Responses::Chat.parse_usage(usage)
          RubyLLM::Tokens.new(input: normalized[:input_tokens], output: normalized[:output_tokens],
            cache_read: normalized[:cache_read_tokens], cache_write: normalized[:cache_write_tokens], thinking: normalized[:thinking_tokens])
        end

        def self.valid_usage?(usage)
          return false unless usage.is_a?(Hash) && count(usage["input_tokens"]) && count(usage["output_tokens"])

          %w[input_tokens_details prompt_tokens_details output_tokens_details].all? do |key|
            usage[key].nil? || usage[key].is_a?(Hash)
          end
        end
        private_class_method :valid_usage?

        # The released synthesis schema uses only closed objects, arrays,
        # strings and integers. Rails validates meaning and citations separately.
        def self.matches_schema?(value, schema)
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
        private_class_method :matches_schema?

        def self.token_details(details, keys)
          details.is_a?(Hash) ? keys.index_with { |key| count(details[key]) } : {}
        end
        private_class_method :token_details

        def self.count(value)
          value if value.is_a?(Integer) && value >= 0
        end
        private_class_method :count
      end
    end
  end
end
