# AI and Film Analysis reference index

Start with the [implementation roadmap](implementation_plan.md#ai-standardisation-and-film-analysis). Increment 1A application terminology, Increment 1B physical storage renaming, Foundation AI and the Registry 3A migration are complete. See the [Registry verification](ai_maintainer_reference.md#increment-3a-verification) for its scope and the [active plan](ai_architecture_standardisation.md#implementation-sequence-and-verification-gates) for remaining workload migrations and parity gates.

## Maintained repository references

| Reference | Authority and use |
| --- | --- |
| [AI maintainer reference](ai_maintainer_reference.md) | Current product workflows, providers, settings, persistence, background jobs, traces and diagnosis. Update it after every implementation increment. |
| [AI architecture standardisation](ai_architecture_standardisation.md) | Governs agreed terminology, model, service and current SQL names, Foundation AI, execution persistence, RubyLLM migration, domain acceptance and the seven increments. |
| [Film Analysis domain and workflow](film_analysis_proposal.md) | Governs planned ownership, artifact lifecycle, eleven specialists, editorial and workflow gates, pilot and production prerequisites. |
| [Architecture brief](architecture_brief.md) | Existing ownership, shared reads, durable event coordination, deployment and verification conventions. The proposals state how these extend to future Foundation AI and Film Analysis work. |
| [AI model services design](ai_model_services_design.md), [AI configuration](ai_configuration.md) and [assessment reruns](assessment_reruns.md) | Current service shapes and operational contracts. Increment 1A standardised application names. Increment 1B renamed the PostgreSQL tables and provenance columns. Historical JSON keys and inherited assessment references, established telemetry and event fields, and the SQLite snapshot format retain their compatibility where applicable. |
| [Catalogue snapshot workflow](../script/film_knowledge/README.md) and [extract SQL](../script/film_knowledge/extract.sql) | Existing read-only Registry extraction and analysis workflow. It is a migration consumer, separate from Film Analysis authoring or publication. |
| [RubyLLM agents](https://rubyllm.com/agents/), [judgments](https://rubyllm.com/judgments/), [TypeSafe provider](https://rubyllm.com/configuration-providers/#typesafe), [evaluations](https://rubyllm.com/evaluations/) and [instrumentation](https://rubyllm.com/instrumentation-events/) | Upstream contracts for confirming the selected version and proving behavior at the migration boundary. |
| [TypeSafe System One API](https://docs.typesafe.ai/api/system-one.md) | Upstream judgment protocol. Glutton's domain rules and privacy policy are maintained in its own documentation and code. |
| [Langfuse OpenTelemetry](https://langfuse.com/integrations/native/opentelemetry) | Upstream reference for the retired exporter. [Operational history](operations/third_party_services.md#retired-langfuse-integration) |

The read-only **Glutton AI architecture assessment** at `0de7f149` supplied the lifecycle and persistence baseline. The subsequent **Glutton AI terminology compatibility assessment** identified the foreign keys, score-source trigger, snapshot dependencies, serialized job interfaces and RubyLLM contracts. The actionable findings and decisions are now in the two repository proposals. Earlier architectural recommendations remain background where the agreed direction differs.

## Private Film Analysis archive

The owner-managed archive root is `~/Library/Application Support/Glutton/film-analysis-archive/2026-12-16/`. Begin with its `START_HERE.md`. The paths below are relative to that root. The archive is private and may include licensed content, intermediate analysis and development data. Keep those materials and their generated datasets outside version control. Request access through the owner if the archive is unavailable.

| Archive reference | Consult for |
| --- | --- |
| `01-editorial-and-domain/domain-requirements.md`, `editorial-standard.md` and `evidence-architecture.md` in the same directory | Consolidated domain context, exact evidence and editorial obligations, and links to the archived rules and known limitations. |
| `01-editorial-and-domain/horror-taxonomy.md` and `01-editorial-and-domain/originals/docs/research/film_knowledge/horror-forms.yml` | The authoritative 27-form taxonomy. The YAML's v2 definitions and inclusion/exclusion rules govern use of the IDs listed in the proposal. Historic controlled threat or mechanism files are references for legacy material, not new scoring or editorial policy. |
| `01-editorial-and-domain/specialist-responsibilities.md` and `workflow-architecture.md` in the same directory | Narrow specialist authority, exact input handoffs and hybrid workflow findings. Follow the maintained proposal when archived implementation choices differ. |
| `01-editorial-and-domain/pilot-findings.md` and `next-validation-plan.md` in the same directory | Provenance for the approved four-film rerun, prior exposure and predecessor comparisons. |
| `02-validated-pilots/README.md`, the accepted eight-film package and its independent review package | Exact validation record, independent source/audit findings, and the earlier comparison baselines. Historical local approvals describe those exact builds. |
| `03-regression-and-reference-code/regression-index.md` and `00-index/source-manifest.jsonl` | Failed controls, proof cases and exact original paths or package members. The manifest and archive verification relate each source to its archived representation. |
| `05-historical-experiments/`, `06-working-copy-inventory/`, original package manifests and the pilot findings | Search title variants, release year and prior substantive treatment before selecting a genuinely unfamiliar title. |
| `04-restricted-development-publications/README.md` | Restricted preservation and restoration prerequisites for the existing development publications. This area is not a production seed. |

## Superseded or deferred directions

| Earlier direction or record | Current status |
| --- | --- |
| Retired OpenAI catalogue analysis and hosted prompt-fetch workflow | Retired. Use the maintained [legacy workflow note](ai_maintainer_reference.md#7-legacy-and-proposed-workflows) for its boundary and [current AI guide](ai_maintainer_reference.md) for the live paths. |
| Development Registry brief models, draft/publication runner, preview, Perplexity spike and file-backed pilot workflow | Archived experiments and regression references. The new Film Analysis domain will use the common database-backed contracts in its [proposal](film_analysis_proposal.md). Registry's historical role in publication does not define the new owner. |
| Three-role pilot handoffs, the suggestion to combine role contexts, and direct reuse of prior draft or classification output | Superseded for the next run by eleven isolated specialist responsibilities and from-scratch validation. Keep the older evidence as comparisons and regression material. |
| Earlier cap or quota ideas for film-level horror forms; historical mechanism configuration as an editorial rule | Superseded by screening the authoritative 27-form vocabulary, using independently supported relevance and ordinary-language treatment and mechanisms. There is no arbitrary forms or document-length cap. |
| Earlier global attribution caps and the archived quality-attribution experiments | Historical or deferred. Current Registry initial assignment retains its category ceilings. The future 50-film comparison precedes adoption of the distinction between up to 15 defining scorable qualities and additional unscorable discovery qualities. |
| Earlier recommendation to keep technical execution records domain-specific indefinitely or prefer a generative-only RubyLLM adoption | Superseded by verified consolidation of typed judgment and generative inference. The initial Foundation execution ledger remains as historical data after PR #222 moves current inference to native telemetry and domain provenance. |
| From-scratch pilot, 50-film validation with attribution experiments, production corpus, and automatic import-triggered analysis and publication | Planned in that order. Attribution experiments belong to the 50-film stage. Personal evidence use requires a separate decision. |

## Private documentation archive

The owner-managed general documentation archive starts at `~/Library/Application Support/Glutton/documentation-archive/2026-12-17/START_HERE.md`. It holds historical catalogue research, attribution experiments, superseded designs and operational notes. Use its manifest to recover artifacts with original paths, versions and SHA-256 checksums. Request access through the owner where needed. The Film Analysis archive above retains independent custody and authority.
