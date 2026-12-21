namespace :refresh do
  desc "Print, per gem chain, when new showings appeared over the last 4 weeks (3-hour slots, London time)"
  task report: :environment do
    days = %w[Sun Mon Tue Wed Thu Fri Sat]
    ChainGems.all.each do |chain_gem|
      chain = Chain.find_by(slug: chain_gem.slug)
      puts "#{chain_gem.slug} (new showings by weekday and 3-hour slot, London time; - = never fetched, no new showings)"
      puts "    " + (0...Showings::PublishReport::SLOTS).map { |slot| format("%5s", "#{format('%02d', slot * 3)}h") }.join
      next puts("    no chain yet") unless chain

      rows = Showings::PublishReport.call(chain: chain).group_by(&:first)
      [ 1, 2, 3, 4, 5, 6, 0 ].each do |weekday|
        cells = rows[weekday].map { |_, _, count, fetched| format("%5s", fetched || count.positive? ? count : "-") }
        puts "#{days[weekday]} #{cells.join}"
      end
      puts
    end
  end
end
