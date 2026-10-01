namespace :scrape do
  desc "Import listings for every active chain through its registered scraper"
  task all: :environment do
    Chain.active.find_each do |chain|
      run = Showings::Importer.call(chain: chain)

      puts format(
        "%-14s %-9s created=%d updated=%d skipped=%d %s",
        chain.slug, run.status, run.showings_created, run.showings_updated,
        run.showings_skipped, run.error_message
      )
    end
  end

  desc "List cinemas currently due for a refresh"
  task due: :environment do
    Cinema.due_for_refresh.each do |cinema|
      puts "#{cinema.chain.slug}/#{cinema.site_slug} last=#{cinema.last_scraped_at || 'never'}"
    end
  end
end
