require_relative "tmdb_http"

module TypeSafeTransportStub
  # Exercise the pinned Faraday/Net::HTTP adapter without opening a socket.
  # Transactional domain tests roll accounting back with their fixtures. The
  # assignment integration and concurrency tests use real autocommit.
  module SyntheticTransport
    def net_http_connection(env)
      http = Fiber[:typesafe_test_http]
      raise "Missing synthetic TypeSafe transport" unless http

      http.new(env.url.host, env.url.port)
    end
  end

  module SyntheticCredentials
    def run
      super do |context|
        context.config.typesafe_api_key = "synthetic-key" if Fiber[:typesafe_test_http]
        yield context
      end
    end
  end

  module FixtureTransaction
    def require_autocommit!
      super unless Fiber[:typesafe_test_fixture_transaction]
    end
  end

  Foundation::AI::TypeSafeRequest::Adapter.prepend(SyntheticTransport)
  Foundation::AI::TypeSafeRequest.prepend(SyntheticCredentials)
  Foundation::AI::ExecutionContext.singleton_class.prepend(FixtureTransaction)

  def self.with_http(http, fixture_transaction: false)
    previous = Fiber[:typesafe_test_http]
    previous_transaction = Fiber[:typesafe_test_fixture_transaction]
    Fiber[:typesafe_test_http] = http
    Fiber[:typesafe_test_fixture_transaction] = fixture_transaction
    yield
  ensure
    Fiber[:typesafe_test_http] = previous
    Fiber[:typesafe_test_fixture_transaction] = previous_transaction
  end

  def with_typesafe_http(http, &block)
    TypeSafeTransportStub.with_http(http, fixture_transaction: self.class.use_transactional_tests, &block)
  end
end
