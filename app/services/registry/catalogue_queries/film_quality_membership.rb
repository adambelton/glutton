module Registry
  module CatalogueQueries
    class FilmQualityMembership
      def self.ids_by_film(film_ids:, quality_ids: nil)
        assignments = FilmQuality.current.joins(:film_quality_set).where(film_quality_sets: { film_id: film_ids })
        assignments = assignments.where(quality_id: quality_ids) unless quality_ids.nil?
        assignments.pluck("film_quality_sets.film_id", :quality_id).group_by(&:first).transform_values { |rows| rows.map(&:last) }
      end
    end
  end
end
