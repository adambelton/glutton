-- A single SELECT gives every branch and control total the same MVCC snapshot.
WITH current_members AS (
  SELECT q.id, s.film_id, q.quality_id, s.film_quality_assessment_id
  FROM public.films f
  JOIN public.film_quality_sets s ON s.id = f.current_film_quality_set_id AND s.film_id = f.id
  JOIN public.film_qualities q ON q.film_quality_set_id = s.id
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
SELECT 'evaluation', jsonb_build_array(a.id, s.film_id, a.created_at, j.model,
  jsonb_build_object('version', j.inference_policy_version, 'questions', j.input->'questions',
                     'evidence_policy', j.input #> '{state,evidence_policy}'),
  a.output->'minimum_support', '{}'::jsonb, j.probabilities, selection.ids, a.output->'categories',
  selection.definitions,
  CASE WHEN source.wikipedia IS DISTINCT FROM f.wikipedia_context THEN source.wikipedia END,
  source.wikipedia->>'revision_id', 'completed', j.input #>> '{state,film_title}', NULL
)::text
FROM public.films f
JOIN public.film_quality_sets s ON s.id = f.current_film_quality_set_id AND s.film_id = f.id
JOIN public.film_quality_assessments a ON a.id = s.film_quality_assessment_id
JOIN public.film_quality_judgments j ON j.id = a.film_quality_judgment_id
CROSS JOIN LATERAL (
  SELECT coalesce(a.output->'wikipedia_metadata', j.provenance->'wikipedia')
    || (j.input #> '{source,wikipedia_context}')
    || jsonb_build_object('source_paragraphs', j.input #> '{state,source_paragraphs}') AS wikipedia
) source
CROSS JOIN LATERAL (
  SELECT jsonb_agg(d->'quality_id' ORDER BY position) AS ids,
         jsonb_agg(definition || jsonb_build_object('quality_category_id', d->'quality_category_id')
                   ORDER BY (definition->>'id')::bigint) AS definitions
  FROM jsonb_array_elements(a.output->'selection_decisions') WITH ORDINALITY decisions(d, position)
  JOIN jsonb_array_elements(j.input->'definitions') definition ON definition->'id' = d->'quality_id'
  WHERE d->>'reason' = 'selected'
) selection
WHERE EXISTS (SELECT FROM current_members m WHERE m.film_quality_assessment_id = a.id);
