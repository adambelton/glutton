module Registry
  module QualityManagement
    class AssignInitialFilmQualities
      class CaptureQualityVocabulary
        def self.call
          definitions = Quality.order(:id).map do |quality|
            if quality.match_rule.blank? || quality.not_sufficient.blank?
              raise Errors::AssignmentFailed.new(reason: :invalid_vocabulary)
            end
            { "id" => quality.id, "name" => quality.name, "quality_category_id" => quality.quality_category_id,
              "match_rule" => quality.match_rule, "not_sufficient" => quality.not_sufficient }
          end
          categories = QualityCategory.order(:id).map do |quality_category|
            { "id" => quality_category.id, "name" => quality_category.name, "maximum_qualities" => quality_category.maximum_qualities }
          end
          if definitions.empty? || definitions.any? { |definition| categories.none? { |category| category.fetch("id") == definition.fetch("quality_category_id") } }
            raise Errors::AssignmentFailed.new(reason: :invalid_vocabulary)
          end
          [ definitions, categories ]
        end
      end
    end
  end
end
