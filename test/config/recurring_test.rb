require "test_helper"
require "fugit"

class RecurringTest < ActiveSupport::TestCase
  def config
    YAML.load(ERB.new(File.read(Rails.root.join("config/recurring.yml"))).result, aliases: true)
  end

  %w[development production].each do |env|
    test "schedules every gem chain every three hours in London time in #{env}" do
      entries = config.fetch(env)

      ChainGems.all.each do |chain|
        entry = entries.fetch("refresh_#{chain.slug}")
        assert_equal "Showings::RefreshChainJob", entry["class"]
        assert_equal [ chain.slug ], entry["args"]
        assert_equal "0 */3 * * * Europe/London", entry["schedule"]
      end
    end

    test "no entry for the sample chains in #{env}" do
      slugs = ChainGems.all.map(&:slug)
      refreshes = config.fetch(env).keys.grep(/\Arefresh_/)
      assert_equal slugs.map { "refresh_#{_1}" }.sort, refreshes.sort
    end

    test "refreshes due film details at 4:30am in #{env}" do
      entry = config.fetch(env).fetch("due_film_details")
      assert_equal "Films::RefreshDueJob", entry["class"]
      assert_equal "every day at 4:30am", entry["schedule"]
    end

    test "deletes old guests at 5am in #{env}" do
      entry = config.fetch(env).fetch("delete_old_guests")
      assert_equal "Users::DeleteOldGuestsJob", entry["class"]
      assert_equal "every day at 5am", entry["schedule"]
    end

    test "every schedule parses in #{env}" do
      config.fetch(env).each do |name, entry|
        assert_kind_of Fugit::Cron, Fugit.parse_cronish(entry.fetch("schedule")), "#{name} schedule does not parse"
      end
    end
  end
end
