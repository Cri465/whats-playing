# A named point to search around. Never saved.
Location = Data.define(:label, :latitude, :longitude) do
  def self.of(place) = new(label: place.label, latitude: place.latitude, longitude: place.longitude)
end
