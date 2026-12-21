namespace :odeon do
  desc "Create, update and deactivate the ODEON chain's cinemas from the odeon_uk gem"
  task sync_cinemas: :environment do
    result = Cinemas::Sync.call(ChainGems.fetch("odeon"))
    puts "ODEON cinemas: #{result.created} created, #{result.updated} updated, #{result.deactivated} deactivated"
  end
end
