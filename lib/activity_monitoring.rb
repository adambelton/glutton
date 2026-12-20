require "opentelemetry/sdk"
require "opentelemetry/semconv"
require "opentelemetry/exporter/otlp"

require "opentelemetry-instrumentation-active_job"

require_relative "activity_monitoring/span_session"
require_relative "activity_monitoring/operation"

module ActivityMonitoring
  OPERATION_NOTIFICATION = "operation.glutton".freeze

  OPERATION_CONTEXT = OpenTelemetry::Context.create_key("glutton.operation.context")
  TraceReference = Data.define(:trace_id, :span_id)
  private_constant :OPERATION_CONTEXT, :TraceReference

  module Activities
    SEARCH_FILMS = :search_films
    RANK_RECOMMENDATION_FILMS = :rank_recommendation_films
    CREATE_RATING_FILM = :create_rating_film
    PUBLISH_COMMUNITY_CURATION = :publish_community_curation
    OPEN_FILM_DEBRIEF = :open_film_debrief
  end

  module BusinessOutcomes
    ALREADY_ASSESSED = :already_assessed
    ALREADY_ASSIGNED = :already_assigned
    ASSESSED = :assessed
    DUPLICATE = :duplicate
    NO_QUALITIES = :no_qualities
    OPENED_EXISTING = :opened_existing
    PUBLISHED = :published
    PUBLISHED_WITHOUT_MODEL = :published_without_model
    REJECTED = :rejected
    REMOVED = :removed
    SUPERSEDED = :superseded
    UNCHANGED = :unchanged
  end

  ACTIVITY_NAMES = {
    Activities::SEARCH_FILMS => "search films",
    Activities::RANK_RECOMMENDATION_FILMS => "rank recommendation films",
    Activities::CREATE_RATING_FILM => "create rating film",
    Activities::PUBLISH_COMMUNITY_CURATION => "publish community curation",
    Activities::OPEN_FILM_DEBRIEF => "open film debrief"
  }.freeze
  private_constant :ACTIVITY_NAMES

  REGISTRATION_UNAVAILABLE = :registration_unavailable
  REGISTRATION_CONFLICT = :registration_conflict
  SIGN_IN_REQUIRED = :sign_in_required
  private_constant :REGISTRATION_UNAVAILABLE, :REGISTRATION_CONFLICT, :SIGN_IN_REQUIRED

  module Scopes
    OPERATIONS = "glutton.operations".freeze
    ACTIVE_JOB = OpenTelemetry::Instrumentation::ActiveJob.name

    RUBY_LLM = "ruby_llm".freeze

    ALL = [ OPERATIONS, ACTIVE_JOB, RUBY_LLM ].freeze
  end

  module Attributes
    HTTP_REQUEST_METHOD = OpenTelemetry::SemConv::HTTP::HTTP_REQUEST_METHOD
    HTTP_RESPONSE_STATUS = OpenTelemetry::SemConv::HTTP::HTTP_RESPONSE_STATUS_CODE
    ERROR_TYPE = OpenTelemetry::SemConv::ERROR::ERROR_TYPE
    RATINGS_NOTE_COUNT = "ratings.notes.count".freeze
    RATINGS_QUALITY_COUNT = "ratings.qualities.count".freeze
    PROFILE_REFRESH_GENERATION = "profile_refresh.generation".freeze
    TASTE_PROFILE_SYNTHESIS_ID = "taste_profile_synthesis.id".freeze
    WORKER_WAIT_SECONDS = {
      job: "wait.job.seconds", profile_refresh: "wait.profile_refresh.seconds",
      reassessment: "wait.reassessment.seconds", event_delivery: "wait.event_delivery.seconds"
    }.freeze

    DOMAIN = "glutton.domain".freeze
    FILM_ID = "film.id".freeze
    FILM_QUALITY_ASSESSMENT_ID = "film_quality_assessment.id".freeze
    OPERATION = "glutton.operation".freeze
    OUTCOME = "outcome".freeze
    REJECTION_TYPE = "glutton.rejection.type".freeze
    REQUEST_ID = "request.id".freeze
    USER_ID = "user.id".freeze
    RATING_ID = "rating.id".freeze
    RATING_QUALITY_ASSESSMENT_ID = "rating_quality_assessment.id".freeze
    PROFILE_REVISION_ID = "profile_revision.id".freeze
    PROFILE_REFRESH_REQUESTED = "profile_refresh.requested".freeze
    EVENT_ID = "event.id".freeze
    CORRELATION_ID = "correlation.id".freeze
    AI_EXECUTION_ID = "glutton.ai.execution.id".freeze
    AI_SPECIALIST = "glutton.ai.specialist".freeze
    AI_SPECIALIST_OPERATION = "glutton.ai.specialist.operation".freeze
    AI_BUSINESS_OPERATION_ID = "glutton.ai.business_operation.id".freeze
    SUBSCRIBER = "subscriber".freeze
    DELIVERY_ID = "delivery.id".freeze
    DELIVERY_COUNT = "delivery.count".freeze
    DELIVERY_AGE_MS = "delivery.age_ms".freeze
    ATTEMPT = "attempt".freeze
    OVERDUE = "glutton.overdue".freeze

    GEN_AI = OpenTelemetry::SemConv::Incubating::GEN_AI
    RUBY_LLM_REDACTED_ATTRIBUTES = [
      GEN_AI::GEN_AI_RESPONSE_MODEL,
      GEN_AI::GEN_AI_RESPONSE_FINISH_REASONS,
      GEN_AI::GEN_AI_TOOL_CALL_ID,
      GEN_AI::GEN_AI_TOOL_DESCRIPTION,
      GEN_AI::GEN_AI_AGENT_DESCRIPTION,
      GEN_AI::GEN_AI_CONVERSATION_ID
    ].freeze
    private_constant :GEN_AI
  end

  OPERATION_METADATA = {
    domain: Attributes::DOMAIN, user_id: Attributes::USER_ID, film_id: Attributes::FILM_ID, rating_id: Attributes::RATING_ID,
    film_quality_assessment_id: Attributes::FILM_QUALITY_ASSESSMENT_ID,
    rating_quality_assessment_id: Attributes::RATING_QUALITY_ASSESSMENT_ID,
    profile_revision_id: Attributes::PROFILE_REVISION_ID, profile_synthesis_id: Attributes::TASTE_PROFILE_SYNTHESIS_ID,
    profile_refresh_generation: Attributes::PROFILE_REFRESH_GENERATION,
    business_operation_id: Attributes::AI_BUSINESS_OPERATION_ID, note_count: Attributes::RATINGS_NOTE_COUNT,
    quality_count: Attributes::RATINGS_QUALITY_COUNT, event_id: Attributes::EVENT_ID,
    correlation_id: Attributes::CORRELATION_ID, subscriber: Attributes::SUBSCRIBER, delivery_id: Attributes::DELIVERY_ID,
    delivery_count: Attributes::DELIVERY_COUNT
  }.freeze
  private_constant :OPERATION_METADATA

  module ScheduledJobs
    DOMAIN_EVENT_SWEEP = "DispatchDomainEventsJob".freeze
    WORKER_BACKLOG = "ReportWorkerHealthJob".freeze
    RATINGS_TASTE_PROFILE_REFRESH = "Ratings::DispatchPendingProfileRefreshesJob".freeze
  end

  HONEYCOMB_HOSTS = { "eu" => "api.eu1.honeycomb.io".freeze, "us" => "api.honeycomb.io".freeze }.freeze

  class OperationSubscriber
    def start(_name, _id, payload)
      payload[:monitoring_session] = ActivityMonitoring.start_operation(payload.fetch(:operation), domain: payload.fetch(:domain))
    end

    def finish(_name, _id, payload)
      payload[:monitoring_session]&.finish(error: payload[:exception_object], expected_failure: payload[:expected_failure])
    end
  end

  class Exporter < OpenTelemetry::Exporter::OTLP::Exporter
    def export(spans, timeout: nil)
      # Active Job records raw exception messages and stack traces in span events.
      safe_spans = spans.map do |original|
        span = original.dup
        exception_type = Array(original.events).filter_map { |event| event.attributes&.fetch(OpenTelemetry::SemConv::EXCEPTION::EXCEPTION_TYPE, nil) }.first
        if exception_type
          span.attributes = (original.attributes || {}).merge(Attributes::ERROR_TYPE => exception_type)
          span.total_recorded_attributes += 1 unless original.attributes&.key?(Attributes::ERROR_TYPE)
        end
        if span.instrumentation_scope.name == Scopes::RUBY_LLM
          span.attributes = span.attributes.to_h.except(*Attributes::RUBY_LLM_REDACTED_ATTRIBUTES)
          span.total_recorded_attributes = span.attributes.size
        end
        span.events = nil
        span.status = OpenTelemetry::Trace::Status.error if span.status.code == OpenTelemetry::Trace::Status::ERROR
        span
      end
      super(safe_spans, timeout:)
    end
  end

  class Processor < OpenTelemetry::SDK::Trace::Export::BatchSpanProcessor
    def on_finish(span)
      return unless Scopes::ALL.include?(span.instrumentation_scope.name)

      super
    end
  end

  class << self
    attr_accessor :operation_tracer

    def configure
      environment = ENV.fetch("HONEYCOMB_ENVIRONMENT", Rails.env.to_s)
      exporter = application_exporter
      resource = OpenTelemetry::SDK::Resources::Resource.create(
        OpenTelemetry::SemConv::SERVICE::SERVICE_NAME => "glutton-#{environment}",
        OpenTelemetry::SemConv::DEPLOYMENT::DEPLOYMENT_ENVIRONMENT_NAME => environment,
        OpenTelemetry::SemConv::SERVICE::SERVICE_VERSION => ENV.fetch("RENDER_GIT_COMMIT", "local")
      )
      OpenTelemetry::SDK.configure do |config|
        config.resource = resource
        config.propagators = [ OpenTelemetry::Trace::Propagation::TraceContext.text_map_propagator ]
        processor = exporter ? Processor.new(exporter) : OpenTelemetry::SDK::Trace::SpanProcessor.new
        config.add_span_processor(processor)
        config.use(Scopes::ACTIVE_JOB, span_naming: :job_class, propagation_style: :child) if exporter
      end
      provider = OpenTelemetry.tracer_provider
      self.operation_tracer = provider.tracer(Scopes::OPERATIONS) if exporter
      at_exit { provider.shutdown(timeout: 5) }
    end

    def application_exporter
      endpoint = ENV["OTEL_EXPORTER_OTLP_TRACES_ENDPOINT"].presence
      return Exporter.new(endpoint:, timeout: 5) if endpoint

      key = ENV["HONEYCOMB_API_KEY"]
      return if key.blank?

      host = HONEYCOMB_HOSTS.fetch(ENV.fetch("HONEYCOMB_REGION"))
      Exporter.new(endpoint: "https://#{host}/v1/traces",
        headers: { "x-honeycomb-team" => key }, compression: "gzip", timeout: 5)
    end
    private :application_exporter

    def start_operation(name, domain:)
      return unless operation_tracer

      business_session(name, parent: operation_context, attributes: { Attributes::DOMAIN => domain })
    end

    def operation(name, parent: correlation_reference, related: [], expected_failure: nil, **metadata)
      return yield Operation.new(OpenTelemetry::Trace::Span::INVALID) unless operation_tracer

      attributes = metadata.transform_keys { |key| OPERATION_METADATA.fetch(key) }
      session = business_session(name, parent: context_for(parent), attributes:, links: related.filter_map { |reference| link(reference) })
      session.record(expected_failure:) { |operation| yield operation }
    end

    def http_request(name, request:)
      return yield Operation.new(OpenTelemetry::Trace::Span::INVALID) unless operation_tracer

      attributes = { Attributes::HTTP_REQUEST_METHOD => request.request_method, Attributes::REQUEST_ID => request.request_id }
      business_session(name, parent: OpenTelemetry::Context.empty, attributes:, kind: :server).record { |operation| yield operation }
    end

    def record_outcome(outcome)
      current_operation&.record_outcome(outcome)
    end

    def record_metadata(**metadata)
      current_operation&.record_metadata(**metadata)
    end

    def record_activity(activity)
      current_operation&.record_activity(activity)
    end

    def registration_unavailable
      record_outcome(REGISTRATION_UNAVAILABLE)
    end

    def registration_conflict
      record_outcome(REGISTRATION_CONFLICT)
    end

    def sign_in_required
      record_outcome(SIGN_IN_REQUIRED)
    end

    def already_assessed
      record_outcome(BusinessOutcomes::ALREADY_ASSESSED)
    end

    def superseded
      record_outcome(BusinessOutcomes::SUPERSEDED)
    end

    def removed
      record_outcome(BusinessOutcomes::REMOVED)
    end

    def no_qualities
      record_outcome(BusinessOutcomes::NO_QUALITIES)
    end

    def duplicate_report
      record_outcome(BusinessOutcomes::DUPLICATE)
    end

    def search_films
      record_activity(Activities::SEARCH_FILMS)
    end

    def rank_recommendation_films
      record_activity(Activities::RANK_RECOMMENDATION_FILMS)
    end

    def create_rating_film
      record_activity(Activities::CREATE_RATING_FILM)
    end

    def publish_community_curation
      record_activity(Activities::PUBLISH_COMMUNITY_CURATION)
    end

    def open_film_debrief
      record_activity(Activities::OPEN_FILM_DEBRIEF)
    end

    def profile_refresh_requested
      current_operation&.profile_refresh_requested
    end

    def monitor_worker_backlog?
      operation_tracer.present?
    end

    def report_worker_health
      return unless monitor_worker_backlog?

      current_operation&.record_worker_health(yield)
    end

    def lookup_correlation
      yield if operation_tracer
    end

    def operation_correlation_id
      OpenTelemetry::Trace.current_span(operation_context).context.then { |context| context.hex_trace_id if context.valid? }
    end

    def business_session(name, parent:, attributes:, links: [], kind: :internal)
      SpanSession.new(operation_tracer, name, span_class: Operation, parent:, attributes:, links:, kind:, business_operation: true)
    end
    private :business_session

    # Wakeup dispatch serves unrelated publishers. Individual deliveries
    # reattach to the trace captured with their persisted domain event.
    def without_inherited_trace(&block)
      OpenTelemetry::Context.with_current(OpenTelemetry::Context.empty, &block)
    end

    def model_execution_reference
      trace_reference(OpenTelemetry::Trace.current_span.context)
    end

    def correlate_ai_execution(execution)
      span = OpenTelemetry::Trace.current_span
      reference = trace_reference(span.context)
      Operation.new(span).correlate_ai_execution(execution) if reference.present?
      reference
    end

    def trace_reference(context)
      TraceReference.new(trace_id: context.hex_trace_id, span_id: context.hex_span_id) if context.valid?
    end
    private :trace_reference

    # Keep application operations on their original trace while the isolated
    # operation starts its own trace in a dedicated instrumentation pipeline.
    def with_isolated_trace(&block)
      context = OpenTelemetry::Context.empty.set_value(OPERATION_CONTEXT, operation_context)
      OpenTelemetry::Context.with_current(context, &block)
    end

    def operation_context
      saved = OpenTelemetry::Context.value(OPERATION_CONTEXT)
      return saved if saved.present?

      span = OpenTelemetry::Trace.current_span
      if span.is_a?(OpenTelemetry::SDK::Trace::Span) && [ Scopes::ACTIVE_JOB, Scopes::OPERATIONS ].include?(span.instrumentation_scope.name)
        OpenTelemetry::Context.current
      else
        OpenTelemetry::Context.empty
      end
    end
    private :operation_context

    def current_operation
      span = OpenTelemetry::Trace.current_span(operation_context)
      Operation.new(span) if span.context.valid?
    end
    private :current_operation

    def correlation_reference
      return unless operation_tracer

      context = OpenTelemetry::Trace.current_span(operation_context).context
      "00-#{context.hex_trace_id}-#{context.hex_span_id}-01" if context.valid?
    end

    def context_for(parent)
      OpenTelemetry::Trace::Propagation::TraceContext.text_map_propagator.extract(
        { "traceparent" => parent }, context: OpenTelemetry::Context.empty)
    end
    private :context_for

    def link(reference)
      context = OpenTelemetry::Trace.current_span(context_for(reference)).context
      OpenTelemetry::Trace::Link.new(context) if context.valid?
    end
    private :link
  end
end
