namespace :films do
  desc "Queue a TMDB lookup for every unverified film"
  task verify_all: :environment do
    count = 0
    Film.unverified.find_each do |film|
      film.verify
      count += 1
    end
    puts "Queued #{count} #{'film'.pluralize(count)} for TMDB lookup"
  end

  desc "Queue a TMDB details refresh for every verified film"
  task refresh_all: :environment do
    count = 0
    Film.verified.find_each do |film|
      Films::RefreshDetailsJob.perform_later(film)
      count += 1
    end
    puts "Queued #{count} #{'film'.pluralize(count)} for a TMDB refresh"
  end
end
