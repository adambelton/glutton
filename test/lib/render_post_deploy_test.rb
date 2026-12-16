require "test_helper"
require Rails.root.join("script/render_post_deploy")

class RenderPostDeployTest < ActiveSupport::TestCase
  COMMIT = "a" * 40
  WEB_DEPLOYS = "/services/srv-web/deploys?limit=1"
  WORKER_DEPLOYS = "/services/srv-worker/deploys?limit=1"
  JOBS = "/services/srv-worker/jobs"

  test "waits for both matching live services and a successful enqueue job" do
    worker_states = [ deployment("live", commit: "b" * 40), deployment("live") ]
    job_states = [ { "status" => "pending" }, { "status" => "succeeded" } ]
    posted = false
    api = lambda do |method, path, payload = nil|
      case path
      when WEB_DEPLOYS then deployment("live")
      when WORKER_DEPLOYS then worker_states.shift
      when JOBS
        assert_empty worker_states
        assert_equal :post, method
        assert_equal({ startCommand: "bin/rails 'release:enqueue_post_deploy[#{COMMIT}]'" }, payload)
        posted = true
        { "id" => "job-example" }
      when "#{JOBS}/job-example"
        assert posted
        job_states.shift
      else
        flunk "Unexpected request #{path}"
      end
    end

    assert_equal "job-example", launch(api)
    assert_empty job_states
  end

  test "a failed rollout never starts the one-off job" do
    api = lambda do |method, path|
      assert_equal :get, method
      assert_includes [ WEB_DEPLOYS, WORKER_DEPLOYS ], path
      deployment(path == WEB_DEPLOYS ? "live" : "pre_deploy_failed")
    end

    assert_match(/pre_deploy_failed/, assert_raises(RuntimeError) { launch(api) }.message)
  end

  test "a failed one-off job fails the release check" do
    api = lambda do |_method, path, _payload = nil|
      case path
      when WEB_DEPLOYS, WORKER_DEPLOYS then deployment("live")
      when JOBS then { "id" => "job-example" }
      when "#{JOBS}/job-example" then { "status" => "failed" }
      end
    end

    assert_match(/job-example failed/, assert_raises(RuntimeError) { launch(api) }.message)
  end

  private

  def deployment(status, commit: COMMIT)
    [ { "deploy" => { "commit" => { "id" => commit }, "status" => status } } ]
  end

  def launch(api)
    RenderPostDeploy.new(commit: COMMIT, web_service: "srv-web", worker_service: "srv-worker", api:, pause: ->(_seconds) { }).call
  end
end
