require "test_helper"

class TmdbTest < ActiveSupport::TestCase
  test "client raises Unauthorized without a token" do
    with_tmdb(nil) { assert_raises(Tmdb::Unauthorized) { Tmdb.client } }
  end

  test "configured? is false without a token or client" do
    with_tmdb(nil) { assert_not Tmdb.configured? }
  end

  test "configured? is true with an injected client" do
    with_tmdb(FakeTmdb.new) { assert Tmdb.configured? }
  end
end
