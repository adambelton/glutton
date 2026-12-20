module Ratings
  module TasteProfiling
    class TasteProfileSpecialist < RubyLLM::Agent
      VERSION = "2".freeze
      INSTRUCTIONS = File.read(File.join(__dir__, "taste_profile_prompt_v#{VERSION}.txt")).freeze
      SCHEMA = JSON.parse(File.read(File.join(__dir__, "taste_profile_schema_v#{VERSION}.json"))).freeze

      inputs :request_context
      context { request_context }
      model "gpt-6.1-terra", provider: :openai, protocol: :responses
      instructions { TasteProfileSpecialist::INSTRUCTIONS }
      schema({ name: "taste_profile", schema: SCHEMA, strict: true })
      thinking effort: :low
      max_output_tokens 3_200
      provider_options truncation: :disabled, store: false

      def self.prompt_policy
        { "version" => VERSION, "instructions" => INSTRUCTIONS,
          "sha256" => Digest::SHA256.hexdigest(INSTRUCTIONS), "schema" => SCHEMA }
      end

      def self.parse_result(message)
        response = message.raw
        invalid_response unless response.status.between?(200, 299) && message.finish_reason == :stop
        body = response.body
        output = body["output"]
        invalid_response unless body["status"] == "completed" && body["error"].nil? &&
          message.model.is_a?(String) && message.model.present? &&
          output.is_a?(Array) && output.all? { |item| synthesis_output?(item) }

        result = message.parsed
        invalid_response unless matches_schema?(result, SCHEMA)

        usage = body["usage"]
        invalid_response unless usage.is_a?(Hash) && usage.values_at("input_tokens", "output_tokens")
          .all? { |count| count.is_a?(Integer) && count >= 0 }
        [ result, { "input" => usage["input_tokens"], "output" => usage["output_tokens"] } ]
      rescue JSON::ParserError
        invalid_response
      end

      # RubyLLM 2.2.3 can raise ordinary Ruby errors on malformed provider values
      # before returning a Message. Match its response parser or token costing,
      # so application exceptions still propagate with their original backtrace.
      def self.malformed_response_error?(error)
        library = "#{Gem.loaded_specs.fetch("ruby_llm").full_gem_path}/lib/ruby_llm"
        frames = error.backtrace_locations || []
        origin = frames.first&.absolute_path
        if origin == "#{library}/cost.rb"
          return error.is_a?(NoMethodError) && error.name == :zero?
        end

        parser = "#{library}/protocols/responses/"
        origin&.start_with?(parser) && frames.any? do |frame|
          frame.absolute_path == "#{parser}chat.rb" && frame.base_label == "parse_completion_body"
        end
      end

      def self.estimated_cost(message)
        # RubyLLM can fall back to the requested model's price on a catalogue miss.
        RubyLLM.models.find(message.model, provider: :openai)
        usage = message.raw.body.fetch("usage")
        tokens = message.tokens
        input_counts = [ tokens.input, tokens.cache_read, tokens.cache_write ].compact
        return unless input_counts.all? { |count| count.is_a?(Integer) && count >= 0 } &&
          input_counts.sum == usage.fetch("input_tokens") &&
          (tokens.thinking.nil? || (tokens.thinking.is_a?(Integer) && tokens.thinking.between?(0, tokens.output)))

        message.cost.total
      rescue RubyLLM::ModelNotFoundError
        nil
      end

      def self.synthesis_output?(item)
        return true if item["type"] == "reasoning"
        return false unless item["type"] == "message" && item["content"].is_a?(Array)

        item["content"].all? { |part| part["type"] == "output_text" && part["text"].is_a?(String) }
      end

      def self.matches_schema?(value, schema)
        case schema.fetch("type")
        when "object"
          value.is_a?(Hash) && value.keys.sort == schema.fetch("required").sort &&
            schema.fetch("properties").all? { |key, property| matches_schema?(value[key], property) }
        when "array"
          value.is_a?(Array) && value.all? { |item| matches_schema?(item, schema.fetch("items")) }
        when "string" then value.is_a?(String)
        when "integer" then value.is_a?(Integer)
        end
      end

      def self.invalid_response
        raise Errors::TasteProfileRefreshFailed.new(reason: :invalid_response), cause: nil
      end

      private_class_method :synthesis_output?, :matches_schema?, :invalid_response
    end
  end
end
