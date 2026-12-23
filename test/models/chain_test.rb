require "test_helper"

class ChainTest < ActiveSupport::TestCase
  include EmptyDatabase
  include ActiveJob::TestHelper

  test "name, slug, scraper_key and base_url are required" do
    %i[name slug scraper_key base_url].each do |attribute|
      chain = Chain.new(attribute => nil)
      assert_not chain.valid?
      assert_includes chain.errors[attribute], "can't be blank"
    end
  end

  test "a duplicate slug is invalid" do
    existing = create_chain
    chain = Chain.new(slug: existing.slug)
    assert_not chain.valid?
    assert_includes chain.errors[:slug], "has already been taken"
  end

  test "the database also rejects a duplicate slug" do
    existing = create_chain
    chain = Chain.new(name: "X", slug: existing.slug, scraper_key: "k", base_url: "https://x.example.com")
    assert_raises(ActiveRecord::RecordNotUnique) { chain.save!(validate: false) }
  end

  test "a chain is active and refreshes every 24 hours by default" do
    chain = Chain.new
    assert chain.active
    assert_equal 24, chain.refresh_interval_hours
  end

  test "a refresh interval of 0 is invalid" do
    assert_not Chain.new(refresh_interval_hours: 0).valid?
    assert_includes Chain.new(refresh_interval_hours: 0).tap(&:valid?).errors[:refresh_interval_hours], "must be greater than 0"
  end

  test "refresh window defaults to 60 and must be positive" do
    assert_equal 60, Chain.new.refresh_window_minutes
    assert_not Chain.new(refresh_window_minutes: 0).valid?
    assert_includes Chain.new(refresh_window_minutes: 0).tap(&:valid?).errors[:refresh_window_minutes], "must be greater than 0"
  end

  test "active returns only active chains" do
    active = create_chain
    create_chain(active: false)
    assert_equal [ active ], Chain.active.to_a
  end

  test "refresh queues the chain job" do
    chain = create_chain
    assert_enqueued_with(job: Showings::RefreshChainJob, args: [ chain.slug ], queue: "within_1_hour") { chain.refresh }
  end

  test "refresh_now imports the chain" do
    chain = create_chain
    cinema = create_cinema(chain: chain)
    calls = []
    original = Showings::Importer.method(:call)
    Showings::Importer.define_singleton_method(:call) { |**kwargs| calls << kwargs; :run }
    begin
      assert_equal :run, chain.refresh_now
      chain.refresh_now(cinemas: [ cinema ])
    ensure
      Showings::Importer.define_singleton_method(:call, original)
    end
    assert_equal [ { chain: chain, cinemas: nil }, { chain: chain, cinemas: [ cinema ] } ], calls
  end

  test "gem is the chain's ChainGem" do
    assert_equal ChainGems.fetch("odeon"), create_chain(slug: "odeon", scraper_key: "odeon").gem
    assert_raises(KeyError) { create_chain(scraper_key: "fixture").gem }
  end

  test "sync_cinemas syncs from its gem" do
    chain = create_chain(slug: "odeon", scraper_key: "odeon")
    calls = []
    original = Cinemas::Sync.method(:call)
    Cinemas::Sync.define_singleton_method(:call) { |*args, **kwargs| calls << [ args, kwargs ]; :result }
    begin
      assert_equal :result, chain.sync_cinemas
    ensure
      Cinemas::Sync.define_singleton_method(:call, original)
    end
    assert_equal [ [ [ ChainGems.fetch("odeon") ], {} ] ], calls
  end
end
