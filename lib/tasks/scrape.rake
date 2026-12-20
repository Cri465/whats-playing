run_line = lambda do |chain, run|
  line = "#{chain.slug}: #{run.status}, #{run.showings_created} created, " \
         "#{run.showings_updated} updated, #{run.showings_skipped} skipped"
  line += ": #{run.error_message}" if run.error_message.present?
  line
end

namespace :scrape do
  desc "Import showings for every active chain, one line each"
  task all: :environment do
    Chain.active.order(:slug).each do |chain|
      puts run_line.call(chain, Showings::Importer.call(chain: chain))
    end
  end

  desc "Import showings at the cinemas due for a refresh, one line per chain"
  task due: :environment do
    Chain.active.order(:slug).each do |chain|
      cinemas = Cinema.due_for_refresh.where(chain: chain)
      next unless cinemas.exists?

      puts run_line.call(chain, Showings::Importer.call(chain: chain, cinemas: cinemas))
    end
  end
end
