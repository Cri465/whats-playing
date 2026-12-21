run_line = lambda do |chain, run|
  line = "#{chain.slug}: #{run.status}, #{run.showings_created} created, " \
         "#{run.showings_updated} updated, #{run.showings_skipped} skipped"
  line += ": #{run.error_message}" if run.error_message.present?
  line
end

# The active chains to import: those named by slug, or all of them.
chains_for = lambda do |slugs|
  unknown = slugs - Chain.pluck(:slug)
  abort "Unknown chain #{unknown.join(', ')}. Known chains: #{Chain.order(:slug).pluck(:slug).join(', ')}" if unknown.any?

  chains = Chain.active.order(:slug)
  slugs.empty? ? chains : chains.where(slug: slugs)
end

namespace :scrape do
  desc "Import showings for every active chain (or the slugs given), one line each"
  task :all, [ :slugs ] => :environment do |_task, args|
    chains_for.call(args.to_a).each do |chain|
      puts run_line.call(chain, Showings::Importer.call(chain: chain))
    end
  end

  desc "Import showings at the cinemas due for a refresh (for the slugs given, if any), one line per chain"
  task :due, [ :slugs ] => :environment do |_task, args|
    chains_for.call(args.to_a).each do |chain|
      cinemas = Cinema.due_for_refresh.where(chain: chain)
      next unless cinemas.exists?

      puts run_line.call(chain, Showings::Importer.call(chain: chain, cinemas: cinemas))
    end
  end
end
