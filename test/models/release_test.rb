require "test_helper"

class ReleaseTest < ActiveSupport::TestCase
  test "film, kind and starts_on are required" do
    release = Release.new
    assert_not release.valid?
    assert_includes release.errors[:film], "must exist"
    assert_includes release.errors[:kind], "can't be blank"
    assert_includes release.errors[:starts_on], "can't be blank"
  end

  test "an unknown kind is invalid" do
    release = Release.new(film: films(:vertigo), kind: "blockbuster", starts_on: Date.new(2026, 6, 1))
    assert_not release.valid?
    assert_includes release.errors[:kind], "is not included in the list"
  end

  test "every listed kind is valid" do
    assert_equal %w[wide limited re_release preview special], Release::KINDS
    film = films(:vertigo)
    Release::KINDS.each do |kind|
      assert Release.new(film: film, kind: kind, starts_on: Date.new(2026, 6, 1)).valid?, kind
    end
  end

  test "ends_on defaults to starts_on" do
    release = Release.create!(film: films(:alien), starts_on: Date.new(2026, 6, 1), kind: "wide")
    assert_equal Date.new(2026, 6, 1), release.ends_on
  end

  test "ends_on is kept when given" do
    release = Release.create!(film: films(:alien), starts_on: Date.new(2026, 6, 1), ends_on: Date.new(2026, 6, 20), kind: "wide")
    assert_equal Date.new(2026, 6, 20), release.reload.ends_on
  end

  test "ends_on before starts_on is invalid" do
    release = Release.new(film: films(:vertigo), kind: "wide", starts_on: Date.new(2026, 6, 10), ends_on: Date.new(2026, 6, 9))
    assert_not release.valid?
    assert_includes release.errors[:ends_on], "can't be before starts_on"
  end

  test "covers? includes both ends and nothing outside" do
    release = Release.create!(film: films(:alien), starts_on: Date.new(2026, 6, 10), ends_on: Date.new(2026, 6, 20), kind: "wide")
    assert release.covers?(Date.new(2026, 6, 10))
    assert release.covers?(Date.new(2026, 6, 15))
    assert release.covers?(Date.new(2026, 6, 20))
    assert_not release.covers?(Date.new(2026, 6, 9))
    assert_not release.covers?(Date.new(2026, 6, 21))
  end

  test "deleting a film deletes its releases" do
    release = releases(:vertigo_rerelease)
    release.film.destroy!
    assert_not Release.exists?(release.id)
  end

  test "the database deletes releases with their film" do
    release = releases(:vertigo_rerelease)
    release.film.delete
    assert_not Release.exists?(release.id)
  end

  test "the database rejects a release without a film" do
    assert_raises(ActiveRecord::InvalidForeignKey) do
      Release.new(film_id: 0, kind: "wide", starts_on: Date.new(2026, 6, 1), ends_on: Date.new(2026, 6, 1)).save!(validate: false)
    end
  end
end
