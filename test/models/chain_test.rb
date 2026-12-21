require "test_helper"

class ChainTest < ActiveSupport::TestCase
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
end
