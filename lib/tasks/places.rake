namespace :places do
  desc "Create, update and remove the UK places people can search for, from GeoNames"
  task import: :environment do
    result = Places::Import.call
    puts "Places: #{result.imported} imported, #{result.removed} removed"
  rescue Places::Download::Error, Places::Import::NoPlaces => error
    abort "Places were not imported: #{error.message}"
  end
end
