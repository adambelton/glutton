module Registry
  module CatalogueQueries
    class CatalogueOverview
      Overview = Data.define(:film_count, :recent_additions)

      def self.call(limit:)
        Overview.new(film_count: Film.count, recent_additions: Film.order(created_at: :desc, id: :desc).limit(limit).to_a)
      end
    end
  end
end
