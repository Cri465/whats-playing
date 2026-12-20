require "test_helper"

class NetworkGuardTest < ActiveSupport::TestCase
  test "an outgoing HTTP request is refused" do
    assert_raises(WebMock::NetConnectNotAllowedError) do
      Net::HTTP.get(URI("https://example.com/"))
    end
  end

  test "asking for an ODEON token is refused" do
    assert_raises(NetworkGuard::Blocked) { OdeonUk.acquire_token! }
    assert_raises(NetworkGuard::Blocked) { OdeonUk.ensure_token! }
  end

  test "the database still works" do
    assert_kind_of Integer, Chain.count
  end
end
