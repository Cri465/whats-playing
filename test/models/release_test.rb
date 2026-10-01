require "test_helper"

class ReleaseTest < ActiveSupport::TestCase
  test "requires a film, kind and start date" do
    release = Release.new

    assert_not release.valid?
    assert_includes release.errors.attribute_names, :film
    assert_includes release.errors.attribute_names, :starts_on
  end

  test "rejects an unknown kind" do
    release = Release.new(film: create_film, kind: "sing_along", starts_on: Date.current)

    assert_not release.valid?
    assert_includes release.errors.attribute_names, :kind
  end

  test "accepts every documented kind" do
    assert_equal %w[wide limited re_release preview special], Release::KINDS

    Release::KINDS.each do |kind|
      release = Release.new(film: create_film(title: "Film #{kind}", year: 2000),
                            kind: kind, starts_on: Date.current, ends_on: Date.current)
      assert release.valid?, "#{kind} should be accepted: #{release.errors.full_messages}"
    end
  end

  test "ends_on defaults to starts_on" do
    release = Release.create!(film: create_film, kind: "wide", starts_on: Date.new(2026, 10, 3))

    assert_equal Date.new(2026, 10, 3), release.ends_on
  end

  test "ends_on may not precede starts_on" do
    release = Release.new(film: create_film, kind: "wide",
                          starts_on: Date.new(2026, 10, 3), ends_on: Date.new(2026, 10, 1))

    assert_not release.valid?
    assert_includes release.errors.attribute_names, :ends_on
  end

  test "covers? is inclusive of both bounds" do
    release = create_release(starts_on: Date.new(2026, 10, 3), ends_on: Date.new(2026, 10, 10))

    assert release.covers?(Date.new(2026, 10, 3))
    assert release.covers?(Date.new(2026, 10, 10))
    assert release.covers?(Date.new(2026, 10, 6))
    assert_not release.covers?(Date.new(2026, 10, 11))
  end

  test "special_interest scope returns everything except wide releases" do
    wide = create_release(kind: "wide")
    rerelease = create_release(film: create_film(title: "Heat", year: 1995), kind: "re_release")
    special = create_release(film: create_film(title: "Stalker", year: 1979), kind: "special")

    assert_equal [ rerelease, special ].sort_by(&:id),
                 Release.special_interest.order(:id).to_a
    assert_not_includes Release.special_interest, wide
  end
end
