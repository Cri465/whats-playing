namespace :cinemas do
  desc "Create, update and deactivate cinemas from the chain gems (all chains, or the slugs given)"
  task :sync, [ :slugs ] => :environment do |_task, args|
    slugs = args.to_a
    known = ChainGems.all.map(&:slug)
    unknown = slugs - known
    abort "Unknown chain #{unknown.join(', ')}. Known chains: #{known.join(', ')}" if unknown.any?

    ChainGems.all.select { |chain_gem| slugs.empty? || slugs.include?(chain_gem.slug) }.each do |chain_gem|
      result = Cinemas::Sync.call(chain_gem)
      puts "#{chain_gem.name} cinemas: #{result.created} created, #{result.updated} updated, #{result.deactivated} deactivated"
    rescue StandardError => error
      puts "#{chain_gem.name} cinemas: failed: #{error.message}"
    end
  end
end
