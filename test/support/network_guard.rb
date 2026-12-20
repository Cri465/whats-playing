require "webmock/minitest"

WebMock.disable_net_connect!(allow_localhost: true)

module NetworkGuard
  class Blocked < StandardError; end

  # The ODEON token comes from a curl subprocess, which WebMock cannot see.
  module TokenBlock
    def acquire_token!(curl: nil)
      raise Blocked, "ODEON token requested in a test"
    end

    def ensure_token!(curl: nil)
      raise Blocked, "ODEON token requested in a test"
    end
  end
end

OdeonUk.singleton_class.prepend(NetworkGuard::TokenBlock)
