require_relative "tmdb_http"
require "faraday/adapter/net_http"

module TypeSafeTransportStub
  module SyntheticTransport
    def net_http_connection(env)
      return super unless env.url.host == "api.typesafe.ai"

      http = Fiber[:typesafe_test_http]
      raise "Missing synthetic TypeSafe transport" unless http

      http.new(env.url.host, env.url.port)
    end
  end

  Faraday::Adapter::NetHttp.prepend(SyntheticTransport)
  RubyLLM.config.typesafe_api_key = "synthetic-key"

  def self.with_http(http)
    previous = Fiber[:typesafe_test_http]
    Fiber[:typesafe_test_http] = http
    yield
  ensure
    Fiber[:typesafe_test_http] = previous
  end

  def with_typesafe_http(http, &block)
    TypeSafeTransportStub.with_http(http, &block)
  end
end
