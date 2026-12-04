module TasteProfileOpenaiStub
  def add_profile_evidence(user, notes: "The gradual build made me uneasy.")
    film = Registry::Film.create!(title: "Another film with observations")
    Ratings::RatingFilm.create!(user:, film:).submit_rating!(value: "brilliant", notes:)
  end

  def profile_citations(input)
    changes = input.fetch("note_changes").filter_map do |change|
      id = change.fetch("after_rating_id")
      { "rating_id" => id, "quote" => change.fetch("after") } if id
    end
    prior = input.dig("previous_profile", "claims") || []
    retained = prior.flat_map { |claim| claim.fetch("supporting_notes") }.flat_map do |note|
      id = note.fetch("current_rating_id")
      id ? note.fetch("retained_quotes").map { |quote| { "rating_id" => id, "quote" => quote } } : []
    end
    (changes + retained).uniq
  end

  def taste_profile_openai_stub(handler)
    responses = Object.new
    responses.define_singleton_method(:create) do |input:, instructions:, text:, **|
      result = handler.call(input: JSON.parse(input), instructions:, schema: text.fetch(:format).fetch(:schema))
      usage = result.fetch("usage")
      content = Struct.new(:type, :text).new(:output_text, JSON.generate(result.except("provider", "model", "usage")))
      message = Struct.new(:type, :content).new(:message, [ content ])
      tokens = Struct.new(:input_tokens, :output_tokens).new(usage.fetch("input"), usage.fetch("output"))
      Struct.new(:status, :output, :model, :usage).new(:completed, [ message ], result.fetch("model"), tokens)
    end
    Struct.new(:responses).new(responses)
  end
end
