module Foundation
  module AI
    module Compatibility
      module OpenAIResponses
        def self.structured_result(body, schema:)
          return unless body.is_a?(Hash) && body["status"] == "completed" && body["error"].nil? &&
            body["model"].is_a?(String) && body["model"].present?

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
          input = count(raw["input_tokens"])
          output = count(raw["output_tokens"])
          input_details = input_breakdown(raw, input)
          output_details = output_breakdown(raw, output)
          usage = {
            "input_tokens" => (input if input_details),
            "output_tokens" => output,
            "input_tokens_details" => input_details,
            "output_tokens_details" => output_details
          }
          normalized = RubyLLM::Protocols::Responses::Chat.parse_usage(usage)
          RubyLLM::Tokens.new(input: normalized[:input_tokens], output: normalized[:output_tokens],
            cache_read: normalized[:cache_read_tokens], cache_write: normalized[:cache_write_tokens], thinking: normalized[:thinking_tokens])
        end

        def self.valid_usage?(usage)
          return false unless usage.is_a?(Hash)

          input = count(usage["input_tokens"])
          output = count(usage["output_tokens"])
          return false unless input && output
          return false if usage.key?("total_tokens") && count(usage["total_tokens"]) != input + output

          !input_breakdown(usage, input).nil? && !output_breakdown(usage, output).nil?
        end

        def self.input_breakdown(usage, input)
          keys = %w[input_tokens_details prompt_tokens_details].select { |key| usage.key?(key) }
          return {} if keys.empty?
          return unless input

          details = keys.map do |key|
            group = usage[key]
            return unless group.is_a?(Hash) && count(group["cached_tokens"])
            return if group.key?("cache_write_tokens") && !count(group["cache_write_tokens"])

            group.slice("cached_tokens", "cache_write_tokens")
          end
          return unless details.uniq.one?

          group = details.first
          group if group.values.sum <= input
        end
        private_class_method :input_breakdown

        def self.output_breakdown(usage, output)
          return {} unless usage.key?("output_tokens_details")

          group = usage["output_tokens_details"]
          return unless output && group.is_a?(Hash)

          reasoning = count(group["reasoning_tokens"])
          { "reasoning_tokens" => reasoning } if reasoning && reasoning <= output
        end
        private_class_method :output_breakdown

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

        def self.count(value)
          value if value.is_a?(Integer) && value >= 0
        end
        private_class_method :count
      end
    end
  end
end
