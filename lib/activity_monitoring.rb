require "opentelemetry/sdk"
require "opentelemetry/semconv"
require "opentelemetry/exporter/otlp"

require "opentelemetry-instrumentation-active_job"

require_relative "activity_monitoring/span_session"
require_relative "activity_monitoring/ai_span"
require_relative "activity_monitoring/operation_span"

module ActivityMonitoring
  OPERATION_NOTIFICATION = "operation.glutton".freeze

  AI_WORKFLOW_TAGS = OpenTelemetry::Context.create_key("glutton.ai.workflow.tags")
  OPERATION_CONTEXT = OpenTelemetry::Context.create_key("glutton.operation.context")
  AI_EXECUTION_SCOPE = OpenTelemetry::Context.create_key("glutton.ai.operation")
  TraceReference = Data.define(:trace_id, :span_id)
  private_constant :AI_WORKFLOW_TAGS, :OPERATION_CONTEXT, :AI_EXECUTION_SCOPE, :TraceReference

  module Scopes
    OPERATIONS = "glutton.operations".freeze
    RATINGS = "glutton.ratings".freeze
    CONNECTION_CHECK = "glutton.ai.connection-check".freeze
    ACTIVE_JOB = OpenTelemetry::Instrumentation::ActiveJob.name

    RUBY_LLM = "ruby_llm".freeze

    ALL = [ OPERATIONS, ACTIVE_JOB, RUBY_LLM ].freeze
  end

  module Attributes
      module Langfuse
        TRACE_NAME = "langfuse.trace.name".freeze
        ENVIRONMENT = "langfuse.environment".freeze
        TAGS = "langfuse.trace.tags".freeze
        VERSION = "langfuse.version".freeze
        TYPE = "langfuse.observation.type".freeze
        INPUT = "langfuse.observation.input".freeze
        OUTPUT = "langfuse.observation.output".freeze
        MODEL = "langfuse.observation.model.name".freeze
        PARAMETERS = "langfuse.observation.model.parameters".freeze
        USAGE = "langfuse.observation.usage_details".freeze
        COST = "langfuse.observation.cost_details".freeze
        LEVEL = "langfuse.observation.level".freeze
        RESPONSE_ID = "langfuse.observation.metadata.response_id".freeze
        RESPONSE_STATUS = "langfuse.observation.metadata.response_status".freeze
      end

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

  module Operations
    SEARCH_FILMS = "search films".freeze
    RANK_RECOMMENDATION_FILMS = "rank recommendation films".freeze
    CREATE_RATING_FILM = "create rating film".freeze
    PUBLISH_COMMUNITY_CURATION = "publish community curation".freeze
    OPEN_FILM_DEBRIEF = "open film debrief".freeze
  end

  module Outcomes
    REJECTED = "rejected".freeze
    PUBLISHED = "published".freeze
  end

  module CommunityOutcomes
    DUPLICATE = "duplicate".freeze
    PUBLISHED = Outcomes::PUBLISHED
    OPENED_EXISTING = "opened_existing".freeze
  end

  module ProfileRefreshOutcomes
    UNCHANGED = "unchanged".freeze
    PUBLISHED_WITHOUT_MODEL = "published_without_model".freeze
  end

  module IdentityOutcomes
    SIGN_IN_REQUIRED = "sign_in_required".freeze
    REGISTRATION_UNAVAILABLE = "registration_unavailable".freeze
    REGISTRATION_CONFLICT = "registration_conflict".freeze
  end

  module WorkerOutcomes
    HEALTHY = "healthy".freeze
    OVERDUE = "overdue".freeze
  end

  module AssessmentOutcomes
    ALREADY_ASSIGNED = "already_assigned".freeze
    ALREADY_ASSESSED = "already_assessed".freeze
    NO_QUALITIES = "no_qualities".freeze
    ASSESSED = "assessed".freeze
    SUPERSEDED = "superseded".freeze
    REMOVED = "removed".freeze
  end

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

      SpanSession.new(operation_tracer, name, span_class: OperationSpan, parent: operation_context, attributes: { Attributes::DOMAIN => domain })
    end

    def trace_operation(name, attributes: {}, parent: traceparent, links: [], kind: :internal)
      return yield unless operation_tracer

      session = SpanSession.new(operation_tracer, name, span_class: OperationSpan, parent: context_for(parent), attributes:, links:, kind:)
      session.record { |span| yield span }
    end

    def trace_http_request(name, request:)
      attributes = { Attributes::HTTP_REQUEST_METHOD => request.request_method, Attributes::REQUEST_ID => request.request_id }
      trace_operation(name, parent: nil, kind: :server, attributes:) { |span| yield span }
    end

    # Wakeup dispatch serves unrelated publishers. Individual deliveries
    # reattach to the trace captured with their persisted domain event.
    def without_inherited_trace(&block)
      OpenTelemetry::Context.with_current(OpenTelemetry::Context.empty, &block)
    end

    def ai_execution_scope
      OpenTelemetry::Context.value(AI_EXECUTION_SCOPE)
    end

    def with_ai_execution_scope(scope, &block)
      OpenTelemetry::Context.with_value(AI_EXECUTION_SCOPE, scope, &block)
    end

    def current_trace
      trace_reference(OpenTelemetry::Trace.current_span.context)
    end

    def correlate_ai_execution(execution)
      span = OpenTelemetry::Trace.current_span
      reference = trace_reference(span.context)
      OperationSpan.new(span).correlate_ai_execution(execution) if reference.present?
      reference
    end

    def trace_reference(context)
      TraceReference.new(trace_id: context.hex_trace_id, span_id: context.hex_span_id) if context.valid?
    end
    private :trace_reference

    def trace_ai_workflow(name, scope:, tags:, input:, provider: ai_tracer_provider, environment: Rails.application.config.x.langfuse_environment, version: nil)
      tracer = ai_tracer(scope, provider:)
      context = OpenTelemetry::Context.empty.set_value(OPERATION_CONTEXT, operation_context).set_value(AI_WORKFLOW_TAGS, tags)
      OpenTelemetry::Context.with_current(context) do
        AiSpan.record(tracer, name, type: "span", trace_name: name, tags:, input:, environment:, version:) do |span|
          yield span, tracer
        end
      end
    ensure
      provider&.force_flush(timeout: 5)
    end

    def trace_ai_generation(name, tracer:, tags: OpenTelemetry::Context.value(AI_WORKFLOW_TAGS), input: nil, environment: Rails.application.config.x.langfuse_environment,
      model: nil, parameters: nil, trace_name: nil, version: nil, &block)
      AiSpan.record(tracer, name, type: "generation", tags:, input:, environment:, model:, parameters:, trace_name:, version:, &block)
    end

    def ai_tracer_provider
      Rails.application.config.x.langfuse_tracer_provider
    end

    def ai_tracer(scope, provider:)
      (provider || OpenTelemetry::Trace::TracerProvider.new).tracer(scope, "1")
    end

    def operation_context
      OpenTelemetry::Context.value(OPERATION_CONTEXT) || OpenTelemetry::Context.current
    end
    private :operation_context

    def current_operation_span
      span = OpenTelemetry::Trace.current_span(operation_context)
      OperationSpan.new(span) if operation_tracer || span.context.valid?
    end

    def traceparent
      return unless operation_tracer

      context = OpenTelemetry::Trace.current_span(operation_context).context
      "00-#{context.hex_trace_id}-#{context.hex_span_id}-01" if context&.valid?
    end

    def context_for(parent)
      OpenTelemetry::Trace::Propagation::TraceContext.text_map_propagator.extract(
        { "traceparent" => parent }, context: OpenTelemetry::Context.empty)
    end

    def link(parent)
      context = OpenTelemetry::Trace.current_span(context_for(parent)).context
      OpenTelemetry::Trace::Link.new(context) if context.valid?
    end
  end
end
