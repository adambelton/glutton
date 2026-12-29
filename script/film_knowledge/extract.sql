-- A single SELECT gives every branch and control total the same MVCC snapshot.
WITH current_members AS (
  SELECT q.* FROM public.film_qualities q
  JOIN public.films f ON f.id = q.film_id AND f.current_film_quality_set_id = q.film_quality_set_id
)
SELECT 'manifest' AS kind, jsonb_build_object(
  'format', 1, 'extracted_at', statement_timestamp(), 'database', current_database(),
  'schema_version', (SELECT max(version) FROM public.schema_migrations),
  'postgres_version', current_setting('server_version'),
  'read_only', current_setting('transaction_read_only'),
  'films', (SELECT count(*) FROM public.films),
  'classified', (SELECT count(DISTINCT film_id) FROM current_members),
  'links', (SELECT count(*) FROM current_members),
  'evaluations', (SELECT count(DISTINCT film_quality_assessment_id) FROM current_members),
  'qualities', (SELECT count(*) FROM public.qualities),
  'categories', (SELECT count(*) FROM public.quality_categories)
)::text AS payload
UNION ALL
SELECT 'category', jsonb_build_array(id, name, maximum_qualities, weight, lock_version)::text
FROM public.quality_categories
UNION ALL
SELECT 'quality', jsonb_build_array(id, quality_category_id, name, match_rule, not_sufficient, lock_version)::text
FROM public.qualities
UNION ALL
SELECT 'film', jsonb_build_array(f.id, f.title, f.release_date, f.tmdb_id, f.wikidata_id,
  jsonb_build_object('original_language', details->'original_language',
    'countries', details->'production_countries', 'genres', details->'genres',
    'vote_count', details->'vote_count', 'fetched_at', f.tmdb_metadata->'fetched_at'),
  f.wikipedia_context, COALESCE(links.accepted, '[]'::jsonb))::text
FROM public.films f
CROSS JOIN LATERAL (SELECT f.tmdb_metadata->'details' AS details) metadata
LEFT JOIN (
  SELECT film_id, jsonb_agg(jsonb_build_array(id, quality_id, film_quality_assessment_id) ORDER BY quality_id) accepted
  FROM current_members GROUP BY film_id
) links ON links.film_id = f.id
UNION ALL
SELECT 'evaluation', jsonb_build_array(e.id, e.film_id, assessment.assessed_at, COALESCE(j.model, assessment.model),
  COALESCE(j.provenance->'question_policy', assessment.question_policy), assessment.minimum_support, assessment.evidence, COALESCE(j.support, assessment.support),
  assessment.selected_quality_ids, assessment.categories,
  (SELECT jsonb_agg(d ORDER BY (d->>'id')::bigint)
   FROM jsonb_array_elements(assessment.definitions) d
   WHERE (assessment.selected_quality_ids) @> jsonb_build_array(d->'id')),
  CASE WHEN assessment.source->'wikipedia_context' IS DISTINCT FROM f.wikipedia_context
       THEN assessment.source->'wikipedia_context' END,
  assessment.source #>> '{wikipedia_context,revision_id}', assessment.status,
  assessment.source->>'title',
  CASE WHEN (assessment.question_policy->'state_fields') ? 'tmdb_overview'
       THEN assessment.source #>> '{tmdb_metadata,details,overview}' END
)::text
FROM public.film_quality_assessments e
LEFT JOIN public.film_quality_judgments j ON j.id = e.film_quality_judgment_id
CROSS JOIN LATERAL jsonb_to_record(e.output) AS assessment(
  assessed_at text, model text, question_policy jsonb, minimum_support numeric, evidence jsonb,
  support jsonb, selected_quality_ids jsonb, categories jsonb, definitions jsonb, source jsonb, status text)
JOIN public.films f ON f.id = e.film_id
WHERE EXISTS (SELECT 1 FROM current_members fq WHERE fq.film_quality_assessment_id = e.id);
