module Registry
  module QualityManagement
    class AssignInitialFilmQualities
      class FilmQualityJudge < RubyLLM::Judge
        VERSION = "1".freeze

        model "jev-1.14.0", provider: :typesafe, assume_model_exists: true

        def self.question_policy
          JSON.parse(File.read(File.join(__dir__, "assess_initial_film_qualities_v#{VERSION}.json"))).merge("version" => VERSION)
        end
      end
    end
  end
end
