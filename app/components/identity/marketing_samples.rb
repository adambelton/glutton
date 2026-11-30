module Identity
  module MarketingSamples
    RATINGS = [
      { key: "alien", tmdb_id: 348, rating: ::Ratings::Rating::Values::BRILLIANT },
      { key: "the_thing", tmdb_id: 1091, rating: ::Ratings::Rating::Values::BRILLIANT },
      { key: "the_substance", tmdb_id: 933260, rating: ::Ratings::Rating::Values::PRETTY_GOOD }
    ].freeze

    RECOMMENDATION_MATCHES = { 2671 => 91, 310131 => 87, 1083381 => 82 }.freeze
    RECOMMENDATION_FILM_IDS = RECOMMENDATION_MATCHES.keys.freeze

    WATCHLIST_FILM_IDS = [ 2671, 310131 ].freeze
    WATCHED = [
      { tmdb_id: 348, rating: ::Ratings::Rating::Values::BRILLIANT, notes: true },
      { tmdb_id: 1091, rating: ::Ratings::Rating::Values::BRILLIANT, notes: true },
      { tmdb_id: 933260, rating: ::Ratings::Rating::Values::PRETTY_GOOD, notes: true },
      { tmdb_id: 1233413, rating: nil, notes: false },
      { tmdb_id: 2291, rating: ::Ratings::Rating::Values::PRETTY_GOOD, notes: false },
      { tmdb_id: 2667, rating: ::Ratings::Rating::Values::NOT_FOR_ME, notes: true },
      { tmdb_id: 60935, rating: ::Ratings::Rating::Values::NOT_FOR_ME, notes: true },
      { tmdb_id: 250546, rating: ::Ratings::Rating::Values::GARBAGE, notes: true }
    ].freeze

    PROFILE_QUALITY_RANKINGS = {
      top: [
        { key: "slow_building_tension", score: 32 },
        { key: "expressive_practical_effects", score: 28 },
        { key: "believable_environments", score: 25 },
        { key: "human_vulnerability", score: 23 },
        { key: "atmospheric_sound_and_imagery", score: 21 }
      ],
      bottom: [
        { key: "predictable_jump_scares", score: -29 },
        { key: "loud_scare_cues", score: -23 },
        { key: "thematic_repetition", score: -16 },
        { key: "effects_without_dramatic_purpose", score: -10 },
        { key: "thin_characterisation", score: -8 }
      ]
    }.freeze

    FILM_IDS = (RATINGS.map { |sample| sample.fetch(:tmdb_id) } + RECOMMENDATION_FILM_IDS +
      WATCHLIST_FILM_IDS + WATCHED.map { |sample| sample.fetch(:tmdb_id) }).uniq.freeze
  end
end
