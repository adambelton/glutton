require "json"
require "net/http"
require "uri"

class RenderPostDeploy
  TERMINAL_DEPLOY_FAILURES = %w[build_failed pre_deploy_failed update_failed canceled deactivated].freeze
  TERMINAL_JOB_FAILURES = %w[failed canceled].freeze
  POLL_ATTEMPTS = 60
  POLL_INTERVAL = 10

  def initialize(commit:, web_service:, worker_service:, api:, pause: Kernel.method(:sleep))
    raise ArgumentError, "Expected a full Git commit SHA" unless commit.match?(/\A[0-9a-f]{40}\z/)
    [ web_service, worker_service ].each do |service|
      raise ArgumentError, "Expected a Render service ID" unless service.match?(/\Asrv-[a-z0-9]+\z/)
    end
    raise ArgumentError, "Web and worker services must differ" if web_service == worker_service

    @commit, @web_service, @worker_service, @api, @pause = commit, web_service, worker_service, api, pause
  end

  def call
    wait_for("both Render services to deploy #{@commit}") do
      [ @web_service, @worker_service ].map { |service| live?(service) }.all?
    end

    jobs_path = "/services/#{@worker_service}/jobs"
    job = @api.call(:post, jobs_path, { startCommand: "bin/rails 'release:enqueue_post_deploy[#{@commit}]'" })
    job_id = job.fetch("id")
    raise "Render returned an invalid job ID" unless job_id.match?(/\Ajob-[a-z0-9]+\z/)

    wait_for("Render job #{job_id} to complete the post-deploy check") do
      status = @api.call(:get, "#{jobs_path}/#{job_id}").fetch("status")
      raise "Render job #{job_id} #{status}" if TERMINAL_JOB_FAILURES.include?(status)

      status == "succeeded"
    end
    job_id
  end

  private

  def live?(service)
    deploy = @api.call(:get, "/services/#{service}/deploys?limit=1").first&.fetch("deploy")
    return false unless deploy&.dig("commit", "id") == @commit

    status = deploy.fetch("status")
    raise "Render deploy for #{service} #{status}" if TERMINAL_DEPLOY_FAILURES.include?(status)

    status == "live"
  end

  def wait_for(description)
    POLL_ATTEMPTS.times do
      return if yield

      @pause.call(POLL_INTERVAL)
    end
    raise "Timed out waiting for #{description}"
  end
end

if $PROGRAM_NAME == __FILE__
  begin
    key = ENV.fetch("RENDER_API_KEY")
    abort "Set the RENDER_API_KEY Actions secret" if key.empty?

    api = lambda do |method, path, payload = nil|
      uri = URI("https://api.render.com/v1#{path}")
      request = (method == :post ? Net::HTTP::Post : Net::HTTP::Get).new(uri)
      request["Authorization"] = "Bearer #{key}"
      request["Accept"] = "application/json"
      if payload
        request.content_type = "application/json"
        request.body = JSON.generate(payload)
      end
      response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 10, read_timeout: 20, max_retries: 0) do |http|
        http.request(request)
      end
      raise "Render API returned HTTP #{response.code}" unless response.is_a?(Net::HTTPSuccess)

      JSON.parse(response.body)
    end

    job_id = RenderPostDeploy.new(commit: ENV.fetch("RELEASE_COMMIT"), web_service: ENV.fetch("RENDER_WEB_SERVICE_ID"),
      worker_service: ENV.fetch("RENDER_WORKER_SERVICE_ID"), api:).call
    puts "Render job #{job_id} completed the post-deploy check"
  rescue JSON::ParserError
    abort "Render API returned invalid JSON"
  rescue ArgumentError, KeyError, RuntimeError, IOError, SystemCallError, SocketError, Timeout::Error => error
    abort error.message
  end
end
