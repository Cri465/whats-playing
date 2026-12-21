namespace :films do
  desc "Queue a TMDB lookup for every unverified film"
  task verify_all: :environment do
    count = 0
    Film.unverified.find_each do |film|
      Films::VerifyJob.perform_later(film)
      count += 1
    end
    puts "Queued #{count} #{'film'.pluralize(count)} for TMDB lookup"
  end
end
