class ObserveRatingQualitySets < ActiveRecord::Migration[8.1]
  def up
    if Rails.env.production? && ENV["GLUTTON_RATINGS_CUTOVER"] != "20261231120000"
      raise ActiveRecord::MigrationError, "Isolate writers and follow docs/operations/ratings_scoring_cutover.md"
    end

    execute "SET LOCAL lock_timeout = '5s'"
    execute "LOCK TABLE ratings, rating_quality_assessments, rating_qualities IN ACCESS EXCLUSIVE MODE"
    audit_sources!

    create_table :rating_quality_sets do |t|
      t.references :rating, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.bigint :rating_quality_assessment_id
      t.string :scoring_policy_version
      t.datetime :baseline_observed_at
      t.datetime :comparison_at, null: false
      t.index [ :id, :rating_id ], unique: true
      t.index [ :rating_id, :id ]
      t.index :rating_quality_assessment_id
      t.check_constraint <<~SQL, name: :rating_quality_set_origin
        (baseline_observed_at IS NOT NULL AND rating_quality_assessment_id IS NULL AND scoring_policy_version IS NULL)
        OR (baseline_observed_at IS NULL AND rating_quality_assessment_id IS NOT NULL AND COALESCE(scoring_policy_version,'') <> '')
      SQL
    end
    add_column :ratings, :current_rating_quality_set_id, :bigint
    add_column :rating_qualities, :rating_quality_set_id, :bigint
    observe_baseline
    change_column_null :rating_qualities, :rating_quality_set_id, false
    add_index :rating_qualities, [ :rating_quality_set_id, :quality_id ], unique: true
    add_foreign_key :rating_qualities, :rating_quality_sets, on_delete: :cascade
    add_index :ratings, :current_rating_quality_set_id
    add_foreign_key :ratings, :rating_quality_sets,
      column: [ :current_rating_quality_set_id, :id ], primary_key: [ :id, :rating_id ]

    add_index :ratings, [ :id, :rating_film_id ], unique: true
    create_table :rating_evidence_judgments do |t|
      t.bigint :rating_id, null: false
      t.bigint :rating_film_id, null: false
      t.references :taste_profile_revision, foreign_key: true
      t.string :kind, null: false
      t.string :model, null: false
      t.string :inference_policy_version, null: false
      t.jsonb :input, null: false
      t.jsonb :probabilities, null: false
      t.jsonb :provenance, null: false
      t.timestamps
      t.index [ :id, :rating_id ], unique: true
      t.index [ :rating_id, :kind, :inference_policy_version, :id ], name: :rating_journal_candidates
      t.index [ :rating_film_id, :taste_profile_revision_id, :inference_policy_version, :id ],
        where: "kind = 'profile'", name: :rating_profile_candidates
      t.check_constraint <<~SQL, name: :rating_judgment_shape
        ((kind='journal' AND taste_profile_revision_id IS NULL) OR (kind='profile' AND taste_profile_revision_id IS NOT NULL))
        AND model <> '' AND inference_policy_version <> ''
        AND jsonb_typeof(input)='object' AND input ?& ARRAY['qualities','questions','reaction']
        AND jsonb_typeof(probabilities)='object' AND probabilities <> '{}'
        AND jsonb_typeof(provenance)='object' AND provenance ? 'business_operation_id'
      SQL
    end
    add_foreign_key :rating_evidence_judgments, :ratings,
      column: [ :rating_id, :rating_film_id ], primary_key: [ :id, :rating_film_id ], on_delete: :cascade
  end

  # Legacy group identity already defines the order used by both history readers.
  def observe_baseline
    execute <<~SQL
      INSERT INTO rating_quality_sets (id, rating_id, comparison_at, baseline_observed_at)
      SELECT a.id, a.rating_id, a.created_at, CURRENT_TIMESTAMP FROM rating_quality_assessments a
      WHERE EXISTS (SELECT FROM rating_qualities q WHERE q.rating_quality_assessment_id=a.id)
      ON CONFLICT (id) DO NOTHING;
      UPDATE rating_qualities SET rating_quality_set_id=rating_quality_assessment_id WHERE rating_quality_set_id IS NULL;
      UPDATE ratings r SET current_rating_quality_set_id=h.head
      FROM (SELECT rating_id, MAX(rating_quality_assessment_id) head FROM rating_qualities GROUP BY rating_id) h
      WHERE r.id=h.rating_id AND r.current_rating_quality_set_id IS NULL;
      SELECT setval('rating_quality_sets_id_seq', COALESCE(MAX(id),1), MAX(id) IS NOT NULL) FROM rating_quality_sets;
    SQL
  end

  def down
    raise ActiveRecord::IrreversibleMigration, "Use the verified recovery point or roll forward"
  end

  private

  # The pre-#135 writer used boolean applicability, then #135 introduced
  # determinations. Both give journal decisions precedence over Profile evidence.
  def audit_sources!
    corrections = Hash.new { |hash, source| hash[source] = [] }
    last_id = 0
    loop do
      groups = select_rows(<<~SQL)
        SELECT a.id, a.output->'decisions', (a.output->'implicit_assessment') - 'calls'::text - 'profile'::text,
          (SELECT jsonb_object_agg(q.quality_id, jsonb_build_array(q.id,q.score_source))
           FROM rating_qualities q WHERE q.rating_quality_assessment_id=a.id)
        FROM rating_quality_assessments a WHERE a.id > #{last_id} ORDER BY a.id LIMIT 100
      SQL
      break if groups.empty?

      groups.each do |id, decisions, profile, members|
        last_id = id
        audit_group(JSON.parse(decisions), profile && JSON.parse(profile), JSON.parse(members), corrections)
      rescue KeyError, TypeError, NoMethodError, ArgumentError, JSON::ParserError
        raise ActiveRecord::MigrationError, "Review ambiguous or unapplied rating assessment #{id}", cause: nil
      end
    end
    corrections.each do |source, ids|
      say "Correcting #{ids.size} historical sources to #{source}"
      ids.each_slice(1000) { |batch| execute "UPDATE rating_qualities SET score_source='#{source}' WHERE id IN (#{batch.join(',')})" }
    end
  end

  def audit_group(decisions, profile, members, corrections)
    raise ArgumentError unless decisions.pluck("quality_id").map(&:to_s).sort == members.keys.sort

    legacy = decisions.first.key?("applicable")
    preferences = %w[reinforces exception ruled_out]
    inferred = if profile.nil?
      []
    elsif legacy
      ids = profile.fetch("applicable_quality_ids")
      raise ArgumentError unless ids.is_a?(Array) && ids.all?(Integer) && !profile.key?("determinations")
      ids.map(&:to_s)
    else
      values = profile.fetch("determinations")
      raise ArgumentError unless values.is_a?(Hash) && (values.values - preferences).empty? && !profile.key?("applicable_quality_ids")
      values.keys
    end
    raise ArgumentError unless (inferred - members.keys).empty? && inferred.uniq == inferred

    decisions.each do |decision|
      key = decision.fetch("quality_id").to_s
      direct = if legacy
        value = decision.fetch("applicable")
        raise ArgumentError unless [ true, false ].include?(value) && !decision.key?("determination")
        value
      else
        value = decision.fetch("determination")
        allowed = preferences + %w[praises_execution criticises_execution]
        raise ArgumentError unless (value.nil? || allowed.include?(value)) && !decision.key?("applicable")
        value.present?
      end
      source = if direct
        "rating_journal"
      elsif inferred.include?(key)
        "glutton_profile"
      else
        "rating"
      end
      id, previous = members.fetch(key)
      corrections[source] << id if previous != source
    end
  end
end
