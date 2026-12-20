namespace :scrape do
  desc "Import showings for every active chain, one line each"
  task all: :environment do
    Chain.active.order(:slug).each do |chain|
      run = Showings::Importer.call(chain: chain)
      line = "#{chain.slug}: #{run.status}, #{run.showings_created} created, " \
             "#{run.showings_updated} updated, #{run.showings_skipped} skipped"
      line += ": #{run.error_message}" if run.error_message.present?
      puts line
    end
  end

  desc "List the cinemas due for a refresh as <chain>/<site_slug>"
  task due: :environment do
    Cinema.due_for_refresh.includes(:chain).order("chains.slug", :site_slug).references(:chains).each do |cinema|
      puts "#{cinema.chain.slug}/#{cinema.site_slug}"
    end
  end
end
